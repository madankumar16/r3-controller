import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_blue_classic/flutter_blue_classic.dart' as classic;
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../robot/fleet.dart';
import '../robot/hub_link.dart';
import '../robot/robot_link.dart';
import '../theme.dart';

/// Connect / lock panel for one robot slot (A or B).
Future<void> showConnectDialog(BuildContext context, Fleet fleet, RobotSlot slot) =>
    showDialog<void>(
      context: context,
      builder: (_) => ConnectDialog(fleet: fleet, slot: slot),
    );

class ConnectDialog extends StatefulWidget {
  const ConnectDialog({super.key, required this.fleet, required this.slot});

  final Fleet fleet;
  final RobotSlot slot;

  @override
  State<ConnectDialog> createState() => _ConnectDialogState();
}

/// One row in the device list, from either radio.
class _Found {
  _Found.ble(ScanResult r)
      : kind = LinkKind.ble,
        id = r.device.remoteId.str,
        name = r.advertisementData.advName.isNotEmpty
            ? r.advertisementData.advName
            : r.device.platformName,
        rssi = r.rssi,
        robotLike = r.advertisementData.serviceUuids.any(RobotUuids.isRobotService),
        paired = false,
        ble = r.device;

  _Found.classic(classic.BluetoothDevice d)
      : kind = LinkKind.classic,
        id = d.address,
        name = d.name ?? d.alias ?? '',
        rssi = d.rssi,
        robotLike = false,
        paired = d.bondState == classic.BluetoothBondState.bonded,
        ble = null;

  final LinkKind kind;
  final String id;
  final String name;
  final int? rssi;
  final bool robotLike;
  final bool paired;
  final BluetoothDevice? ble;

  String get title => name.isNotEmpty ? name : 'Unnamed device';
  bool get looksLikeRobot {
    final n = name.toUpperCase();
    return robotLike || n.contains('R3') || n.startsWith('HC-0') || n.contains('ROBOT');
  }

  int get rank => (looksLikeRobot ? 4 : 0) + (paired ? 2 : 0) + (name.isNotEmpty ? 1 : 0);
}

class _ConnectDialogState extends State<ConnectDialog> {
  final _subs = <StreamSubscription<dynamic>>[];
  List<_Found> _ble = const [];
  final Map<String, _Found> _classic = {};
  BluetoothAdapterState _adapter = BluetoothAdapterState.unknown;
  bool _bleSupported = true;
  bool _bleScanning = false;
  bool _classicScanning = false;
  bool _lockAfterConnect = true;
  String? _busyId;
  String? _error;

  RobotSlot get slot => widget.slot;
  RobotSlot get otherSlot => slot.id == RobotId.a ? widget.fleet.b : widget.fleet.a;

