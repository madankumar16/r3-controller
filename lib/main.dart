import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'robot/fleet.dart';
import 'theme.dart';
import 'ui/controller_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  // Locked robots are restored (and reconnected) as soon as the app starts.
  final prefs = await SharedPreferences.getInstance();
  runApp(R3App(fleet: Fleet(prefs)));
}

class R3App extends StatefulWidget {
  const R3App({super.key, required this.fleet});

  final Fleet fleet;

  @override
  State<R3App> createState() => _R3AppState();
}

class _R3AppState extends State<R3App> {
  @override
  void dispose() {
    widget.fleet.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'R3 Controller',
      debugShowCheckedModeBanner: false,
      theme: buildR3Theme(),
      home: ControllerScreen(fleet: widget.fleet),
    );
  }
}
