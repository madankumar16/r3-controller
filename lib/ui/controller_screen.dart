import 'package:flutter/material.dart';

import '../robot/controller.dart';
import '../robot/fleet.dart';
import '../robot/robot_link.dart';
import '../theme.dart';
import 'connect_dialog.dart';
import 'digital_screen.dart';
import 'joystick.dart';
import 'widgets.dart';

/// Minimal landscape layout: joystick | digital screen | controls, with an
/// A · B · BOTH selector for driving one or two robots.
class ControllerScreen extends StatelessWidget {
  const ControllerScreen({super.key, required this.fleet});

  final Fleet fleet;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: fleet.listenable,
          builder: (context, _) => LayoutBuilder(
            builder: (context, box) => _layout(context, box),
          ),
        ),
      ),
    );
  }

  Widget _layout(BuildContext context, BoxConstraints box) {
    final f = fleet;
    final w = box.maxWidth;
    final h = box.maxHeight;
    final edge = w * 0.024;
    final gap = w * 0.018;
    final vGap = h * 0.03;
    final headerH = h * 0.1;

    return Padding(
      padding: EdgeInsets.fromLTRB(edge, vGap * 1.1, edge, vGap * 1.3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: headerH,
            child: Row(
              children: [
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: 'R3',
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: headerH * 0.46,
                          color: R3Colors.text),
                    ),
                    TextSpan(
                      text: '  CONTROL',
                      style: TextStyle(
                          fontWeight: FontWeight.w500,
                          fontSize: headerH * 0.26,
                          letterSpacing: headerH * 0.06,
                          color: R3Colors.textDim),
                    ),
                  ]),
                ),
                const Spacer(),
                TargetSelector(fleet: f, height: headerH * 0.9),
                const Spacer(),
                ConnectionBadge(
                  slot: f.viewed,
                  height: headerH * 0.9,
                  onTap: () => showConnectDialog(context, f, f.viewed),
                ),
              ],
            ),
          ),
          SizedBox(height: vGap * 1.2),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 29,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: R3Joystick(
                        enabled: f.canDrive,
                        active: f.activeDirection,
                        blocked: f.blocked,
                        onChanged: f.steer,
                      ),
                    ),
                  ),
                ),
                SizedBox(width: gap),
                Expanded(
                  flex: 47,
                  child: GestureDetector(
                    onTap: f.target == Target.both ? f.toggleView : null,
                    child: DigitalScreen(
                      controller: f.view,
                      tag: f.viewed.label,
                      locked: f.viewed.locked,
                      reconnecting: f.viewed.reconnecting,
                      peer: f.target == Target.both ? f.other : null,
                    ),
                  ),
                ),
                SizedBox(width: gap * 1.3),
                Expanded(flex: 24, child: _controls(context, gap)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context, double gap) {
    final f = fleet;
    final v = f.view;
    final connected = f.anyConnected;
    Widget row(Widget a, Widget b) => Expanded(
          flex: 10,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [Expanded(child: a), SizedBox(width: gap * 0.6), Expanded(child: b)],
          ),
        );
    final spacer = SizedBox(height: gap * 0.6);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row(
          R3TapButton(
            label: 'SPD −',
            onTap: f.speedDown,
            enabled: v.speed > RobotController.minSpeed,
          ),
          R3TapButton(
            label: 'SPD +',
            onTap: f.speedUp,
            enabled: v.speed < RobotController.maxSpeed,
          ),
        ),
        spacer,
        row(
          R3TapButton(
            label: 'LIGHT',
            icon: Icons.lightbulb_outline,
            onTap: f.toggleLight,
            active: v.light,
            enabled: connected,
          ),
          R3TapButton(
            label: 'HORN',
            icon: Icons.campaign_outlined,
            onHoldStart: () => f.setHorn(true),
            onHoldEnd: () => f.setHorn(false),
            active: v.horn,
            enabled: connected && !f.estop,
          ),
        ),
        spacer,
        row(
          R3TapButton(
            label: 'MANUAL',
            onTap: f.toggleManual,
            active: v.manual,
            enabled: !f.estop,
          ),
          R3TapButton(
            label: v.testPhase == TestPhase.running ? 'TESTING' : 'TEST',
            icon: Icons.sensors,
            onTap: f.runTest,
            enabled: connected && !f.estop && v.testPhase != TestPhase.running,
          ),
        ),
        SizedBox(height: gap),
        Expanded(
          flex: 14,
          child: f.estop
              ? R3TapButton(
                  key: const ValueKey('estop-reset'),
                  label: 'HOLD TO RESET',
                  fill: R3Colors.alertDark,
                  onConfirm: f.resetEmergencyStop,
                  onTap: () => _resetHint(context),
                )
              : R3TapButton(
                  key: const ValueKey('estop'),
                  label: 'E-STOP',
                  icon: Icons.front_hand,
                  fill: R3Colors.alert,
                  fireOnDown: true,
                  onTap: f.emergencyStop,
                ),
        ),
      ],
    );
  }

  void _resetHint(BuildContext context) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('Hold for 1 second to clear the E-STOP (both robots).'),
        duration: Duration(seconds: 2),
      ));
  }
}

