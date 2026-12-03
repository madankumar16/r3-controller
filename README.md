# R3 Controller

A landscape Flutter app for the "Inspection Robot · R3" joystick design. It drives the robot over Bluetooth LE, using either an ESP32 (Nordic UART Service) or an HM-10/HM-19 (`FFE0`/`FFE1`).

## Setup

1. Install the [Flutter SDK](https://docs.flutter.dev/get-started/install/windows/mobile). For Android you also need Android Studio, which provides the Android SDK. Then run `flutter doctor` until it's clean.
2. Generate the native Android and iOS shells in this folder. `flutter create` won't overwrite the existing `lib/`, `pubspec.yaml` or the BLE-ready `AndroidManifest.xml`. You need `--project-name` because the folder name contains a space.

   ```powershell
   flutter create . --project-name r3_controller --org com.example --platforms android,ios
   ```

3. **iOS only.** Add the following inside `<dict>` in `ios/Runner/Info.plist`:

   ```xml
   <key>NSBluetoothAlwaysUsageDescription</key>
   <string>Bluetooth is used to drive the R3 robot.</string>
   <key>UISupportedInterfaceOrientations</key>
   <array>
     <string>UIInterfaceOrientationLandscapeLeft</string>
     <string>UIInterfaceOrientationLandscapeRight</string>
   </array>
   ```

4. Fetch the packages, run the tests, then run the app on a phone:

   ```powershell
   flutter pub get
   flutter test
   flutter run
   ```

Tap **CONNECT** in the top right to scan. Devices that advertise the robot's UART service, or that have "R3" in their name, appear first. Choose **Demo robot (simulated)** to try the UI without any hardware.

## Controls

| Control | Behaviour |
|---|---|
| LEFT / RIGHT / UP / DOWN | Press and hold to drive, release to stop. Multitouch works, and the most recent press wins. |
| SPD − / SPD + | Changes speed in steps of 10% (range 10–100%). |
| LIGHT | Toggles the light. |
| HORN | Sounds while held. |
| MANUAL | Switches between manual and auto mode. In auto mode the drive buttons are disabled. |
| TEST SENSOR | Asks the robot to run a self-test. The result shows in the banner. |
| E-STOP | Fires on touch-down, stops the robot and latches. Hold for 1 second to reset. |

The safety rules live in [lib/robot/safety.dart](lib/robot/safety.dart):

- A front distance under 20 cm, or an IR object, blocks forward.
- A rear distance under 20 cm blocks reverse.
- Tilt of 25° or more, or a temperature of 60 °C or more, blocks all movement.

Blocked buttons turn red and show "BLOCKED".

## Protocol

The app and robot exchange ASCII lines ending in `\n`. The full list is in [lib/robot/protocol.dart](lib/robot/protocol.dart).

- App → robot: `MOVE:F|B|L|R|S`, `SPD:60`, `LIGHT:1`, `HORN:1`, `MODE:MANUAL|AUTO`, `TEST`, `ESTOP`, `RESET`, `PING`
- Robot → app: `TEL:BAT=91;FRONT=42;REAR=61;IRL=0;IRR=0;TILT=3;TEMP=34`, `TEST:PASS`, `TEST:FAIL:<reason>`

While connected, the app sends a `MOVE` or `PING` every 150 ms. **The robot must stop if it hears nothing for 500 ms.** This deadman rule is what stops the robot if the phone drops the link.

## Robot firmware

[firmware/esp32_r3/esp32_r3.ino](firmware/esp32_r3/esp32_r3.ino) is a starting sketch for an ESP32. It implements the protocol, the deadman, the latching E-STOP and its own obstacle stop. Before use:

- Edit the pin map to match your wiring.
- Calibrate the battery reading.
- Fill in the tilt and temperature stubs.

For an HM-10 board, implement the same line protocol on the Arduino's serial port.
