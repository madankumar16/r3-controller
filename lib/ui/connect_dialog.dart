import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../robot/controller.dart';
import '../robot/robot_link.dart';
import '../theme.dart';

Future<void> showConnectDialog(BuildContext context, RobotController c) =>
    showDialog<void>(
      context: context,
      builder: (_) => ConnectDialog(controller: c),
    );

class ConnectDialog extends StatefulWidget {
  const ConnectDialog({super.key, required this.controller});

  final RobotController controller;

  @override
  State<ConnectDialog> createState() => _ConnectDialogState();
}

class _ConnectDialogState extends State<ConnectDialog> {
  final _subs = <StreamSubscription<dynamic>>[];
  List<ScanResult> _results = const [];
  BluetoothAdapterState _adapter = BluetoothAdapterState.unknown;
  bool _supported = true;
  bool _scanning = false;
  String? _connectingId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    _supported = await FlutterBluePlus.isSupported;
    if (!mounted) return;
    if (!_supported) {
      setState(() {});
      return;
    }
    _subs.add(FlutterBluePlus.isScanning.listen((v) {
      if (mounted) setState(() => _scanning = v);
    }));
    _subs.add(FlutterBluePlus.onScanResults.listen((results) {
      if (!mounted) return;
      final named = results
          .where((r) =>
              r.advertisementData.advName.isNotEmpty ||
              r.device.platformName.isNotEmpty)
          .toList()
        ..sort((a, b) {
          final ra = _looksLikeRobot(a) ? 1 : 0;
          final rb = _looksLikeRobot(b) ? 1 : 0;
          if (ra != rb) return rb - ra;
          return b.rssi.compareTo(a.rssi);
        });
      setState(() => _results = named);
    }));
    _subs.add(FlutterBluePlus.adapterState.listen((s) {
      if (!mounted) return;
      final wasOn = _adapter == BluetoothAdapterState.on;
      setState(() => _adapter = s);
      // In a browser the device picker may only open from a click.
      if (s == BluetoothAdapterState.on && !wasOn && !kIsWeb) _scan();
    }));
  }

  bool _looksLikeRobot(ScanResult r) =>
      r.advertisementData.serviceUuids.any(RobotUuids.isRobotService) ||
      _name(r).toUpperCase().contains('R3');

  String _name(ScanResult r) => r.advertisementData.advName.isNotEmpty
      ? r.advertisementData.advName
      : r.device.platformName;

  Future<void> _scan() async {
    setState(() => _error = null);
    try {
      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 8),
        // Web Bluetooth only grants access to services named up front.
        webOptionalServices: [RobotUuids.nusService, RobotUuids.hm10Service],
      );
    } catch (e) {
      if (mounted) setState(() => _error = 'Scan failed: $e');
    }
  }

  Future<void> _connect(ScanResult r) async {
    await FlutterBluePlus.stopScan();
    setState(() {
      _connectingId = r.device.remoteId.str;
      _error = null;
    });
    try {
      final link = await BleRobotLink.connect(r.device);
      widget.controller.attach(link);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _connectingId = null;
          _error = 'Could not connect to ${_name(r)}: $e';
        });
      }
    }
  }

  void _demo() {
    widget.controller.attach(DemoRobotLink());
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    if (_supported) FlutterBluePlus.stopScan();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const title = TextStyle(
        fontWeight: FontWeight.w800, letterSpacing: 2, fontSize: 16);
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: const Color(0xFF141414),
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: R3Colors.panelLine),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560, maxHeight: size.height * 0.9),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(child: Text('CONNECT ROBOT', style: title)),
                  if (_scanning)
                    const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                  else if (_supported && _adapter == BluetoothAdapterState.on)
                    TextButton(onPressed: _scan, child: const Text('SCAN')),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              if (!_supported)
                const _Note('Bluetooth LE is not supported on this device.')
              else if (_adapter != BluetoothAdapterState.on &&
                  _adapter != BluetoothAdapterState.unknown)
                _Note(
                  'Bluetooth is off.',
                  action: !kIsWeb && defaultTargetPlatform == TargetPlatform.android
                      ? TextButton(
                          onPressed: () => FlutterBluePlus.turnOn(),
                          child: const Text('TURN ON'))
                      : null,
                ),
              if (_error != null) _Note(_error!, color: R3Colors.alert),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final r in _results)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          _looksLikeRobot(r)
                              ? Icons.precision_manufacturing
                              : Icons.bluetooth,
                          color: _looksLikeRobot(r)
                              ? R3Colors.text
                              : R3Colors.textDim,
                        ),
                        title: Text(_name(r)),
                        subtitle: Text('${r.device.remoteId.str}  ·  ${r.rssi} dBm'),
                        trailing: _connectingId == r.device.remoteId.str
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : null,
                        onTap: _connectingId == null ? () => _connect(r) : null,
                      ),
                    if (_supported && _results.isEmpty && !_scanning)
                      const _Note(kIsWeb
                          ? 'Tap SCAN and pick the robot in the browser\'s Bluetooth list.'
                          : 'No devices found. Power on the robot and tap SCAN.'),
                  ],
                ),
              ),
              const Divider(color: R3Colors.panelLine),
              ListTile(
                dense: true,
                leading: const Icon(Icons.smart_toy_outlined),
                title: const Text('Demo robot (simulated)'),
                subtitle: const Text('Try the controls without hardware'),
                onTap: _connectingId == null ? _demo : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text, {this.action, this.color = R3Colors.textDim});

  final String text;
  final Widget? action;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(child: Text(text, style: TextStyle(color: color))),
            if (action != null) action!,
          ],
        ),
      );
}
