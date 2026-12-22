<img src="docs/logo.png" alt="R3 logo" width="96">

# R3 Controller

A landscape joystick app for the "Inspection Robot · R3". It drives the robot over Bluetooth LE, using either an ESP32 (Nordic UART Service) or an HM-10/HM-19 (`FFE0`/`FFE1`).

![R3 Controller](docs/screenshot.jpg)

## Download

### 📱 Android phone

**[⬇ Download the latest APK](https://github.com/madankumar16/r3-controller/releases/latest/download/r3-controller.apk)**

Or scan this code with your phone's camera:

<img src="docs/download-qr.svg" alt="QR code for the APK download" width="200">

1. Open the link on your phone. The APK downloads straight away.
2. Open the downloaded file. If Android asks, allow your browser to **install unknown apps**.
3. Open **R3 Controller**, tap **CONNECT**, and pick your robot. Choose **Demo robot** to try it without hardware.

Needs Android 7.0 or newer. Older versions are on the [Releases page](https://github.com/madankumar16/r3-controller/releases).

### 💻 Desktop or any browser

Open **https://madankumar16.github.io/r3-controller/** in Chrome or Edge. Bluetooth works there too, through the browser's Web Bluetooth. To install it as a desktop app, open the **⋮** menu and choose **Install R3 Controller**.

### 🛑 Manual override remote (Alpha and Bravo)

Open **https://madankumar16.github.io/r3-controller/remote/** in Chrome on an Android phone or a laptop, or scan this code:

<img src="docs/remote-qr.png" alt="QR code for the manual override remote" width="200">

To add it to the phone's home screen, open the **⋮** menu and choose **Add to Home screen**. After the first visit it also opens offline. Tap **DEMO** to try it without robots.

<img src="docs/remote-demo.jpg" alt="Manual override remote" width="260">

- The joystick works only while the selected robot reports `MANUAL`. **EMERGENCY STOP** goes to every connected robot.
- **EXPORT CSV** saves the log of emergency stops, mode changes, manual drives and alarms. It is kept on each device separately.
- The robots need firmware that uses the names `Alpha` / `Bravo` (the old names `InspBot-A` and `InspBot-B` also work), answers `MODE`, `DRIVE`, `STOP`, `ESTOP` and `PING`, and stops by itself after 300 ms without `DRIVE`. The sketch in `firmware/` does not do this yet. The remote has only been tested with simulated robots.
- Checks: serve this folder and open `/test/remote/remote_test.html`.

## Build it yourself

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
| A · B · BOTH | Pick which robot the joystick drives. Connect a robot to each of A and B; **BOTH** drives them together. |
| SWITCH ROBOT | On the digital screen. Goes from one robot to the other. In BOTH mode it only changes which robot's readings are shown. |
| CONNECT chip | Connect the robot on screen. The list shows **every** nearby device: Bluetooth LE devices of any kind, plus classic Bluetooth HC-05 / HC-06 modules on Android (pair them first in Android settings, PIN usually 1234). |
| Lock | When on (the default), the app remembers the robot, reconnects automatically on start-up or if the link drops, and won't use any other device for that slot until you tap **Unlock**. |
| Joystick | 8-way: drag the knob toward any of the 8 arrows (up, down, left, right and the 4 diagonals). It snaps onto that line so the robot gets a steady command; let go and it springs back and the robot stops. |
| SPD − / SPD + | Changes speed in steps of 10% (range 10–100%). |
| TEMP | Shows the robot's temperature. Turns red when it is too hot. |
| HORN | Sounds while held. |
| MANUAL | Drive with the joystick. |
| AUTO DRIVE | The robot drives itself, if its firmware supports it (`MODE:AUTO`). The joystick is off. The screen shows what the robot reports: waiting for the tape, driving or off. It ends on MANUAL, E-STOP, an obstacle ahead, too much tilt or heat, or a lost link, and never restarts by itself. |
| E-STOP | Fires on touch-down, stops **both** robots and latches. Hold for 1 second to reset. |

The digital screen in the middle shows:

- the link, signal strength and battery
- speed in seven-segment digits, with the current command
- a top view of the robot with parking-sensor arcs front and rear, plus the left and right IR sensors
- a tilt gauge, and line, wheel and gas readings if the robot sends them
- a status ticker: ALL CLEAR, warnings or alerts

The safety rules live in [lib/robot/safety.dart](lib/robot/safety.dart):

- A front distance under 20 cm, or an IR object, blocks forward.
- A rear distance under 20 cm blocks reverse.
- Tilt of 25° or more, or a temperature of 60 °C or more, blocks all movement.

A blocked direction's arrow on the joystick turns red, and the screen shows "BLOCKED".

## Protocol

The app and robot exchange ASCII lines ending in `\n`. The full list is in [lib/robot/protocol.dart](lib/robot/protocol.dart).

- App → robot: `MOVE:F|B|L|R|S`, `SPD:60`, `HORN:1`, `MODE:MANUAL|AUTO`, `ESTOP`, `RESET`, `PING`
- Robot → app: `TEL:BAT=91;FRONT=42;REAR=61;IRL=0;IRR=0;TILT=3;TEMP=34;AUTO=RUN`

While connected, the app sends a `MOVE` or `PING` every 150 ms. **The robot must stop if it hears nothing for 500 ms.** This deadman rule is what stops the robot if the phone drops the link.

## With Path Traffic Controller, PTC (Wi-Fi)

A robot accepts one Bluetooth connection at a time. When the [Path Traffic Controller](https://github.com/madankumar16/path-supervisor) desktop app is connected to the robots, drive them through it instead:

1. On the PC, open Path Traffic Controller and press **Ctrl+Shift+P**. It shows an address and a 6-digit code.
2. In R3, tap **Connect**, choose **Through Path Traffic Controller**, and enter both. The phone and the PC must be on the same Wi-Fi.

Moving the joystick takes over from a route that Path Traffic Controller is driving, and E-STOP stops it. In a browser this works only on the same PC, with the address `localhost`. The code is in [lib/robot/hub_link.dart](lib/robot/hub_link.dart).

## Robot firmware

[firmware/esp32_r3/esp32_r3.ino](firmware/esp32_r3/esp32_r3.ino) is a starting sketch for an ESP32. It implements the protocol, the deadman, the latching E-STOP and its own obstacle stop. Before use:

- Edit the pin map to match your wiring.
- Calibrate the battery reading.
- Fill in the tilt and temperature stubs.

For an HM-10 board, implement the same line protocol on the Arduino's serial port.
