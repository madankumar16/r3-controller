import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'protocol.dart';
import 'robot_link.dart';
import 'safety.dart';

enum TestPhase { idle, running, passed, failed }

enum BannerLevel { ok, info, warn, alert }

/// All controller state and every command sent to the robot.
class RobotController extends ChangeNotifier {
  static const heartbeatInterval = Duration(milliseconds: 150);
  static const telemetryTimeout = Duration(seconds: 2);
  static const speedStep = 10;
  static const minSpeed = 10;
  static const maxSpeed = 100;

  RobotLink? _link;
  LinkState _prevState = LinkState.disconnected;
  StreamSubscription<String>? _lineSub;
  Timer? _heartbeat;
  Timer? _testTimeout;
  Timer? _testClear;
  bool _disposed = false;

  Telemetry _telemetry = Telemetry.empty;
  DateTime? _lastTelemetryAt;
  bool _wasFresh = false;

  int _speed = 60;
  bool _light = false;
  bool _horn = false;
  bool _manual = true;
  bool _estop = false;
  DateTime? _estopAt;

  /// Directions currently held, in press order. The last one wins.
  final List<Direction> _held = [];

  /// The movement last sent to the robot (null = stopped).
  Direction? _sent;

  TestPhase _testPhase = TestPhase.idle;
  String _testDetail = '';

  // ---- State ---------------------------------------------------------------

  LinkState get linkState => _link?.state.value ?? LinkState.disconnected;
  bool get isConnected => linkState == LinkState.connected;
  String? get robotName => _link?.name;
  SavedDevice? get device => _link?.saved;
  int? get rssi => _link?.rssi.value;

  Telemetry get telemetry => _telemetry;
  bool get telemetryFresh =>
      _lastTelemetryAt != null &&
      DateTime.now().difference(_lastTelemetryAt!) < telemetryTimeout;

  /// Safety evaluation. With stale telemetry every sensor reads "unknown",
  /// which does not block movement (the robot's own firmware must enforce it).
  SafetyReport get safety =>
      SafetyReport.from(telemetryFresh ? _telemetry : Telemetry.empty);

  int get speed => _speed;
  bool get light => _light;
  bool get horn => _horn;
  bool get manual => _manual;
  bool get estop => _estop;
  TestPhase get testPhase => _testPhase;
  Direction? get activeDirection => _sent;

  bool get canDrive => isConnected && _manual && !_estop;
  bool isBlocked(Direction d) => !safety.allows(d);

  String get commandLabel {
    if (_estop) return 'E-STOP';
    if (!isConnected) return '--';
    if (!_manual) return 'AUTO';
    if (_held.isNotEmpty && _sent == null && isBlocked(_held.last)) {
      return 'BLOCKED';
    }
    return _sent?.label ?? 'STOP';
  }

  ({String text, BannerLevel level}) get banner {
    if (_estop) return (text: 'E-STOP ACTIVE', level: BannerLevel.alert);
    if (linkState == LinkState.connecting) {
      return (text: 'CONNECTING...', level: BannerLevel.info);
    }
    if (!isConnected) return (text: 'NO LINK - TAP CONNECT', level: BannerLevel.warn);
    switch (_testPhase) {
      case TestPhase.running:
        return (text: 'TESTING SENSORS...', level: BannerLevel.info);
      case TestPhase.passed:
        return (text: 'SENSOR TEST PASS', level: BannerLevel.ok);
      case TestPhase.failed:
        return (
          text: _testDetail.isEmpty ? 'SENSOR TEST FAIL' : 'TEST FAIL: $_testDetail',
          level: BannerLevel.alert,
        );
      case TestPhase.idle:
        break;
    }
    if (!telemetryFresh) return (text: 'NO SENSOR DATA', level: BannerLevel.warn);
    final s = safety;
    if (s.alerts.isNotEmpty) {
      return (text: s.alerts.join(' / '), level: BannerLevel.alert);
    }
    if (s.warnings.isNotEmpty) {
      return (text: 'CAUTION: ${s.warnings.join(' / ')}', level: BannerLevel.warn);
    }
    if (!_manual) return (text: 'AUTO MODE', level: BannerLevel.info);
    return (text: 'ALL CLEAR', level: BannerLevel.ok);
  }

  // ---- Connection ----------------------------------------------------------

  void attach(RobotLink link) {
    _detach();
    _link = link;
    link.state.addListener(_onLinkState);
    link.rssi.addListener(_notify);
    _lineSub = link.lines.listen(_onLine);
    _heartbeat = Timer.periodic(heartbeatInterval, (_) => _tick());
    _onLinkState();
  }

  Future<void> disconnect() async {
    final old = _link;
    if (old == null) return;
    await _send(Cmd.move(null));
    _detach();
    _notify();
    await old.disconnect();
  }

  void _detach() {
    _heartbeat?.cancel();
    _heartbeat = null;
    _lineSub?.cancel();
    _lineSub = null;
    final old = _link;
    if (old != null) {
      old.state.removeListener(_onLinkState);
      old.rssi.removeListener(_notify);
    }
    _link = null;
    _prevState = LinkState.disconnected;
    _resetDriveState();
  }

  void _resetDriveState() {
    _held.clear();
    _sent = null;
    _horn = false;
    _telemetry = Telemetry.empty;
    _lastTelemetryAt = null;
    _wasFresh = false;
  }

