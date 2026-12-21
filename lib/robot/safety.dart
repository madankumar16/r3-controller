import 'protocol.dart';

enum SensorStatus { ok, warn, alert, unknown }

/// Thresholds for the emergency-sensor grid. Tune these for your robot.
abstract final class SafetyLimits {
  static const stopDistanceCm = 20;
  static const warnDistanceCm = 35;
  static const warnTiltDeg = 15;
  static const stopTiltDeg = 25;
  static const warnTempC = 50;
  static const stopTempC = 60;
  static const warnBatteryPct = 25;
  static const lowBatteryPct = 10;
}

class SafetyReport {
  const SafetyReport({
    required this.front,
    required this.rear,
    required this.irLeft,
    required this.irRight,
    required this.tilt,
    required this.temp,
    required this.battery,
    this.gas = false,
    this.heat = false,
  });

  factory SafetyReport.from(Telemetry t) => SafetyReport(
        front: _distance(t.frontCm),
        rear: _distance(t.rearCm),
        irLeft: _ir(t.irLeftBlocked),
        irRight: _ir(t.irRightBlocked),
        tilt: _above(t.tiltDeg?.abs(), SafetyLimits.warnTiltDeg,
            SafetyLimits.stopTiltDeg),
        temp: _above(t.tempC, SafetyLimits.warnTempC, SafetyLimits.stopTempC),
        battery: _battery(t.battery),
        gas: t.gasAlert,
        heat: t.heatAlert,
      );

  final SensorStatus front;
  final SensorStatus rear;
  final SensorStatus irLeft;
  final SensorStatus irRight;
  final SensorStatus tilt;
  final SensorStatus temp;
  final SensorStatus battery;

  /// Reported by the robot. Shown as alerts; they do not block driving.
  final bool gas;
  final bool heat;

  /// Tilt or overheat stops every movement.
  bool get blocksAll =>
      tilt == SensorStatus.alert || temp == SensorStatus.alert;

  /// The IR sensors are treated as front-corner sensors.
  bool get blocksForward =>
      blocksAll ||
      front == SensorStatus.alert ||
      irLeft == SensorStatus.alert ||
      irRight == SensorStatus.alert;

  bool get blocksBackward => blocksAll || rear == SensorStatus.alert;

  /// Diagonals count as forward / backward motion for the obstacle checks.
  bool allows(Direction d) {
    if (blocksAll) return false;
    if (d.isForward && blocksForward) return false;
    if (d.isBackward && blocksBackward) return false;
    return true;
  }

  List<String> get alerts => [
        if (gas) 'GAS DETECTED',
        if (heat) 'HOTTER THAN ROOM',
        if (front == SensorStatus.alert) 'FRONT OBSTACLE',
        if (rear == SensorStatus.alert) 'REAR OBSTACLE',
        if (irLeft == SensorStatus.alert) 'IR-L OBJECT',
        if (irRight == SensorStatus.alert) 'IR-R OBJECT',
        if (tilt == SensorStatus.alert) 'TILT LIMIT',
        if (temp == SensorStatus.alert) 'OVERHEAT',
        if (battery == SensorStatus.alert) 'BATTERY LOW',
      ];

  List<String> get warnings => [
        if (front == SensorStatus.warn) 'FRONT',
        if (rear == SensorStatus.warn) 'REAR',
        if (tilt == SensorStatus.warn) 'TILT',
        if (temp == SensorStatus.warn) 'TEMP',
        if (battery == SensorStatus.warn) 'BATTERY',
      ];

  static SensorStatus _distance(int? cm) {
    if (cm == null || cm < 0) return SensorStatus.unknown;
    if (cm < SafetyLimits.stopDistanceCm) return SensorStatus.alert;
    if (cm < SafetyLimits.warnDistanceCm) return SensorStatus.warn;
    return SensorStatus.ok;
  }

  static SensorStatus _ir(bool? blocked) {
    if (blocked == null) return SensorStatus.unknown;
    return blocked ? SensorStatus.alert : SensorStatus.ok;
  }

  static SensorStatus _above(int? v, int warn, int stop) {
    if (v == null) return SensorStatus.unknown;
    if (v >= stop) return SensorStatus.alert;
    if (v >= warn) return SensorStatus.warn;
    return SensorStatus.ok;
  }

  static SensorStatus _battery(int? pct) {
    if (pct == null) return SensorStatus.unknown;
    if (pct <= SafetyLimits.lowBatteryPct) return SensorStatus.alert;
    if (pct <= SafetyLimits.warnBatteryPct) return SensorStatus.warn;
    return SensorStatus.ok;
  }
}
