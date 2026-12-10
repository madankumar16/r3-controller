// R3 robot firmware skeleton for ESP32 (Arduino-ESP32 core 2.x or 3.x).
// Speaks the R3 line protocol (see lib/robot/protocol.dart) over the
// Nordic UART Service so the Flutter app can find and drive it.
//
// Change the pin map and the sensor stubs to match your hardware.

#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

#define DEVICE_NAME "ROBOT-R3"
#define NUS_SERVICE "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
#define NUS_RX      "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"  // app writes here
#define NUS_TX      "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"  // we notify here

// ---- Pin map (TB6612 / L298N style dual motor driver) ---------------------
const int L_IN1 = 25, L_IN2 = 26, L_PWM = 27;
const int R_IN1 = 32, R_IN2 = 33, R_PWM = 14;
const int FRONT_TRIG = 4,  FRONT_ECHO = 16;   // HC-SR04
const int REAR_TRIG  = 17, REAR_ECHO  = 18;   // HC-SR04
const int IR_LEFT = 19, IR_RIGHT = 21;        // LOW = object (typical IR module)
const int LIGHT_PIN = 22, HORN_PIN = 23;
const int BAT_ADC = 34;                       // battery via voltage divider

// ---- Behaviour ------------------------------------------------------------
const uint32_t DEADMAN_MS   = 500;   // stop if the app goes quiet
const uint32_t TELEMETRY_MS = 200;
const uint32_t SENSOR_MS    = 100;
const int STOP_DISTANCE_CM  = 20;    // match SafetyLimits in the app
const int NO_ECHO_CM        = 400;

// ---- State ----------------------------------------------------------------
BLECharacteristic* txChar = nullptr;
volatile bool clientConnected = false;
QueueHandle_t lineQueue;
struct Line { char text[32]; };

char moveCmd = 'S';
int  speedPct = 60;
bool estop = false;
bool manualMode = true;
uint32_t lastCmdMs = 0;

int  frontCm = NO_ECHO_CM, rearCm = NO_ECHO_CM;
bool irLeft = false, irRight = false;

// ---- BLE callbacks (run on the BLE task: only queue, never drive) ---------
class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer*) override { clientConnected = true; }
  void onDisconnect(BLEServer*) override {
    clientConnected = false;
    BLEDevice::startAdvertising();
  }
};

class RxCallbacks : public BLECharacteristicCallbacks {
  String pending;
  void onWrite(BLECharacteristic* c) override {
    pending += String(c->getValue().c_str());
    int nl;
    while ((nl = pending.indexOf('\n')) >= 0) {
      String line = pending.substring(0, nl);
      pending.remove(0, nl + 1);
      line.trim();
      if (line.length() == 0) continue;
      Line item;
      line.toCharArray(item.text, sizeof(item.text));
      xQueueSend(lineQueue, &item, 0);
    }
    if (pending.length() > 128) pending = "";
  }
};

// ---- Hardware helpers -----------------------------------------------------
void setMotor(int in1, int in2, int pwm, int dir, int duty) {
  digitalWrite(in1, dir > 0 ? HIGH : LOW);
  digitalWrite(in2, dir < 0 ? HIGH : LOW);
  analogWrite(pwm, dir == 0 ? 0 : duty);
}

// Internal one-letter move codes. Diagonals arrive as two letters on the
// wire (MOVE:FL, FR, BL, BR) and are mapped to Q, E, Z, C here.
char parseMove(const char* m) {
  if (strcmp(m, "FL") == 0) return 'Q';
  if (strcmp(m, "FR") == 0) return 'E';
  if (strcmp(m, "BL") == 0) return 'Z';
  if (strcmp(m, "BR") == 0) return 'C';
  if (strlen(m) == 1 && strchr("FBLRS", m[0])) return m[0];
  return 'S';  // unknown -> stop
}

bool isForward(char c)  { return c == 'F' || c == 'Q' || c == 'E'; }
bool isBackward(char c) { return c == 'B' || c == 'Z' || c == 'C'; }