  @override
  void initState() {
    super.initState();
    slot.addListener(_refresh);
    slot.controller.addListener(_refresh);
    _init();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _init() async {
    _bleSupported = await FlutterBluePlus.isSupported;
    if (!mounted) return;
    if (_bleSupported) {
      _subs.add(FlutterBluePlus.isScanning.listen((v) {
        if (mounted) setState(() => _bleScanning = v);
      }));
      _subs.add(FlutterBluePlus.onScanResults.listen((results) {
        if (!mounted) return;
        final all = results.map(_Found.ble).toList()
          ..sort((a, b) {
            final r = b.rank - a.rank;
            return r != 0 ? r : (b.rssi ?? -999).compareTo(a.rssi ?? -999);
          });
        setState(() => _ble = all);
      }));
      _subs.add(FlutterBluePlus.adapterState.listen((s) {
        if (!mounted) return;
        final wasOn = _adapter == BluetoothAdapterState.on;
        setState(() => _adapter = s);
        // In a browser the device picker may only open from a click.
        if (s == BluetoothAdapterState.on && !wasOn && !kIsWeb && _canPick) _scan();
      }));
    }
    if (classicSupported) {
      _subs.add(classicBluetooth.scanResults.listen((d) {
        if (mounted) setState(() => _classic[d.address] = _Found.classic(d));
      }));
      _subs.add(classicBluetooth.isScanning.listen((v) {
        if (mounted) setState(() => _classicScanning = v);
      }));
      _loadPaired();
    }
    setState(() {});
  }

  Future<void> _loadPaired() async {
    try {
      final paired = await classicBluetooth.bondedDevices ?? const [];
      if (!mounted) return;
      setState(() {
        for (final d in paired) {
          _classic[d.address] = _Found.classic(d);
        }
      });
    } catch (e) {
      debugPrint('Paired devices unavailable: $e');
    }
  }

  bool get _canPick => !slot.locked && !slot.controller.isConnected;

  Future<void> _scan() async {
    setState(() => _error = null);
    if (_bleSupported) {
      try {
        await FlutterBluePlus.startScan(
          timeout: const Duration(seconds: 8),
          // Web Bluetooth only grants access to services named up front.
          webOptionalServices: RobotUuids.uartServices,
        );
      } catch (e) {
        if (mounted) setState(() => _error = 'Scan failed: $e');
      }
    }
    if (classicSupported) {
      try {
        classicBluetooth.startScan();
      } catch (e) {
        debugPrint('Classic scan failed: $e');
      }
    }
  }

  Future<void> _stopScans() async {
    if (_bleSupported) {
      try {
        await FlutterBluePlus.stopScan();
      } catch (_) {}
    }
    if (classicSupported) {
      try {
        classicBluetooth.stopScan();
      } catch (_) {}
    }
  }

  bool _inUseByOther(_Found f) {
    final d = otherSlot.controller.device ?? otherSlot.lock;
    return d != null && d.kind == f.kind && d.id == f.id;
  }

  Future<void> _connect(_Found f) async {
    await _stopScans();
    setState(() {
      _busyId = f.id;
      _error = null;
    });
    try {
      final RobotLink link = f.kind == LinkKind.ble
          ? await BleRobotLink.connect(f.ble!)
          : await ClassicRobotLink.connect(f.id, f.name);
      slot.attach(link);
      if (_lockAfterConnect) await slot.lockToCurrent();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not connect to ${f.title}: $e');
    }
    if (mounted) setState(() => _busyId = null);
  }

  /// Asks for the address and code shown in Path Traffic Controller, then connects.
  Future<void> _connectHub() async {
    final entry = await showDialog<({String address, String code})>(
      context: context,
      builder: (_) => HubDialog(slotLabel: slot.label, known: otherSlot.lock ?? otherSlot.controller.device),
    );
    if (entry == null || !mounted) return;
    await _stopScans();
    setState(() {
      _busyId = 'hub';
      _error = null;
    });
    try {
      slot.attach(await HubRobotLink.connect(entry.address, entry.code, slot.label));
      if (_lockAfterConnect) await slot.lockToCurrent();
    } catch (e) {
      if (mounted) setState(() => _error = e is StateError ? e.message : '$e');
    }
    if (mounted) setState(() => _busyId = null);
  }

  Future<void> _demo() async {
    slot.attach(DemoRobotLink(name: 'DEMO-${slot.label}'));
    if (_lockAfterConnect) await slot.lockToCurrent();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    slot.removeListener(_refresh);
    slot.controller.removeListener(_refresh);
    _stopScans();
    super.dispose();
  }

  // ---- UI ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final scanning = _bleScanning || _classicScanning;
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560, maxHeight: size.height * 0.92),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 14, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _SlotBadge(label: slot.label),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Robot ${slot.label}',
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w700, color: R3Colors.text)),
                  ),
                  if (_canPick && scanning)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  else if (_canPick)
                    TextButton.icon(
                      onPressed: _scan,
                      icon: const Icon(Icons.radar, size: 18),
                      label: const Text('Scan'),
                    ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (slot.controller.isConnected || slot.locked)
                _currentPanel()
              else
                Flexible(child: _pickerPanel()),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 8),
                  child: Text(_error!, style: const TextStyle(color: R3Colors.alert, fontSize: 13)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Connected and/or locked: show the device and the lock controls.
  Widget _currentPanel() {
    final c = slot.controller;
    final connected = c.isConnected;
    final name = c.robotName ?? slot.lock?.name ?? '';
    final kind = (c.device ?? slot.lock)?.kind;
    final status = connected
        ? 'Connected'
        : slot.reconnecting
            ? 'Reconnecting...'
            : 'Waiting for robot - will reconnect automatically';
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: R3Colors.surface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Icon(
                  kind == LinkKind.classic
                      ? Icons.settings_input_antenna
                      : kind == LinkKind.demo
                          ? Icons.smart_toy_outlined
                          : kind == LinkKind.hub
                              ? Icons.wifi
                              : Icons.bluetooth,
                  color: connected ? R3Colors.accent : R3Colors.textDim,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 16, color: R3Colors.text)),
                      const SizedBox(height: 2),
                      Text(
                        '$status  ·  ${switch (kind) {
                          LinkKind.classic => 'Classic Bluetooth',
                          LinkKind.demo => 'Simulated',
                          LinkKind.hub => 'Wi-Fi via Path Traffic Controller',
                          _ => 'Bluetooth LE',
                        }}',
                        style: const TextStyle(color: R3Colors.textDim, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                if (slot.locked)
                  const Icon(Icons.lock, size: 18, color: R3Colors.accent),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (slot.locked)
            Text(
              'Locked: Robot ${slot.label} stays on this device and reconnects '
              'automatically until you unlock it.',
              style: const TextStyle(color: R3Colors.textDim, fontSize: 13),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: slot.locked
                    ? OutlinedButton.icon(
                        onPressed: slot.unlock,
                        icon: const Icon(Icons.lock_open, size: 18),
                        label: const Text('Unlock'),
                      )
                    : FilledButton.icon(
                        onPressed: connected ? slot.lockToCurrent : null,
                        icon: const Icon(Icons.lock, size: 18),
                        label: const Text('Lock to this robot'),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: slot.locked || !connected ? null : slot.disconnect,
                  icon: const Icon(Icons.link_off, size: 18),
                  label: const Text('Disconnect'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Not connected and not locked: list every device found.
  Widget _pickerPanel() {
    final classicList = _classic.values.toList()
      ..sort((a, b) {
        final r = b.rank - a.rank;
        return r != 0 ? r : (b.rssi ?? -999).compareTo(a.rssi ?? -999);
      });
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_bleSupported && !classicSupported)
          const _Note('Bluetooth is not supported here. Try the demo robot.')
        else if (_bleSupported &&
            _adapter != BluetoothAdapterState.on &&
            _adapter != BluetoothAdapterState.unknown)
          _Note('Bluetooth is off.',
              action: !kIsWeb && defaultTargetPlatform == TargetPlatform.android
                  ? TextButton(
                      onPressed: () => FlutterBluePlus.turnOn(),
                      child: const Text('Turn on'))
                  : null),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              const _Section('Wi-Fi'),
              ListTile(
                dense: true,
                enabled: _busyId == null,
                leading: const Icon(Icons.wifi, color: R3Colors.text),
                title: const Text('Through Path Traffic Controller'),
                subtitle: const Text('When the PC app is connected to the robots'),
                trailing: _busyId == 'hub'
                    ? const SizedBox(
                        width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.chevron_right, color: R3Colors.textDim),
                onTap: _connectHub,
              ),
              if (classicSupported) ...[
                _Section('Classic Bluetooth  ·  HC-05 / HC-06', count: classicList.length),
                for (final f in classicList) _tile(f),
                if (classicList.isEmpty)
                  const _Note('No paired modules yet. Pair HC-05/06 in Android Bluetooth '
                      'settings (PIN 1234), then tap Scan.'),
              ],
              if (_bleSupported) ...[
                _Section('Bluetooth LE', count: _ble.length),
                for (final f in _ble) _tile(f),
                if (_ble.isEmpty && !_bleScanning)
                  _Note(kIsWeb
                      ? 'Tap Scan and pick the robot in the browser\'s Bluetooth list.'
                      : 'No devices yet. Power on the robot and tap Scan.'),
              ],
              _Section('Try without hardware'),
              ListTile(
                dense: true,
                leading: const Icon(Icons.smart_toy_outlined, color: R3Colors.text),
                title: Text('Demo robot ${slot.label}'),
                subtitle: const Text('Simulated robot'),
                onTap: _busyId == null ? _demo : null,
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: R3Colors.border),
        SwitchListTile(
          dense: true,
          value: _lockAfterConnect,
          onChanged: (v) => setState(() => _lockAfterConnect = v),
          secondary: const Icon(Icons.lock_outline, size: 20),
          title: const Text('Lock to the robot I connect'),
          subtitle: const Text('Reconnects automatically until unlocked'),
        ),
      ],
    );
  }

  Widget _tile(_Found f) {
    final inUse = _inUseByOther(f);
    final busy = _busyId == f.id;
    final details = [
      f.id,
      if (f.rssi != null) '${f.rssi} dBm',
      if (f.paired) 'paired',
      if (inUse) 'in use by Robot ${otherSlot.label}',
    ].join('  ·  ');
    return ListTile(
      dense: true,
      enabled: !inUse && _busyId == null,
      leading: Icon(
        f.kind == LinkKind.classic ? Icons.settings_input_antenna : Icons.bluetooth,
        color: f.looksLikeRobot ? R3Colors.accent : R3Colors.textDim,
      ),
      title: Text(f.title,
          style: TextStyle(fontWeight: f.looksLikeRobot ? FontWeight.w700 : FontWeight.w500)),
      subtitle: Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: busy
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.chevron_right, color: R3Colors.textDim),
      onTap: () => _connect(f),
    );
  }
}