/// Segmented A · B · BOTH control with a live status dot per robot.
class TargetSelector extends StatelessWidget {
  const TargetSelector({super.key, required this.fleet, required this.height});

  final Fleet fleet;
  final double height;

  @override
  Widget build(BuildContext context) {
    Widget seg(Target t, String label, List<RobotSlot> slots) {
      final selected = fleet.target == t;
      final fg = selected ? Colors.white : R3Colors.text;
      return GestureDetector(
        onTap: () => fleet.setTarget(t),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(horizontal: height * 0.42),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? R3Colors.text : Colors.transparent,
            borderRadius: BorderRadius.circular(height / 2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label,
                  style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w800,
                      fontSize: height * 0.3,
                      letterSpacing: height * 0.03)),
              for (final s in slots) ...[
                SizedBox(width: height * 0.12),
                _StatusDot(slot: s, size: height * 0.16),
              ],
            ],
          ),
        ),
      );
    }

    return Container(
      height: height,
      padding: EdgeInsets.all(height * 0.08),
      decoration: BoxDecoration(
        color: R3Colors.surface,
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(color: R3Colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          seg(Target.a, 'A', [fleet.a]),
          seg(Target.b, 'B', [fleet.b]),
          seg(Target.both, 'BOTH', const []),
        ],
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.slot, required this.size});

  final RobotSlot slot;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = slot.controller.isConnected
        ? R3Colors.accent
        : slot.reconnecting || slot.locked
            ? R3Colors.warn
            : const Color(0xFFC3C8CF);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: c),
    );
  }
}

/// Connection chip for the robot currently on screen.
class ConnectionBadge extends StatelessWidget {
  const ConnectionBadge({
    super.key,
    required this.slot,
    required this.height,
    required this.onTap,
  });

  final RobotSlot slot;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = slot.controller;
    final connected = c.linkState == LinkState.connected;
    final label = connected
        ? (c.robotName ?? '').toUpperCase()
        : slot.reconnecting
            ? 'RECONNECTING'
            : slot.locked
                ? 'WAITING'
                : 'CONNECT ${slot.label}';
    final color = connected
        ? R3Colors.accent
        : slot.locked
            ? R3Colors.warn
            : R3Colors.text;
    final fs = height * 0.28;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        height: height,
        child: R3Surface(
          radius: height / 2,
          fill: connected ? R3Colors.accentSoft : null,
          borderColor: connected ? R3Colors.accent : null,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: height * 0.4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  connected ? Icons.bluetooth_connected : Icons.bluetooth,
                  size: height * 0.4,
                  color: color,
                ),
                SizedBox(width: height * 0.14),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: height * 4.2),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: fs,
                      fontWeight: FontWeight.w800,
                      letterSpacing: fs * 0.08,
                    ),
                  ),
                ),
                if (slot.locked) ...[
                  SizedBox(width: height * 0.12),
                  Icon(Icons.lock, size: height * 0.32, color: color),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
