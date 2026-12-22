import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'robot_link.dart';

/// Drives a robot through the Path Traffic Controller desktop app over Wi-Fi.
///
/// A robot accepts one Bluetooth connection only. When Path Traffic Controller holds
/// it, this link goes: R3 --Wi-Fi--> Path Traffic Controller --Bluetooth--> robot. The
/// lines are the same ones as over Bluetooth (see protocol.dart).
///
/// First message: `HELLO:<6-digit code>:<A|B>`, answered by `OK:<robot name>`
/// or `ERR:<reason>`. The hub then sends `HUB:OK` every second.
class HubRobotLink implements RobotLink {
  HubRobotLink._(this._channel, this.address, this.code, this.slot);

  static const defaultPort = 8765;

  /// No message from the hub for this long means the Wi-Fi link is gone.
  static const silence = Duration(seconds: 4);

  /// Opens the link. [slot] is 'A' or 'B'; [address] may include a port.
  static Future<HubRobotLink> connect(String address, String code, String slot) async {
    final uri = hubUri(address);
    final channel = WebSocketChannel.connect(uri);
    final link = HubRobotLink._(channel, address, code, slot);
    try {
      await channel.ready.timeout(const Duration(seconds: 6));
      link._listen();
      channel.sink.add('HELLO:$code:$slot');
      await link._accepted.future.timeout(const Duration(seconds: 4));
      return link;
    } on StateError {
      await link.disconnect();
      rethrow;
    } catch (_) {
      await link.disconnect();
      throw StateError('Path Traffic Controller was not found at $address. Check that it is '
          'open on the PC and that both are on the same Wi-Fi.');
    }
  }

  static Uri hubUri(String address) {
    final parsed = Uri.tryParse('ws://${address.trim()}');
    if (parsed == null || parsed.host.isEmpty) {
      throw StateError('"$address" is not a valid address.');
    }
    return Uri(
        scheme: 'ws', host: parsed.host, port: parsed.hasPort ? parsed.port : defaultPort);
  }

  /// The saved id holds everything needed to reopen the link.
  static Future<HubRobotLink> reopen(SavedDevice d) {
    final p = partsOf(d);
    return connect(p.address, p.code, p.slot);
  }

  static ({String address, String code, String slot}) partsOf(SavedDevice d) {
    final p = d.id.split('|');
    if (p.length != 3) throw StateError('Saved robot is damaged. Unlock and connect again.');
    return (address: p[0], code: p[1], slot: p[2]);
  }

  final WebSocketChannel _channel;
  final String address;
  final String code;
  final String slot;

  final _state = ValueNotifier(LinkState.connecting);
  final _rssi = ValueNotifier<int?>(null);
  final _lines = StreamController<String>.broadcast();
  final _accepted = Completer<void>();
  StreamSubscription<dynamic>? _sub;
  Timer? _watchdog;
  String _name = '';

  @override
  String get name => _name;
  @override
  ValueListenable<LinkState> get state => _state;
  @override
  ValueListenable<int?> get rssi => _rssi;
  @override
  Stream<String> get lines => _lines.stream;
  @override
  SavedDevice get saved => SavedDevice(LinkKind.hub, '$address|$code|$slot', name);

  void _listen() {
    _sub = _channel.stream.listen(
      (data) => _onMessage(data.toString().trim()),
      onDone: _markDisconnected,
      onError: (Object _) => _markDisconnected(),
    );
  }

  void _onMessage(String line) {
    _watchdog?.cancel();
    _watchdog = Timer(silence, _markDisconnected);
    if (_accepted.isCompleted) {
      if (!line.startsWith('HUB:')) _lines.add(line);
    } else if (line.startsWith('OK:')) {
      _name = line.length > 3 ? line.substring(3) : 'Robot $slot';
      _state.value = LinkState.connected;
      _accepted.complete();
    } else if (line.startsWith('ERR:')) {
      _accepted.completeError(StateError(switch (line.substring(4)) {
        'CODE' => 'Wrong code. Press Ctrl+Shift+P in Path Traffic Controller to see it.',
        'WAIT' => 'Too many wrong codes. Wait a minute and try again.',
        'NOROBOT' => 'Path Traffic Controller is not connected to Robot $slot yet.',
        _ => 'Path Traffic Controller refused the connection.',
      }));
    }
  }

  void _markDisconnected() {
    _watchdog?.cancel();
    if (!_accepted.isCompleted) {
      _accepted.completeError(TimeoutException('closed'));
    }
    _state.value = LinkState.disconnected;
  }

  @override
  Future<void> send(String line) async {
    if (_state.value == LinkState.connected) _channel.sink.add(line);
  }

  @override
  Future<void> disconnect() async {
    _watchdog?.cancel();
    await _sub?.cancel();
    _state.value = LinkState.disconnected;
    // Not awaited: closing a dead Wi-Fi link can take a long time.
    unawaited(_channel.sink.close().catchError((Object _) {}));
  }
}