void drive(char c) {
  int duty = map(speedPct, 0, 100, 0, 255);
  int slow = duty / 3;  // inner wheel on a diagonal (gentle arc)
  switch (c) {
    case 'F': setMotor(L_IN1, L_IN2, L_PWM,  1, duty); setMotor(R_IN1, R_IN2, R_PWM,  1, duty); break;
    case 'B': setMotor(L_IN1, L_IN2, L_PWM, -1, duty); setMotor(R_IN1, R_IN2, R_PWM, -1, duty); break;
    case 'L': setMotor(L_IN1, L_IN2, L_PWM, -1, duty); setMotor(R_IN1, R_IN2, R_PWM,  1, duty); break;
    case 'R': setMotor(L_IN1, L_IN2, L_PWM,  1, duty); setMotor(R_IN1, R_IN2, R_PWM, -1, duty); break;
    case 'Q': setMotor(L_IN1, L_IN2, L_PWM,  1, slow); setMotor(R_IN1, R_IN2, R_PWM,  1, duty); break; // FL
    case 'E': setMotor(L_IN1, L_IN2, L_PWM,  1, duty); setMotor(R_IN1, R_IN2, R_PWM,  1, slow); break; // FR
    case 'Z': setMotor(L_IN1, L_IN2, L_PWM, -1, slow); setMotor(R_IN1, R_IN2, R_PWM, -1, duty); break; // BL
    case 'C': setMotor(L_IN1, L_IN2, L_PWM, -1, duty); setMotor(R_IN1, R_IN2, R_PWM, -1, slow); break; // BR
    default:  setMotor(L_IN1, L_IN2, L_PWM,  0, 0);    setMotor(R_IN1, R_IN2, R_PWM,  0, 0);    break;
  }
}

// Returns distance in cm, or -1 if no echo within ~4 m.
int readDistanceCm(int trig, int echo) {
  digitalWrite(trig, LOW);  delayMicroseconds(2);
  digitalWrite(trig, HIGH); delayMicroseconds(10);
  digitalWrite(trig, LOW);
  unsigned long us = pulseIn(echo, HIGH, 25000);
  return us == 0 ? -1 : (int)(us / 58);
}

int batteryPercent() {
  // TODO: calibrate. Assumes a 2S Li-ion pack (6.4 V empty, 8.4 V full)
  // through a 1:3 divider into the 3.3 V ADC.
  float v = analogReadMilliVolts(BAT_ADC) / 1000.0f * 3.0f;
  int pct = (int)((v - 6.4f) / (8.4f - 6.4f) * 100.0f);
  return constrain(pct, 0, 100);
}

int tiltDegrees() { return 0; }                         // TODO: MPU6050 etc.
int temperatureC() { return (int)temperatureRead(); }   // ESP32 die temp; TODO: real sensor

void readSensors() {
  int f = readDistanceCm(FRONT_TRIG, FRONT_ECHO);
  int r = readDistanceCm(REAR_TRIG, REAR_ECHO);
  frontCm = f < 0 ? NO_ECHO_CM : f;
  rearCm  = r < 0 ? NO_ECHO_CM : r;
  irLeft  = digitalRead(IR_LEFT) == LOW;
  irRight = digitalRead(IR_RIGHT) == LOW;
}

void sendLine(const char* s) {
  if (!clientConnected || txChar == nullptr) return;
  txChar->setValue((uint8_t*)s, strlen(s));
  txChar->notify();
}

void runSelfTest() {
  // Ultrasonic sensors must see *something* within 4 m (hold a hand in front).
  bool frontOk = false, rearOk = false;
  for (int i = 0; i < 3; i++) {
    if (readDistanceCm(FRONT_TRIG, FRONT_ECHO) > 0) frontOk = true;
    if (readDistanceCm(REAR_TRIG, REAR_ECHO) > 0) rearOk = true;
    delay(30);
  }
  if (!frontOk)               sendLine("TEST:FAIL:FRONT NO ECHO\n");
  else if (!rearOk)           sendLine("TEST:FAIL:REAR NO ECHO\n");
  else if (batteryPercent() <= 0) sendLine("TEST:FAIL:BATTERY ADC\n");
  else                        sendLine("TEST:PASS\n");
}

