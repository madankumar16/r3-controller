import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'controller.dart';
import 'protocol.dart';
import 'robot_link.dart';

enum RobotId { a, b }

enum Target { a, b, both }

/// One robot position (A or B): its controller plus the device lock.
///
/// When locked, the robot is remembered across app restarts, reconnected
/// automatically whenever the link drops, and the app will not connect this
/// slot to any other device until it is unlocked.
class RobotSlot extends ChangeNotifier {
  RobotSlot(this.id, this._prefs, {RobotController? controller})
      : controller = controller ?? RobotController() {
    this.controller.addListener(_onController);
    _lock = SavedDevice.decode(_prefs.getString(_key));
    if (_lock != null) _scheduleReconnect(Duration.zero);
  }

  static const retryDelay = Duration(seconds: 3);

  final RobotId id;
  final RobotController controller;
  final SharedPreferences _prefs;

  SavedDevice? _lock;
  bool _reconnecting = false;
  bool _disposed = false;
  Timer? _retry;
  LinkState _lastState = LinkState.disconnected;

  String get label => id.name.toUpperCase();
  String get _key => 'r3.lock.${id.name}';
  SavedDevice? get lock => _lock;
  bool get locked => _lock != null;
  bool get reconnecting => _reconnecting;

  void _onController() {
    final s = controller.linkState;
    if (s == _lastState) return;
    _lastState = s;
    if (s == LinkState.disconnected && _lock != null) {
      _scheduleReconnect(const Duration(seconds: 1));
    }
    _notify();
  }

  void _scheduleReconnect(Duration after) {
    _retry?.cancel();
    if (_lock == null || _disposed) return;
    _retry = Timer(after, _reconnectOnce);
  }

  Future<void> _reconnectOnce() async {
    final target = _lock;
    if (target == null || _disposed || _reconnecting || controller.isConnected) {
      return;
    }
    _reconnecting = true;
    _notify();
    try {
      final link = await openSaved(target);
      final stillWanted = !_disposed && _lock != null && _lock!.sameAs(target);
      if (stillWanted) {
        controller.attach(link);
      } else {
        await link.disconnect();
      }
    } catch (e) {
      debugPrint('Robot $label reconnect failed: $e');
    }
    _reconnecting = false;
    _notify();
    if (!controller.isConnected) _scheduleReconnect(retryDelay);
  }

  /// Whether [d] may be connected to this slot (a locked slot only accepts
  /// its own device).
  bool accepts(SavedDevice? d) => _lock == null || (d != null && _lock!.sameAs(d));

  void attach(RobotLink link) {
    if (!accepts(link.saved)) {
      link.disconnect();
      throw StateError('Robot $label is locked to ${_lock!.name}. Unlock it first.');
    }
    controller.attach(link);
  }

  /// Locks this slot to the robot it is connected to now.
  Future<void> lockToCurrent() async {
    final d = controller.device;
    if (d == null) return;
    _lock = d;
    await _prefs.setString(_key, d.encode());
    _notify();
  }

  Future<void> unlock() async {
    _lock = null;
    _retry?.cancel();
    await _prefs.remove(_key);
    _notify();
  }

  /// Disconnects; only allowed when unlocked so the lock cannot be bypassed.
  Future<void> disconnect() async {
    if (locked) return;
    await controller.disconnect();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    controller.removeListener(_onController);
    controller.dispose();
    super.dispose();
  }
}

/// Two robots driven by one joystick: A, B, or BOTH together.
class Fleet extends ChangeNotifier {
  Fleet(SharedPreferences prefs)
      : a = RobotSlot(RobotId.a, prefs),
        b = RobotSlot(RobotId.b, prefs) {
    a.addListener(notifyListeners);
    b.addListener(notifyListeners);
  }

  final RobotSlot a;
  final RobotSlot b;
  Target _target = Target.a;
  RobotId _view = RobotId.a;

  /// Everything the UI depends on.
  late final Listenable listenable = Listenable.merge([this, a.controller, b.controller]);

  Target get target => _target;
  List<RobotSlot> get slots => [a, b];
  RobotSlot slot(RobotId id) => id == RobotId.a ? a : b;

  /// The robot shown on the digital screen.
  RobotSlot get viewed => slot(_view);
  RobotController get view => viewed.controller;
  RobotSlot get other => _view == RobotId.a ? b : a;

  List<RobotSlot> get targeted => switch (_target) {
        Target.a => [a],
        Target.b => [b],
        Target.both => [a, b],
      };

  void setTarget(Target t) {
    if (t == _target) return;
    steer(null); // never carry motion across a target change
    _target = t;
    if (t == Target.a) _view = RobotId.a;
    if (t == Target.b) _view = RobotId.b;
    notifyListeners();
  }

  /// In BOTH mode, flips which robot the screen shows.
  void toggleView() {
    _view = _view == RobotId.a ? RobotId.b : RobotId.a;
    notifyListeners();
  }

  // ---- Driving -------------------------------------------------------------

  bool get canDrive => targeted.any((s) => s.controller.canDrive);

  /// Directions blocked on any targeted robot that could otherwise drive.
  Set<Direction> get blocked => {
        for (final s in targeted)
          if (s.controller.canDrive)
            ...Direction.values.where(s.controller.isBlocked),
      };

  Direction? get activeDirection {
    for (final s in targeted) {
      final d = s.controller.activeDirection;
      if (d != null) return d;
    }
    return null;
  }

  void steer(Direction? d) {
    for (final s in slots) {
      s.controller.steer(targeted.contains(s) ? d : null);
    }
  }

  // ---- Buttons (applied to the targeted robots) ----------------------------

  void speedUp() {
    for (final s in targeted) {
      s.controller.speedUp();
    }
  }

  void speedDown() {
    for (final s in targeted) {
      s.controller.speedDown();
    }
  }

  void toggleLight() {
    final on = !view.light;
    for (final s in targeted) {
      s.controller.setLight(on);
    }
  }

  void setHorn(bool on) {
    for (final s in targeted) {
      s.controller.setHorn(on);
    }
  }

  void toggleManual() {
    final manual = !view.manual;
    for (final s in targeted) {
      s.controller.setManual(manual);
    }
  }

  void runTest() {
    for (final s in targeted) {
      s.controller.runTest();
    }
  }

  bool get anyConnected => targeted.any((s) => s.controller.isConnected);

  // ---- Safety: E-STOP always applies to every robot ------------------------

  bool get estop => a.controller.estop || b.controller.estop;

  void emergencyStop() {
    a.controller.emergencyStop();
    b.controller.emergencyStop();
  }

  void resetEmergencyStop() {
    a.controller.resetEmergencyStop();
    b.controller.resetEmergencyStop();
  }

  @override
  void dispose() {
    a.removeListener(notifyListeners);
    b.removeListener(notifyListeners);
    a.dispose();
    b.dispose();
    super.dispose();
  }
}
