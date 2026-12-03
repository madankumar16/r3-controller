import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'robot/controller.dart';
import 'theme.dart';
import 'ui/controller_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const R3App());
}

class R3App extends StatefulWidget {
  const R3App({super.key});

  @override
  State<R3App> createState() => _R3AppState();
}

class _R3AppState extends State<R3App> {
  final _controller = RobotController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'R3 Controller',
      debugShowCheckedModeBanner: false,
      theme: buildR3Theme(),
      home: ControllerScreen(controller: _controller),
    );
  }
}