/// Address and pairing code of the Path Traffic Controller desktop app.
class HubDialog extends StatefulWidget {
  const HubDialog({super.key, required this.slotLabel, this.known});

  final String slotLabel;

  /// The other robot's device. If it uses the hub too, its address is reused.
  final SavedDevice? known;

  @override
  State<HubDialog> createState() => _HubDialogState();
}

class _HubDialogState extends State<HubDialog> {
  late final TextEditingController _address;
  late final TextEditingController _code;

  @override
  void initState() {
    super.initState();
    final k = widget.known;
    final parts = k != null && k.kind == LinkKind.hub ? HubRobotLink.partsOf(k) : null;
    _address = TextEditingController(text: parts?.address ?? (kIsWeb ? 'localhost' : ''));
    _code = TextEditingController(text: parts?.code ?? '');
    _address.addListener(_refresh);
    _code.addListener(_refresh);
  }

  void _refresh() => setState(() {});

  bool get _valid =>
      _address.text.trim().isNotEmpty && RegExp(r'^\d{6}$').hasMatch(_code.text.trim());

  @override
  void dispose() {
    _address.dispose();
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    if (_valid) {
      Navigator.of(context).pop((address: _address.text.trim(), code: _code.text.trim()));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: Text('Robot ${widget.slotLabel} through Path Traffic Controller'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('On the PC, open Path Traffic Controller and press Ctrl+Shift+P. '
                'Enter the address and code shown there.'),
            TextField(
              controller: _address,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Address, for example 192.168.1.5'),
            ),
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: const InputDecoration(labelText: '6-digit code'),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: _valid ? _submit : null, child: const Text('Connect')),
        ],
      );
}

class _SlotBadge extends StatelessWidget {
  const _SlotBadge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: R3Colors.text,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(label,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
      );
}

class _Section extends StatelessWidget {
  const _Section(this.text, {this.count});
  final String text;
  final int? count;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 8, 4),
        child: Text(
          count == null ? text.toUpperCase() : '${text.toUpperCase()}  ($count)',
          style: const TextStyle(
              color: R3Colors.textDim, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2),
        ),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text, {this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: [
            Expanded(
                child: Text(text, style: const TextStyle(color: R3Colors.textDim, fontSize: 13))),
            if (action != null) action!,
          ],
        ),
      );
}