void handleCommand(const char* s) {
  lastCmdMs = millis();
  if (strncmp(s, "MOVE:", 5) == 0) {
    moveCmd = (estop || !manualMode) ? 'S' : parseMove(s + 5);
  } else if (strncmp(s, "SPD:", 4) == 0) {
    speedPct = constrain(atoi(s + 4), 0, 100);
  } else if (strncmp(s, "LIGHT:", 6) == 0) {
    digitalWrite(LIGHT_PIN, s[6] == '1' ? HIGH : LOW);
  } else if (strncmp(s, "HORN:", 5) == 0) {
    digitalWrite(HORN_PIN, (s[5] == '1' && !estop) ? HIGH : LOW);
  } else if (strcmp(s, "MODE:MANUAL") == 0) {
    manualMode = true;
  } else if (strcmp(s, "MODE:AUTO") == 0) {
    manualMode = false;
    moveCmd = 'S';  // TODO: hand over to your autonomous routine
  } else if (strcmp(s, "TEST") == 0) {
    runSelfTest();
  } else if (strcmp(s, "ESTOP") == 0) {
    estop = true;
    moveCmd = 'S';
    digitalWrite(HORN_PIN, LOW);
  } else if (strcmp(s, "RESET") == 0) {
    estop = false;
  }
  // PING: only refreshes lastCmdMs.
}

void setup() {
  Serial.begin(115200);
  int outs[] = {L_IN1, L_IN2, L_PWM, R_IN1, R_IN2, R_PWM, FRONT_TRIG, REAR_TRIG, LIGHT_PIN, HORN_PIN};
  for (int p : outs) { pinMode(p, OUTPUT); digitalWrite(p, LOW); }
  pinMode(FRONT_ECHO, INPUT);
  pinMode(REAR_ECHO, INPUT);
  pinMode(IR_LEFT, INPUT_PULLUP);
  pinMode(IR_RIGHT, INPUT_PULLUP);

  lineQueue = xQueueCreate(16, sizeof(Line));

  BLEDevice::init(DEVICE_NAME);
  BLEServer* server = BLEDevice::createServer();
  server->setCallbacks(new ServerCallbacks());
  BLEService* service = server->createService(NUS_SERVICE);

  txChar = service->createCharacteristic(NUS_TX, BLECharacteristic::PROPERTY_NOTIFY);
  txChar->addDescriptor(new BLE2902());

  BLECharacteristic* rx = service->createCharacteristic(
      NUS_RX, BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR);
  rx->setCallbacks(new RxCallbacks());

  service->start();
  BLEAdvertising* adv = BLEDevice::getAdvertising();
  adv->addServiceUUID(NUS_SERVICE);
  adv->setScanResponse(true);
  BLEDevice::startAdvertising();
  Serial.println("R3 ready, advertising as " DEVICE_NAME);
}

void loop() {
  static uint32_t lastSensor = 0, lastTelemetry = 0;
  uint32_t now = millis();

  Line item;
  while (xQueueReceive(lineQueue, &item, 0) == pdTRUE) handleCommand(item.text);

  if (now - lastSensor >= SENSOR_MS) { lastSensor = now; readSensors(); }

  // Firmware-side safety: never trust the app alone.
  char out = moveCmd;
  if (!clientConnected || estop || millis() - lastCmdMs > DEADMAN_MS) out = 'S';
  if (isForward(out) && (frontCm < STOP_DISTANCE_CM || irLeft || irRight)) out = 'S';
  if (isBackward(out) && rearCm < STOP_DISTANCE_CM) out = 'S';
  drive(out);

  if (clientConnected && now - lastTelemetry >= TELEMETRY_MS) {
    lastTelemetry = now;
    char buf[96];
    snprintf(buf, sizeof(buf), "TEL:BAT=%d;FRONT=%d;REAR=%d;IRL=%d;IRR=%d;TILT=%d;TEMP=%d\n",
             batteryPercent(), frontCm, rearCm, irLeft ? 1 : 0, irRight ? 1 : 0,
             tiltDegrees(), temperatureC());
    sendLine(buf);
  }
}
