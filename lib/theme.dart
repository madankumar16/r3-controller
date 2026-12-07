import 'package:flutter/material.dart';

abstract final class R3Colors {
  // App chrome (white theme)
  static const background = Color(0xFFFFFFFF);
  static const surface = Color(0xFFF4F5F7);
  static const surfacePressed = Color(0xFFE3E7EC);
  static const border = Color(0xFFE1E4E9);
  static const text = Color(0xFF1B1F24);
  static const textDim = Color(0xFF8A919C);
  static const shadow = Color(0x1A1B1F24);
  static const accent = Color(0xFF0FA98F);
  static const accentSoft = Color(0xFFDDF5EF);
  static const warn = Color(0xFFF59E0B);
  static const alert = Color(0xFFE5484D);
  static const alertDark = Color(0xFFB4232A);

  // Digital screen
  static const lcdBezel = Color(0xFF23282F);
  static const lcdBg = Color(0xFF061310);
  static const lcdBgTop = Color(0xFF0C2621);
  static const lcd = Color(0xFF5CF2C9);
  static const lcdGlow = Color(0x995CF2C9);
  static const lcdDim = Color(0x225CF2C9);
  static const lcdWarn = Color(0xFFFFC24D);
  static const lcdAlert = Color(0xFFFF5A5A);
}

abstract final class R3Fonts {
  static const mono = 'monospace';
  static const monoFallback = ['RobotoMono', 'Menlo', 'Courier New', 'Courier'];
}

ThemeData buildR3Theme() => ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: R3Colors.background,
      colorScheme: const ColorScheme.light(
        primary: R3Colors.accent,
        surface: Colors.white,
        error: R3Colors.alert,
      ),
    );
