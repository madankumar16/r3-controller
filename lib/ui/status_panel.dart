import 'package:flutter/material.dart';

import '../robot/controller.dart';
import '../robot/robot_link.dart';
import '../robot/safety.dart';
import '../theme.dart';
import 'widgets.dart';

/// The centre monochrome "screen": link, command, battery and sensor grid.
class StatusPanel extends StatelessWidget {
  const StatusPanel({super.key, required this.controller});

  final RobotController controller;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final fs = (box.maxHeight * 0.046).clamp(8.0, 24.0);
      final base = TextStyle(
        fontFamily: R3Fonts.mono,
        fontFamilyFallback: R3Fonts.monoFallback,
        fontSize: fs,
        height: 1.15,
        color: R3Colors.text,
        letterSpacing: fs * 0.04,
      );
      return DecoratedBox(
        decoration: BoxDecoration(
          color: R3Colors.panelOuter,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: R3Colors.panelLine, width: 1.2),
        ),
        child: Padding(
          padding: EdgeInsets.all(box.maxHeight * 0.028),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: R3Colors.panelInner,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF262626)),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: fs * 1.1, vertical: fs * 0.7),
              child: DefaultTextStyle(
                style: base,
                maxLines: 1,
                overflow: TextOverflow.clip,
                child: _content(fs),
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _content(double fs) {
    final c = controller;
    final t = c.telemetry;
    final fresh = c.telemetryFresh;
    final s = c.safety;
    final banner = c.banner;

    String dist(int? v) => fresh && v != null ? '${v}cm' : '--';
    String ir(bool? b) => !fresh || b == null ? '--' : (b ? 'OBJ' : 'CLR');
    String val(int? v, String unit) => fresh && v != null ? '$v$unit' : '--';

    final divider = Container(height: 1, color: R3Colors.panelLine);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _pair(_linkText(c), c.isConnected && c.rssi != null ? '${c.rssi}dBm' : '--'),
        divider,
        _pair('CMD ${c.commandLabel}', 'SPD ${c.speed}%'),
        Row(
          children: [
            const Text('BAT '),
            BatteryBar(
              percent: fresh ? t.battery : null,
              width: fs * 4.6,
              height: fs * 1.45,
              low: s.battery == SensorStatus.alert,
            ),
            Text(' ${val(t.battery, '%')}'),
            const Spacer(),
            Text('LIGHT ${c.light ? 'ON' : 'OFF'}'),
          ],
        ),
        divider,
        Center(
          child: Text('EMERGENCY SENSORS',
              style: TextStyle(letterSpacing: fs * 0.3)),
        ),
        _sensorRow(fs, 'FRONT ${dist(t.frontCm)}', s.front,
            'REAR ${dist(t.rearCm)}', s.rear),
        _sensorRow(fs, 'IR-L ${ir(t.irLeftBlocked)}', s.irLeft,
            'IR-R ${ir(t.irRightBlocked)}', s.irRight),
        _sensorRow(fs, 'TILT ${val(t.tiltDeg, '°')}', s.tilt,
            'TEMP ${val(t.tempC, '°C')}', s.temp),
        _Banner(text: banner.text, level: banner.level, fs: fs),
      ],
    );
  }

  String _linkText(RobotController c) => switch (c.linkState) {
        LinkState.connected => 'BT ● LINKED ${(c.robotName ?? '').toUpperCase()}',
        LinkState.connecting => 'BT ○ CONNECTING',
        LinkState.disconnected => 'BT ○ NO LINK',
      };

  Widget _pair(String left, String right) => Row(
        children: [
          Expanded(child: Text(left)),
          Text(right),
        ],
      );

  Widget _sensorRow(double fs, String a, SensorStatus sa, String b,
          SensorStatus sb) =>
      Row(
        children: [
          Expanded(child: _cell(a, sa)),
          SizedBox(width: fs * 1.2),
          Expanded(child: _cell(b, sb)),
        ],
      );

  Widget _cell(String label, SensorStatus status) {
    final (text, color) = switch (status) {
      SensorStatus.ok => ('OK', R3Colors.text),
      SensorStatus.warn => ('WARN', R3Colors.warn),
      SensorStatus.alert => ('STOP', R3Colors.alert),
      SensorStatus.unknown => ('--', R3Colors.textDim),
    };
    return Row(
      children: [
        Expanded(child: Text(label)),
        Text(text, style: TextStyle(color: color)),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.level, required this.fs});

  final String text;
  final BannerLevel level;
  final double fs;

  @override
  Widget build(BuildContext context) {
    final (fg, bg, border) = switch (level) {
      BannerLevel.ok => (R3Colors.text, Colors.transparent, R3Colors.panelLine),
      BannerLevel.info => (R3Colors.text, Colors.transparent, R3Colors.textDim),
      BannerLevel.warn => (R3Colors.warn, R3Colors.warnTint, R3Colors.warn),
      BannerLevel.alert => (R3Colors.alert, R3Colors.alertTint, R3Colors.alert),
    };
    return Container(
      padding: EdgeInsets.symmetric(vertical: fs * 0.4, horizontal: fs * 0.5),
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: border, width: 1.2),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: fg, letterSpacing: fs * 0.2),
      ),
    );
  }
}