  void _onLinkState() {
    final now = linkState;
    if (now == _prevState) return;
    _prevState = now;
    if (now == LinkState.connected) {
      // Bring the robot in line with what the app shows.
      _send(_estop ? Cmd.estop : Cmd.move(null));
      _send(Cmd.speed(_speed));
      _send(Cmd.light(_light));
      _send(Cmd.mode(manual: _manual));
    } else if (now == LinkState.disconnected) {
      _resetDriveState();
      HapticFeedback.heavyImpact();
    }
    _notify();
  }

  void _onLine(String line) {
    switch (parseLine(line)) {
      case TelemetryMessage(:final fields):
        _telemetry = _telemetry.merge(fields);
        _lastTelemetryAt = DateTime.now();
        _wasFresh = true;
        _pushMovement(); // re-check safety; stops if now blocked
      case TestResultMessage(:final passed, :final detail):
        if (_testPhase == TestPhase.running) {
          _testTimeout?.cancel();
          _finishTest(passed ? TestPhase.passed : TestPhase.failed, detail);
        }
      case UnknownMessage():
        break;
    }
  }

  // ---- Driving -------------------------------------------------------------

  Direction? _effectiveDirection() {
    if (!canDrive || _held.isEmpty) return null;
    final d = _held.last;
    return safety.allows(d) ? d : null;
  }

  void _pushMovement() {
    final dir = _effectiveDirection();
    if (dir != _sent) {
      _sent = dir;
      _send(Cmd.move(dir));
    }
    _notify();
  }

  void _tick() {
    final fresh = telemetryFresh;
    if (fresh != _wasFresh) {
      _wasFresh = fresh;
      _pushMovement();
      return;
    }
    if (!isConnected) return;
    final dir = _effectiveDirection();
    if (dir != _sent) {
      _pushMovement();
    } else {
      // Keep the robot's deadman fed.
      _send(dir != null ? Cmd.move(dir) : Cmd.ping);
    }
  }

  void press(Direction d) {
    if (!_held.contains(d)) _held.add(d);
    if (canDrive) HapticFeedback.selectionClick();
    _pushMovement();
  }

  void release(Direction d) {
    _held.remove(d);
    _pushMovement();
  }

  /// Joystick input: the single direction the stick points at, or null when
  /// it is centred.
  void steer(Direction? d) {
    final previous = _held.isEmpty ? null : _held.last;
    if (previous == d && _held.length <= 1) return;
    _held
      ..clear()
      ..addAll([if (d != null) d]);
    if (d != null && canDrive) HapticFeedback.selectionClick();
    _pushMovement();
  }

  // ---- Buttons -------------------------------------------------------------

  void speedUp() => _setSpeed(_speed + speedStep);
  void speedDown() => _setSpeed(_speed - speedStep);

  void _setSpeed(int value) {
    final v = value.clamp(minSpeed, maxSpeed).toInt();
    if (v == _speed) return;
    _speed = v;
    _send(Cmd.speed(v));
    _notify();
  }

  void toggleLight() => setLight(!_light);

  void setLight(bool on) {
    if (_light == on) return;
    _light = on;
    _send(Cmd.light(on));
    _notify();
  }

  void setManual(bool manual) {
    if (_manual != manual) toggleManual();
  }

  void setHorn(bool on) {
    if (_horn == on) return;
    _horn = on;
    _send(Cmd.horn(on));
    _notify();
  }

  void toggleManual() {
    _manual = !_manual;
    _send(Cmd.mode(manual: _manual));
    _pushMovement();
  }

  void runTest() {
    if (!isConnected || _testPhase == TestPhase.running) return;
    _testClear?.cancel();
    _testPhase = TestPhase.running;
    _testDetail = '';
    _send(Cmd.test);
    _testTimeout?.cancel();
    _testTimeout = Timer(const Duration(seconds: 5),
        () => _finishTest(TestPhase.failed, 'NO RESPONSE'));
    _notify();
  }

  void _finishTest(TestPhase phase, String detail) {
    _testPhase = phase;
    _testDetail = detail.toUpperCase();
    _testClear?.cancel();
    _testClear = Timer(const Duration(seconds: 4), () {
      _testPhase = TestPhase.idle;
      _notify();
    });
    _notify();
  }

  void emergencyStop() {
    HapticFeedback.heavyImpact();
    _estop = true;
    _estopAt = DateTime.now();
    _held.clear();
    _sent = null;
    _send(Cmd.estop);
    _send(Cmd.move(null));
    if (_horn) setHorn(false);
    _notify();
  }

  /// Clears the E-STOP latch. Ignored within 1 s of latching so the same
  /// press that triggered it can never also clear it.
  void resetEmergencyStop() {
    final at = _estopAt;
    if (!_estop ||
        (at != null && DateTime.now().difference(at) < const Duration(seconds: 1))) {
      return;
    }
    HapticFeedback.mediumImpact();
    _estop = false;
    _send(Cmd.reset);
    _notify();
  }

  // ---- Plumbing ------------------------------------------------------------

  Future<void> _send(String line) async {
    final link = _link;
    if (link == null || link.state.value != LinkState.connected) return;
    await link.send(line);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _testTimeout?.cancel();
    _testClear?.cancel();
    final old = _link;
    _detach();
    old?.disconnect();
    super.dispose();
  }
}
