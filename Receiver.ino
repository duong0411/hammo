#include <HardwareSerial.h>
#include <SPI.h>
#include <Adafruit_GFX.h>
#include <Adafruit_ILI9341.h>
#include <WiFi.h>
#include <WebServer.h>
#include <DNSServer.h>
#include <Preferences.h>
#include <WebSocketsClient.h>
#include <MQTTPubSubClient.h>
#include <math.h>
#include <stdarg.h>

// Buffer MQTT (JSON vitals) — giong SmartHome_ESP8266
using MqttClient512 = arduino::mqtt::PubSubClient<512>;

// Forward decls (goi tu updateAlert truoc khi dinh nghia layout)
void drawFooterLine(const String &text, uint16_t color);

// ================================================================
// 1. CẤU HÌNH CHÂN MÀN HÌNH TFT LCD 2.4" ILI9341 (SPI)
// ================================================================
#define TFT_CS   15
#define TFT_DC    2
#define TFT_RST   4

Adafruit_ILI9341 tft = Adafruit_ILI9341(TFT_CS, TFT_DC, TFT_RST);

// ================================================================
// 2. CẤU HÌNH CHÂN MODULE LORA AS32-TTL-100
// ================================================================
#define LORA_RX_PIN 16
#define LORA_TX_PIN 17
#define PIN_M0      21
#define PIN_M1      22
#define PIN_AUX     27

// ================================================================
// 3. NÚT BOOT + WIFI CONFIG PORTAL
// ================================================================
#define PIN_BOOT            0       // Nút BOOT trên ESP32 (kéo GND khi nhấn)
#define BOOT_HOLD_MS        5000    // Giữ 5 giây để mở portal
#define AP_SSID             "HamMo-Config"
#define AP_PASS             "12345678"   // Tối thiểu 8 ký tự (để trống "" nếu muốn mở)
#define WIFI_CONNECT_TIMEOUT_MS 12000

// ================================================================
// 3b. MQTT qua WSS — giong SmartHome_ESP8266 (host/port/topic co dinh)
// Thu vien: WebSockets + MQTTPubSubClient
// Publish: tele/{device}/status
// ================================================================
#define MQTT_HOST    "mqtt.duynguyen.io.vn"
#define MQTT_PORT    443
#define MQTT_PATH    "/mqtt"
#define MQTT_RECONNECT_MS  5000

#define CHIP_ID      "hammo"
#define DEV_CO       "hammo_co"
#define DEV_CH4      "hammo_ch4"
#define DEV_FALL     "hammo_fall"
#define DEV_STATUS   "hammo_status"
#define DEV_WARMING  "hammo_warming"
#define DEV_ACCEL    "hammo_accel"
#define DEV_GYRO     "hammo_gyro"
#define DEV_VITALS   "hammo_vitals"

// ================================================================
// 4. LED + CÒI CẢNH BÁO
// ================================================================
// LED: anode -> GPIO qua điện trở 220Ω, cathode -> GND (active-HIGH)
// Còi: kích hoạt mức THẤP — LOW = kêu, HIGH = tắt (giống bộ phát)
#define PIN_ALERT_LED   25
#define PIN_BUZZER      19   // D19 — không dùng chung SPI MISO TFT
#define BUZZER_ACTIVE_LOW  1
#define ALERT_LINK_TIMEOUT_MS 15000  // Không còn bản tin hợp lệ -> tắt cảnh báo

enum AlertLevel : uint8_t {
  ALERT_OK = 0,
  ALERT_WARN = 1,
  ALERT_DANGER = 2
};

AlertLevel currentAlert = ALERT_OK;
String alertReason = "";
unsigned long lastAlertToggleMs = 0;
bool alertOutputOn = false;
bool hasValidSensorLink = false;
unsigned long lastValidSensorMs = 0;

HardwareSerial LoRaSerial(2);
WebServer server(80);
DNSServer dnsServer;
Preferences wifiPrefs;
WebSocketsClient wsClient;
MqttClient512 mqttClient;

bool configPortalActive = false;
unsigned long bootPressStart = 0;
bool bootWasPressed = false;
bool bootTriggered = false;

String wifiSsid = "";
String wifiPass = "";
bool wifiConnected = false;
bool lastGlobeConnected = false;
unsigned long lastWifiCheckMs = 0;
unsigned long lastMqttReconnectMs = 0;

unsigned long packetCount = 0;
unsigned long lastPacketTime = 0;

// Biểu tượng quả cầu mạng trên thanh tiêu đề (góc phải)
#define GLOBE_CX  302
#define GLOBE_CY   12
#define GLOBE_R     8

// ================================================================
// LAYOUT TFT 2.4" ILI9341 — 320x240 (setRotation 3)
// Adafruit size1 = 6x8px/ký tự | size2 = 12x16px
// ================================================================
#define UI_HDR_Y        0
#define UI_HDR_H       24
#define UI_BAR_Y       24
#define UI_BAR_H       16
#define UI_STATUS_Y    42
#define UI_STATUS_H    34
#define UI_GAS_X        4
#define UI_GAS_Y       80
#define UI_GAS_W      200
#define UI_GAS_H       78
#define UI_THR_X        4
#define UI_THR_Y      162
#define UI_THR_W      200
#define UI_THR_H       48
#define UI_MPU_X      208
#define UI_MPU_Y       80
#define UI_MPU_W      108
#define UI_MPU_H      130
#define UI_FOOT_Y     220
#define UI_FOOT_H      20

// Vùng giá trị khí (xóa sạch trước khi in)
#define UI_CO_VAL_X    48
#define UI_CO_VAL_Y    98
#define UI_CH4_VAL_X   48
#define UI_CH4_VAL_Y  128
#define UI_GAS_VAL_W  118
#define UI_GAS_VAL_H   20

struct ParsedSensors {
  bool valid;
  unsigned long id;
  float ax, ay, az;
  float gx, gy, gz;
  float coPpm;
  float ch4Ppm;
  bool fall;
  bool warming;  // bộ phát đang nóng máy cảm biến khí
};

#define CO_WARN_PPM    25.0f
#define CO_DANGER_PPM  50.0f
#define CH4_WARN_PPM   5000.0f
#define CH4_DANGER_PPM 10000.0f

// Chu kỳ nhấp nháy / kêu (ms)
#define ALERT_WARN_PERIOD_MS    800
#define ALERT_DANGER_PERIOD_MS  250

void setAlertOutputs(bool on) {
  digitalWrite(PIN_ALERT_LED, on ? HIGH : LOW);
#if BUZZER_ACTIVE_LOW
  digitalWrite(PIN_BUZZER, on ? LOW : HIGH);   // LOW = kêu
#else
  digitalWrite(PIN_BUZZER, on ? HIGH : LOW);
#endif
  alertOutputOn = on;
}

void silenceAlerts() {
  currentAlert = ALERT_OK;
  alertReason = "";
  setAlertOutputs(false);
}

AlertLevel evaluateAlerts(float coPpm, float ch4Ppm, bool fall, bool warming, String &reason) {
  reason = "";
  if (fall) {
    reason = "NGA / SOS - kiem tra ngay!";
    return ALERT_DANGER;
  }

  // Đang nóng máy: không cảnh báo khí (ppm có thể ảo cao)
  if (warming) {
    reason = "Dong ho dang nong may khi...";
    return ALERT_OK;
  }

  bool coDanger = (coPpm >= CO_DANGER_PPM);
  bool ch4Danger = (ch4Ppm >= CH4_DANGER_PPM);
  bool coWarn = (coPpm >= CO_WARN_PPM);
  bool ch4Warn = (ch4Ppm >= CH4_WARN_PPM);

  if (coDanger || ch4Danger) {
    if (coDanger && ch4Danger) reason = "NGUY HIEM: CO+CH4 cao!";
    else if (coDanger) reason = "NGUY HIEM: CO cao!";
    else reason = "NGUY HIEM: CH4 cao!";
    return ALERT_DANGER;
  }
  if (coWarn || ch4Warn) {
    if (coWarn && ch4Warn) reason = "CANH BAO: CO+CH4 tang";
    else if (coWarn) reason = "CANH BAO: CO tang";
    else reason = "CANH BAO: CH4 tang";
    return ALERT_WARN;
  }
  reason = "An toan";
  return ALERT_OK;
}

void updateAlertFromSensors(float coPpm, float ch4Ppm, bool fall, bool warming) {
  if (configPortalActive) {
    silenceAlerts();
    return;
  }

  hasValidSensorLink = true;
  lastValidSensorMs = millis();

  String reason;
  AlertLevel level = evaluateAlerts(coPpm, ch4Ppm, fall, warming, reason);
  if (level != currentAlert || reason != alertReason) {
    currentAlert = level;
    alertReason = reason;
    lastAlertToggleMs = 0;
    Serial.printf(">> ALERT [%s] CO=%.1f CH4=%.0f FALL=%d WARM=%d\n",
                  level == ALERT_DANGER ? "DANGER" : (level == ALERT_WARN ? "WARN" : "OK"),
                  coPpm, ch4Ppm, fall ? 1 : 0, warming ? 1 : 0);

    uint16_t fc = ILI9341_GREEN;
    if (level == ALERT_DANGER) fc = ILI9341_RED;
    else if (level == ALERT_WARN) fc = ILI9341_ORANGE;
    else if (warming) fc = ILI9341_CYAN;
    drawFooterLine(alertReason, fc);
  }

  if (level == ALERT_OK) setAlertOutputs(false);
}

void handleAlertOutputs() {
  // Chưa có / mất liên kết với bộ phát -> không được kêu
  if (!hasValidSensorLink ||
      (millis() - lastValidSensorMs > ALERT_LINK_TIMEOUT_MS)) {
    if (hasValidSensorLink && (millis() - lastValidSensorMs > ALERT_LINK_TIMEOUT_MS)) {
      hasValidSensorLink = false;
      Serial.println(">> Mat lien ket bo phat -> tat canh bao");
      silenceAlerts();
    } else if (alertOutputOn || currentAlert != ALERT_OK) {
      silenceAlerts();
    }
    return;
  }

  if (configPortalActive || currentAlert == ALERT_OK) {
    if (alertOutputOn) setAlertOutputs(false);
    return;
  }

  unsigned long period = (currentAlert == ALERT_DANGER)
                           ? ALERT_DANGER_PERIOD_MS
                           : ALERT_WARN_PERIOD_MS;

  if (millis() - lastAlertToggleMs >= period) {
    lastAlertToggleMs = millis();
    setAlertOutputs(!alertOutputOn);
  }
}

void waitLoRaReady() {
  unsigned long startWait = millis();
  while (digitalRead(PIN_AUX) == LOW) {
    if (millis() - startWait > 2000) break;
    delay(5);
  }
}

void setupLoRaMaxDistance() {
  Serial.println("\n--- THIET LAP CAU HINH MAX DISTANCE CHO LORA RECEIVER ---");
  digitalWrite(PIN_M0, HIGH);
  digitalWrite(PIN_M1, HIGH);
  delay(150);
  while (LoRaSerial.available()) LoRaSerial.read();

  uint8_t configCmd[6] = {0xC0, 0x00, 0x00, 0x18, 0x17, 0x44};
  LoRaSerial.write(configCmd, 6);
  LoRaSerial.flush();
  delay(200);

  if (LoRaSerial.available() >= 6) {
    uint8_t resp[6];
    LoRaSerial.readBytes(resp, 6);
    if (resp[0] == 0xC0 && resp[3] == 0x18) {
      Serial.println(">> [RECEIVER OK]: Air Data Rate = 0.3 kbps | Power: 20dBm | FEC: ON");
    }
  }

  digitalWrite(PIN_M0, LOW);
  digitalWrite(PIN_M1, LOW);
  delay(150);
  waitLoRaReady();
  Serial.println("--- LORA RECEIVER DA VAO CHE DO LANG NGHE ---\n");
}

ParsedSensors parseSensorPacket(const String &msg) {
  ParsedSensors p = {};
  p.valid = false;
  p.fall = false;
  p.warming = false;
  if (!msg.startsWith("HM#")) return p;

  int idEnd = msg.indexOf('|');
  if (idEnd < 0) return p;
  p.id = msg.substring(3, idEnd).toInt();

  int aPos = msg.indexOf("|A:");
  int gPos = msg.indexOf("|G:");
  int coPos = msg.indexOf("|CO:");
  int ch4Pos = msg.indexOf("|CH4:");
  int fPos = msg.indexOf("|F:");
  int wPos = msg.indexOf("|W:");
  if (aPos < 0 || gPos < 0 || coPos < 0 || ch4Pos < 0) return p;

  String aPart = msg.substring(aPos + 3, gPos);
  String gPart = msg.substring(gPos + 3, coPos);
  String coPart = msg.substring(coPos + 4, ch4Pos);
  String ch4Part = (fPos > ch4Pos) ? msg.substring(ch4Pos + 5, fPos)
                                   : msg.substring(ch4Pos + 5);

  int c1 = aPart.indexOf(',');
  int c2 = aPart.indexOf(',', c1 + 1);
  if (c1 < 0 || c2 < 0) return p;
  p.ax = aPart.substring(0, c1).toFloat();
  p.ay = aPart.substring(c1 + 1, c2).toFloat();
  p.az = aPart.substring(c2 + 1).toFloat();

  c1 = gPart.indexOf(',');
  c2 = gPart.indexOf(',', c1 + 1);
  if (c1 < 0 || c2 < 0) return p;
  p.gx = gPart.substring(0, c1).toFloat();
  p.gy = gPart.substring(c1 + 1, c2).toFloat();
  p.gz = gPart.substring(c2 + 1).toFloat();

  p.coPpm = coPart.toFloat();
  p.ch4Ppm = ch4Part.toFloat();
  if (fPos >= 0) {
    String fPart = (wPos > fPos) ? msg.substring(fPos + 3, wPos) : msg.substring(fPos + 3);
    p.fall = (fPart.toInt() != 0);
  }
  if (wPos >= 0) {
    p.warming = (msg.substring(wPos + 3).toInt() != 0);
  }
  p.valid = true;
  return p;
}

uint16_t gasColor(float ppm, float warn, float danger) {
  if (ppm >= danger) return ILI9341_RED;
  if (ppm >= warn) return ILI9341_ORANGE;
  return ILI9341_GREENYELLOW;
}

// Trạng thái người đeo đồng hồ
void wearerStatus(const ParsedSensors &p, String &label, uint16_t &color, uint16_t &bg) {
  if (p.fall) {
    label = "NGA / SOS";
    color = ILI9341_WHITE;
    bg = ILI9341_RED;
    return;
  }
  if (p.warming) {
    label = "NONG MAY";
    color = ILI9341_WHITE;
    bg = ILI9341_DARKCYAN;
    return;
  }
  if (p.coPpm >= CO_DANGER_PPM || p.ch4Ppm >= CH4_DANGER_PPM) {
    label = "NGUY HIEM KHI";
    color = ILI9341_WHITE;
    bg = 0xC000;
    return;
  }
  if (p.coPpm >= CO_WARN_PPM || p.ch4Ppm >= CH4_WARN_PPM) {
    label = "CANH BAO KHI";
    color = ILI9341_BLACK;
    bg = ILI9341_ORANGE;
    return;
  }
  label = "AN TOAN";
  color = ILI9341_BLACK;
  bg = ILI9341_GREENYELLOW;
}

// Quả cầu mạng: xanh dương = WiFi OK | đỏ + gạch chéo = mất mạng
void drawNetworkGlobe(bool connected) {
  const int cx = GLOBE_CX;
  const int cy = GLOBE_CY;
  const int r = GLOBE_R;
  // Xanh dương sáng (OK) / đỏ (mất mạng)
  const uint16_t COLOR_OK = 0x3DFF;      // bright blue
  const uint16_t COLOR_OK_FILL = 0x14B7; // blue fill
  const uint16_t COLOR_BAD = ILI9341_RED;
  const uint16_t COLOR_BAD_FILL = 0x8800;

  uint16_t outline = connected ? COLOR_OK : COLOR_BAD;
  uint16_t fill = connected ? COLOR_OK_FILL : COLOR_BAD_FILL;

  // Xóa nền vùng icon (thanh tiêu đề navy)
  tft.fillRect(cx - r - 3, cy - r - 3, (r + 3) * 2 + 1, (r + 3) * 2 + 1, ILI9341_NAVY);

  // Thân quả cầu
  tft.fillCircle(cx, cy, r, fill);
  tft.drawCircle(cx, cy, r, outline);
  tft.drawCircle(cx, cy, r - 1, outline);

  // Kinh tuyến giữa
  tft.drawCircle(cx, cy, r / 2, outline);
  // Vĩ tuyến
  tft.drawFastHLine(cx - r + 1, cy, (r - 1) * 2, outline);
  tft.drawFastHLine(cx - r + 3, cy - r / 2, (r - 3) * 2, outline);
  tft.drawFastHLine(cx - r + 3, cy + r / 2, (r - 3) * 2, outline);

  // Mất kết nối: 2 gạch chéo đỏ đậm (X)
  if (!connected) {
    for (int t = -1; t <= 1; t++) {
      tft.drawLine(cx - r + 1, cy - r + 1 + t, cx + r - 1, cy + r - 1 + t, COLOR_BAD);
      tft.drawLine(cx - r + 1, cy + r - 1 + t, cx + r - 1, cy - r + 1 + t, COLOR_BAD);
    }
  }

  lastGlobeConnected = connected;
}

// Xóa 1 vùng rồi in text size1 (tránh chồng chữ / rác đáy màn)
void uiClearPrint(int x, int y, int w, int h, uint16_t bg, uint16_t fg, const char *text) {
  tft.fillRect(x, y, w, h, bg);
  tft.setTextSize(1);
  tft.setTextColor(fg);
  tft.setCursor(x, y + 1);
  tft.print(text);
}

void uiClearPrintf(int x, int y, int w, int h, uint16_t bg, uint16_t fg, const char *fmt, ...) {
  char buf[48];
  va_list ap;
  va_start(ap, fmt);
  vsnprintf(buf, sizeof(buf), fmt, ap);
  va_end(ap);
  uiClearPrint(x, y, w, h, bg, fg, buf);
}

void drawFooterLine(const String &text, uint16_t color) {
  tft.fillRect(0, UI_FOOT_Y, 320, UI_FOOT_H, ILI9341_BLACK);
  tft.setTextSize(1);
  tft.setTextColor(color);
  tft.setCursor(6, UI_FOOT_Y + 6);
  String t = text;
  if (t.length() > 50) t = t.substring(0, 50) + "..";
  tft.print(t);
}

void drawBaseUI() {
  tft.fillScreen(ILI9341_BLACK);

  // --- Header ---
  tft.fillRect(0, UI_HDR_Y, 320, UI_HDR_H, ILI9341_NAVY);
  tft.drawRect(0, UI_HDR_Y, 320, UI_HDR_H, ILI9341_WHITE);
  tft.setTextColor(ILI9341_YELLOW);
  tft.setTextSize(2);
  tft.setCursor(8, 4);
  tft.print("MONITOR");
  drawNetworkGlobe(wifiConnected);

  // --- Thanh GOI/ID ---
  tft.fillRect(0, UI_BAR_Y, 320, UI_BAR_H, ILI9341_DARKCYAN);
  tft.setTextSize(1);
  tft.setTextColor(ILI9341_WHITE);
  tft.setCursor(6, UI_BAR_Y + 4);
  tft.print("GOI:");
  tft.setTextColor(ILI9341_GREENYELLOW);
  tft.setCursor(34, UI_BAR_Y + 4);
  tft.print("0");
  tft.setTextColor(ILI9341_WHITE);
  tft.setCursor(90, UI_BAR_Y + 4);
  tft.print("ID:");
  tft.setTextColor(ILI9341_GREENYELLOW);
  tft.setCursor(110, UI_BAR_Y + 4);
  tft.print("---");
  tft.setTextColor(ILI9341_WHITE);
  tft.setCursor(200, UI_BAR_Y + 4);
  tft.print("TFT 2.4\"");

  // --- Banner trang thai nguoi deo ---
  tft.drawRect(4, UI_STATUS_Y, 312, UI_STATUS_H, ILI9341_DARKGREY);
  tft.fillRect(5, UI_STATUS_Y + 1, 310, UI_STATUS_H - 2, ILI9341_GREENYELLOW);
  tft.setTextSize(1);
  tft.setTextColor(ILI9341_NAVY);
  tft.setCursor(8, UI_STATUS_Y + 3);
  tft.print("TRANG THAI NGUOI DEO");
  tft.setTextColor(ILI9341_BLACK);
  tft.setTextSize(2);
  tft.setCursor(100, UI_STATUS_Y + 15);
  tft.print("AN TOAN");

  // --- Panel khi (trai) ---
  tft.drawRoundRect(UI_GAS_X, UI_GAS_Y, UI_GAS_W, UI_GAS_H, 3, ILI9341_DARKGREY);
  tft.fillRect(UI_GAS_X + 2, UI_GAS_Y + 2, UI_GAS_W - 4, 12, 0x18E3);
  tft.setTextSize(1);
  tft.setTextColor(ILI9341_ORANGE);
  tft.setCursor(UI_GAS_X + 6, UI_GAS_Y + 4);
  tft.print("KHI DO DUOC");

  tft.setTextColor(ILI9341_LIGHTGREY);
  tft.setCursor(10, UI_CO_VAL_Y + 4);
  tft.print("CO");
  tft.setCursor(10, UI_CH4_VAL_Y + 4);
  tft.print("CH4");
  tft.setTextColor(ILI9341_DARKGREY);
  tft.setCursor(170, UI_CO_VAL_Y + 4);
  tft.print("ppm");
  tft.setCursor(170, UI_CH4_VAL_Y + 4);
  tft.print("ppm");
  // o gia tri trong
  tft.fillRect(UI_CO_VAL_X, UI_CO_VAL_Y, UI_GAS_VAL_W, UI_GAS_VAL_H, ILI9341_BLACK);
  tft.fillRect(UI_CH4_VAL_X, UI_CH4_VAL_Y, UI_GAS_VAL_W, UI_GAS_VAL_H, ILI9341_BLACK);
  tft.setTextSize(2);
  tft.setTextColor(ILI9341_DARKGREY);
  tft.setCursor(UI_CO_VAL_X + 4, UI_CO_VAL_Y + 2);
  tft.print("--.-");
  tft.setCursor(UI_CH4_VAL_X + 4, UI_CH4_VAL_Y + 2);
  tft.print("---");

  // --- Panel nguong ---
  tft.drawRoundRect(UI_THR_X, UI_THR_Y, UI_THR_W, UI_THR_H, 3, ILI9341_DARKGREY);
  tft.fillRect(UI_THR_X + 2, UI_THR_Y + 2, UI_THR_W - 4, 12, 0x18E3);
  tft.setTextSize(1);
  tft.setTextColor(ILI9341_CYAN);
  tft.setCursor(UI_THR_X + 6, UI_THR_Y + 4);
  tft.print("NGUONG CANH BAO");
  tft.setTextColor(ILI9341_LIGHTGREY);
  tft.setCursor(UI_THR_X + 6, UI_THR_Y + 20);
  tft.printf("CO   Warn:%d  Danger:%d", (int)CO_WARN_PPM, (int)CO_DANGER_PPM);
  tft.setCursor(UI_THR_X + 6, UI_THR_Y + 32);
  tft.printf("CH4  Warn:%d Danger:%d", (int)CH4_WARN_PPM, (int)CH4_DANGER_PPM);

  // --- Panel MPU (phai, nho) ---
  tft.drawRoundRect(UI_MPU_X, UI_MPU_Y, UI_MPU_W, UI_MPU_H, 3, ILI9341_DARKGREY);
  tft.fillRect(UI_MPU_X + 2, UI_MPU_Y + 2, UI_MPU_W - 4, 12, 0x18E3);
  tft.setTextColor(ILI9341_CYAN);
  tft.setCursor(UI_MPU_X + 6, UI_MPU_Y + 4);
  tft.print("MPU6050");

  tft.setTextColor(ILI9341_DARKGREY);
  tft.setCursor(UI_MPU_X + 6, UI_MPU_Y + 20);
  tft.print("Ax");
  tft.setCursor(UI_MPU_X + 6, UI_MPU_Y + 32);
  tft.print("Ay");
  tft.setCursor(UI_MPU_X + 6, UI_MPU_Y + 44);
  tft.print("Az");
  tft.setCursor(UI_MPU_X + 6, UI_MPU_Y + 60);
  tft.print("Gx");
  tft.setCursor(UI_MPU_X + 6, UI_MPU_Y + 72);
  tft.print("Gy");
  tft.setCursor(UI_MPU_X + 6, UI_MPU_Y + 84);
  tft.print("Gz");
  tft.setCursor(UI_MPU_X + 6, UI_MPU_Y + 100);
  tft.print("|a|");
  tft.setCursor(UI_MPU_X + 6, UI_MPU_Y + 114);
  tft.print("FALL");

  drawFooterLine("Cho ban tin tu dong ho...", ILI9341_DARKGREY);
}

void updateWifiStatusLine() {
  if (!configPortalActive) {
    drawNetworkGlobe(wifiConnected);
  }
  if (configPortalActive) {
    drawFooterLine("AP: HamMo-Config | 192.168.4.1", ILI9341_MAGENTA);
  } else if (wifiConnected) {
    String line = String("WiFi ") + WiFi.localIP().toString();
    line += mqttClient.isConnected() ? " | MQTT OK" : " | MQTT...";
    drawFooterLine(line, mqttClient.isConnected() ? ILI9341_GREEN : ILI9341_GREENYELLOW);
  } else {
    drawFooterLine("WiFi: chua ket noi | Giu BOOT 5s", ILI9341_DARKGREY);
  }
}

void pollWifiStatusIcon() {
  if (configPortalActive) return;
  if (millis() - lastWifiCheckMs < 2000) return;
  lastWifiCheckMs = millis();

  bool nowConnected = (WiFi.status() == WL_CONNECTED);
  if (nowConnected != wifiConnected) {
    wifiConnected = nowConnected;
    updateWifiStatusLine();
    Serial.printf(">> WiFi status: %s\n", wifiConnected ? "CONNECTED" : "DISCONNECTED");
  } else if (nowConnected != lastGlobeConnected) {
    drawNetworkGlobe(nowConnected);
  }
}

void updateSensorUI(const ParsedSensors &p, const String &rawMsg) {
  // GOI / ID — xoa dung o chu so
  uiClearPrintf(34, UI_BAR_Y + 3, 48, 10, ILI9341_DARKCYAN, ILI9341_GREENYELLOW, "%lu", packetCount);
  uiClearPrintf(110, UI_BAR_Y + 3, 70, 10, ILI9341_DARKCYAN, ILI9341_GREENYELLOW, "%lu", p.id);

  // Banner trang thai — xoa toan bo roi ve lai
  String wLabel;
  uint16_t wColor, wBg;
  wearerStatus(p, wLabel, wColor, wBg);
  tft.fillRect(5, UI_STATUS_Y + 1, 310, UI_STATUS_H - 2, wBg);
  tft.setTextSize(1);
  tft.setTextColor(ILI9341_NAVY);
  tft.setCursor(8, UI_STATUS_Y + 3);
  tft.print("TRANG THAI NGUOI DEO");
  tft.setTextColor(wColor);
  tft.setTextSize(2);
  int labelX = 16 + (280 - (int)wLabel.length() * 12) / 2;
  if (labelX < 16) labelX = 16;
  tft.setCursor(labelX, UI_STATUS_Y + 15);
  tft.print(wLabel);

  // Gia tri khi — size2, xoa khung co dinh truoc khi in
  tft.fillRect(UI_CO_VAL_X, UI_CO_VAL_Y, UI_GAS_VAL_W, UI_GAS_VAL_H, ILI9341_BLACK);
  tft.fillRect(UI_CH4_VAL_X, UI_CH4_VAL_Y, UI_GAS_VAL_W, UI_GAS_VAL_H, ILI9341_BLACK);
  tft.setTextSize(2);
  tft.setTextColor(gasColor(p.coPpm, CO_WARN_PPM, CO_DANGER_PPM));
  tft.setCursor(UI_CO_VAL_X + 2, UI_CO_VAL_Y + 2);
  tft.printf("%.1f", p.coPpm);
  tft.setTextColor(gasColor(p.ch4Ppm, CH4_WARN_PPM, CH4_DANGER_PPM));
  tft.setCursor(UI_CH4_VAL_X + 2, UI_CH4_VAL_Y + 2);
  tft.printf("%.0f", p.ch4Ppm);

  // Nguong — ve lai trong khung (khong de tran)
  tft.fillRect(UI_THR_X + 4, UI_THR_Y + 16, UI_THR_W - 8, 28, ILI9341_BLACK);
  tft.setTextSize(1);
  tft.setTextColor(ILI9341_LIGHTGREY);
  tft.setCursor(UI_THR_X + 6, UI_THR_Y + 20);
  tft.printf("CO   Warn:%d  Danger:%d", (int)CO_WARN_PPM, (int)CO_DANGER_PPM);
  tft.setCursor(UI_THR_X + 6, UI_THR_Y + 32);
  tft.printf("CH4  Warn:%d Danger:%d", (int)CH4_WARN_PPM, (int)CH4_DANGER_PPM);

  // MPU — moi dong 1 o gia tri ben phai nhan
  float amag = sqrtf(p.ax * p.ax + p.ay * p.ay + p.az * p.az);
  const int vx = UI_MPU_X + 30;
  const int vw = UI_MPU_W - 36;
  uiClearPrintf(vx, UI_MPU_Y + 20, vw, 10, ILI9341_BLACK, ILI9341_YELLOW, "%.2f", p.ax);
  uiClearPrintf(vx, UI_MPU_Y + 32, vw, 10, ILI9341_BLACK, ILI9341_YELLOW, "%.2f", p.ay);
  uiClearPrintf(vx, UI_MPU_Y + 44, vw, 10, ILI9341_BLACK, ILI9341_YELLOW, "%.2f", p.az);
  uiClearPrintf(vx, UI_MPU_Y + 60, vw, 10, ILI9341_BLACK, ILI9341_GREENYELLOW, "%.1f", p.gx);
  uiClearPrintf(vx, UI_MPU_Y + 72, vw, 10, ILI9341_BLACK, ILI9341_GREENYELLOW, "%.1f", p.gy);
  uiClearPrintf(vx, UI_MPU_Y + 84, vw, 10, ILI9341_BLACK, ILI9341_GREENYELLOW, "%.1f", p.gz);
  uiClearPrintf(vx, UI_MPU_Y + 100, vw, 10, ILI9341_BLACK, ILI9341_CYAN, "%.2f", amag);
  if (p.fall) {
    uiClearPrint(vx, UI_MPU_Y + 114, vw, 10, ILI9341_BLACK, ILI9341_RED, "YES");
  } else {
    uiClearPrint(vx, UI_MPU_Y + 114, vw, 10, ILI9341_BLACK, ILI9341_GREEN, "OK");
  }

  // Footer — luon xoa ca dai 20px
  if (!configPortalActive) {
    if (currentAlert != ALERT_OK) {
      uint16_t c = (currentAlert == ALERT_DANGER) ? ILI9341_RED : ILI9341_ORANGE;
      drawFooterLine(alertReason, c);
    } else if (p.warming) {
      drawFooterLine("Dong ho dang nong may cam bien khi", ILI9341_CYAN);
    } else {
      drawFooterLine(String("Nguoi deo: ") + wLabel, ILI9341_GREENYELLOW);
    }
  }

  (void)rawMsg;
}

void showRawFallback(const String &msg) {
  uiClearPrintf(34, UI_BAR_Y + 3, 48, 10, ILI9341_DARKCYAN, ILI9341_GREENYELLOW, "%lu", packetCount);
  if (!configPortalActive) {
    drawFooterLine(msg, ILI9341_YELLOW);
  }
}

void showConfigPortalUI() {
  tft.fillScreen(ILI9341_BLACK);
  tft.fillRect(0, 0, 320, 36, ILI9341_PURPLE);
  tft.setTextColor(ILI9341_WHITE);
  tft.setTextSize(2);
  tft.setCursor(10, 10);
  tft.print("WIFI CONFIG MODE");

  tft.setTextSize(1);
  tft.setTextColor(ILI9341_YELLOW);
  tft.setCursor(10, 55);
  tft.print("1) Ket noi WiFi:");
  tft.setTextColor(ILI9341_CYAN);
  tft.setCursor(10, 75);
  tft.printf("   SSID: %s", AP_SSID);
  tft.setCursor(10, 95);
  tft.printf("   PASS: %s", AP_PASS);

  tft.setTextColor(ILI9341_YELLOW);
  tft.setCursor(10, 125);
  tft.print("2) Mo trinh duyet:");
  tft.setTextColor(ILI9341_GREENYELLOW);
  tft.setCursor(10, 145);
  tft.print("   http://192.168.4.1");

  tft.setTextColor(ILI9341_LIGHTGREY);
  tft.setCursor(10, 180);
  tft.print("Nhap SSID + mat khau WiFi nha/cong ty");
  tft.setCursor(10, 200);
  tft.print("roi bam Luu. Board se tu khoi dong lai.");
  tft.setCursor(10, 225);
  tft.setTextColor(ILI9341_ORANGE);
  tft.print("Nhan Reset de thoat (neu can).");
}

// -------------------- WiFi Preferences --------------------
void loadWifiCredentials() {
  wifiPrefs.begin("wifi", true);
  wifiSsid = wifiPrefs.getString("ssid", "");
  wifiPass = wifiPrefs.getString("pass", "");
  wifiPrefs.end();
}

void saveWifiCredentials(const String &ssid, const String &pass) {
  wifiPrefs.begin("wifi", false);
  wifiPrefs.putString("ssid", ssid);
  wifiPrefs.putString("pass", pass);
  wifiPrefs.end();
  wifiSsid = ssid;
  wifiPass = pass;
}

bool connectSavedWifi() {
  if (wifiSsid.length() == 0) {
    Serial.println(">> Chua co WiFi da luu.");
    return false;
  }

  Serial.printf(">> Dang ket noi WiFi: %s ...\n", wifiSsid.c_str());
  WiFi.mode(WIFI_STA);
  WiFi.begin(wifiSsid.c_str(), wifiPass.c_str());

  unsigned long start = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - start < WIFI_CONNECT_TIMEOUT_MS) {
    delay(250);
    Serial.print(".");
  }
  Serial.println();

  if (WiFi.status() == WL_CONNECTED) {
    wifiConnected = true;
    Serial.printf(">> WiFi OK | IP: %s\n", WiFi.localIP().toString().c_str());
    return true;
  }

  wifiConnected = false;
  Serial.println(">> Ket noi WiFi that bai.");
  WiFi.disconnect(true);
  return false;
}

// -------------------- MQTT WSS (giong SmartHome) --------------------
void mqttPub(const char *device, const String &payload) {
  if (!mqttClient.isConnected()) return;
  mqttClient.publish(String("tele/") + device + "/status", payload, false, 0);
}

void pubOnline() {
  mqttPub(CHIP_ID, "online");
}

void reconnectMQTT() {
  if (mqttClient.isConnected()) return;
  if (WiFi.status() != WL_CONNECTED) return;

  Serial.print(">> MQTT WSS ... ");
  String clientId = "HamMoRX-" + String((uint32_t)ESP.getEfuseMac(), HEX);
  mqttClient.setWill(String("tele/") + CHIP_ID + "/status", "offline", true, 1);
  if (!mqttClient.connect(clientId, "", "")) {
    Serial.println("fail");
    return;
  }
  Serial.println("OK");
  pubOnline();
  wsClient.loop();
  delay(20);
}

void beginMqttWss() {
  wsClient.beginSSL(MQTT_HOST, MQTT_PORT, MQTT_PATH);
  wsClient.setExtraHeaders("Sec-WebSocket-Protocol: mqtt");
  mqttClient.begin(wsClient);
  Serial.printf(">> MQTT WSS target %s:%d%s\n", MQTT_HOST, MQTT_PORT, MQTT_PATH);
}

void handleMqttLoop() {
  if (configPortalActive) return;
  if (WiFi.status() != WL_CONNECTED) {
    wifiConnected = false;
    return;
  }
  wifiConnected = true;

  wsClient.loop();
  mqttClient.update();
  if (!mqttClient.isConnected() && millis() - lastMqttReconnectMs >= MQTT_RECONNECT_MS) {
    lastMqttReconnectMs = millis();
    reconnectMQTT();
  }
}

void publishMqttSensors(const ParsedSensors &p) {
  if (!mqttClient.isConnected()) return;

  String wLabel;
  uint16_t wColor, wBg;
  wearerStatus(p, wLabel, wColor, wBg);
  (void)wColor;
  (void)wBg;

  mqttPub(DEV_CO, "{\"value\":" + String(p.coPpm, 1) + "}");
  mqttPub(DEV_CH4, "{\"value\":" + String(p.ch4Ppm, 0) + "}");
  mqttPub(DEV_FALL, String("{\"value\":") + (p.fall ? "1" : "0") + "}");
  mqttPub(DEV_WARMING, String("{\"value\":") + (p.warming ? "1" : "0") + "}");
  mqttPub(DEV_STATUS, String("{\"value\":\"") + wLabel + "\"}");
  mqttPub(DEV_ACCEL, "{\"value\":\"" + String(p.ax, 2) + "," + String(p.ay, 2) + "," + String(p.az, 2) + "\"}");
  mqttPub(DEV_GYRO, "{\"value\":\"" + String(p.gx, 1) + "," + String(p.gy, 1) + "," + String(p.gz, 1) + "\"}");

  String vitals = "{";
  vitals += "\"id\":" + String(p.id) + ",";
  vitals += "\"co\":" + String(p.coPpm, 1) + ",";
  vitals += "\"ch4\":" + String(p.ch4Ppm, 0) + ",";
  vitals += "\"fall\":" + String(p.fall ? 1 : 0) + ",";
  vitals += "\"warming\":" + String(p.warming ? 1 : 0) + ",";
  vitals += "\"ax\":" + String(p.ax, 2) + ",";
  vitals += "\"ay\":" + String(p.ay, 2) + ",";
  vitals += "\"az\":" + String(p.az, 2) + ",";
  vitals += "\"status\":\"" + wLabel + "\",";
  vitals += "\"packets\":" + String(packetCount);
  vitals += "}";
  mqttPub(DEV_VITALS, vitals);

  Serial.println(">> MQTT tele/hammo_*/status da gui");
}

// -------------------- Web Config Portal --------------------
String htmlEscape(const String &s) {
  String out;
  out.reserve(s.length());
  for (size_t i = 0; i < s.length(); i++) {
    char c = s[i];
    if (c == '&') out += "&amp;";
    else if (c == '<') out += "&lt;";
    else if (c == '>') out += "&gt;";
    else if (c == '"') out += "&quot;";
    else out += c;
  }
  return out;
}

String buildWifiScanOptions() {
  String html;
  int n = WiFi.scanNetworks(false, true);
  if (n <= 0) {
    html += "<option value=\"\">(Khong tim thay mang)</option>";
    return html;
  }
  for (int i = 0; i < n; i++) {
    String ssid = WiFi.SSID(i);
    if (ssid.length() == 0) continue;
    html += "<option value=\"" + htmlEscape(ssid) + "\">";
    html += htmlEscape(ssid) + " (" + String(WiFi.RSSI(i)) + " dBm)";
    html += WiFi.encryptionType(i) == WIFI_AUTH_OPEN ? " [OPEN]" : "";
    html += "</option>";
  }
  WiFi.scanDelete();
  return html;
}

String buildConfigPage() {
  String page;
  page.reserve(3500);
  page += F("<!DOCTYPE html><html><head><meta charset='utf-8'>"
            "<meta name='viewport' content='width=device-width,initial-scale=1'>"
            "<title>HamMo WiFi Config</title><style>"
            "body{font-family:Segoe UI,Arial,sans-serif;background:#0f172a;color:#e2e8f0;"
            "margin:0;padding:24px}"
            ".card{max-width:420px;margin:0 auto;background:#1e293b;border-radius:14px;padding:22px}"
            "h1{font-size:1.35rem;margin:0 0 6px;color:#38bdf8}"
            "p{margin:0 0 18px;color:#94a3b8;font-size:.95rem}"
            "label{display:block;margin:12px 0 6px;font-size:.9rem;color:#cbd5e1}"
            "input,select{width:100%;box-sizing:border-box;padding:12px;border-radius:10px;"
            "border:1px solid #334155;background:#0f172a;color:#f8fafc;font-size:1rem}"
            "button{width:100%;margin-top:18px;padding:13px;border:0;border-radius:10px;"
            "background:#0284c7;color:white;font-weight:700;font-size:1rem}"
            ".hint{font-size:.8rem;color:#64748b;margin-top:14px;line-height:1.4}"
            "</style></head><body><div class='card'>"
            "<h1>Cau hinh WiFi</h1>"
            "<p>Bo thu HamMo — nhap mang WiFi. MQTT WSS da co san trong firmware.</p>"
            "<form method='POST' action='/save'>"
            "<label>Chon mang quet duoc</label>"
            "<select name='ssid_select' onchange=\"document.getElementById('ssid').value=this.value\">"
            "<option value=''>-- Chon SSID --</option>");
  page += buildWifiScanOptions();
  page += F("</select>"
            "<label>Hoac nhap SSID</label>"
            "<input id='ssid' name='ssid' placeholder='Ten WiFi' required value='");
  page += htmlEscape(wifiSsid);
  page += F("'>"
            "<label>Mat khau WiFi</label>"
            "<input name='pass' type='password' placeholder='Mat khau' value='");
  page += htmlEscape(wifiPass);
  page += F("'>"
            "<button type='submit'>Luu & Ket noi</button>"
            "</form>"
            "<p class='hint'>Giu BOOT 5 giay de mo lai trang nay.</p>"
            "</div></body></html>");
  return page;
}

void handleRoot() {
  // Quét mạng ở chế độ AP+STA
  WiFi.mode(WIFI_AP_STA);
  server.send(200, "text/html", buildConfigPage());
}

void handleSave() {
  String ssid = server.arg("ssid");
  String pass = server.arg("pass");
  ssid.trim();
  pass.trim();

  if (ssid.length() == 0) {
    server.send(400, "text/html",
                F("<html><body style='font-family:sans-serif;background:#0f172a;color:#fff;padding:24px'>"
                  "<h2>SSID trong!</h2><a href='/' style='color:#38bdf8'>Quay lai</a></body></html>"));
    return;
  }

  saveWifiCredentials(ssid, pass);
  Serial.printf(">> Da luu WiFi: SSID=%s\n", ssid.c_str());

  server.send(200, "text/html",
              F("<!DOCTYPE html><html><head><meta charset='utf-8'>"
                "<meta name='viewport' content='width=device-width,initial-scale=1'>"
                "<title>Da luu</title></head>"
                "<body style='font-family:Segoe UI,Arial,sans-serif;background:#0f172a;color:#e2e8f0;"
                "display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0'>"
                "<div style='background:#1e293b;padding:28px;border-radius:14px;max-width:380px;text-align:center'>"
                "<h1 style='color:#4ade80;margin-top:0'>Da luu!</h1>"
                "<p>Board se khoi dong lai va thu ket noi WiFi.</p>"
                "</div></body></html>"));

  delay(1500);
  ESP.restart();
}

void handleNotFound() {
  // Captive portal: mọi request đều về trang cấu hình
  server.sendHeader("Location", String("http://192.168.4.1/"), true);
  server.send(302, "text/plain", "");
}

void startConfigPortal() {
  if (configPortalActive) return;

  Serial.println("\n========== MO WIFI CONFIG PORTAL ==========");
  Serial.printf("SSID AP: %s | PASS: %s\n", AP_SSID, AP_PASS);
  Serial.println("Mo trinh duyet: http://192.168.4.1");

  silenceAlerts();
  showConfigPortalUI();

  WiFi.disconnect(true);
  delay(100);
  WiFi.mode(WIFI_AP_STA);
  bool ok = WiFi.softAP(AP_SSID, AP_PASS);
  delay(200);

  IPAddress apIP = WiFi.softAPIP();
  Serial.printf(">> SoftAP %s | IP: %s\n", ok ? "OK" : "FAIL", apIP.toString().c_str());

  dnsServer.start(53, "*", apIP);

  server.on("/", HTTP_GET, handleRoot);
  server.on("/save", HTTP_POST, handleSave);
  server.on("/generate_204", HTTP_GET, handleRoot);      // Android captive
  server.on("/hotspot-detect.html", HTTP_GET, handleRoot); // iOS captive
  server.onNotFound(handleNotFound);
  server.begin();

  configPortalActive = true;
  wifiConnected = false;
  updateWifiStatusLine();
}

void handleConfigPortal() {
  if (!configPortalActive) return;
  dnsServer.processNextRequest();
  server.handleClient();
}

void checkBootButton() {
  bool pressed = (digitalRead(PIN_BOOT) == LOW);

  if (pressed) {
    if (!bootWasPressed) {
      bootWasPressed = true;
      bootPressStart = millis();
      bootTriggered = false;
    } else if (!bootTriggered && (millis() - bootPressStart >= BOOT_HOLD_MS)) {
      bootTriggered = true;
      Serial.println(">> BOOT giu 5s -> mo Config Portal");
      startConfigPortal();
    }
  } else {
    bootWasPressed = false;
    bootTriggered = false;
  }
}

void setup() {
  Serial.begin(115200);
  delay(500);
  Serial.println("\n================================================");
  Serial.println("  ESP32 LORA RECEIVER - CAM BIEN HAM MO");
  Serial.println("  Giu BOOT 5s -> WiFi Config (192.168.4.1)");
  Serial.println("================================================");

  pinMode(PIN_BOOT, INPUT_PULLUP);
  pinMode(PIN_ALERT_LED, OUTPUT);
  pinMode(PIN_BUZZER, OUTPUT);
  silenceAlerts();  // Bat buoc HIGH tren coi active-low luc idle

  // Beep ngắn báo khởi động OK
  setAlertOutputs(true);
  delay(120);
  setAlertOutputs(false);
  hasValidSensorLink = false;
  currentAlert = ALERT_OK;

  // SCLK=18, MISO=-1 (khong dung, giai phong GPIO19 cho coi), MOSI=23
  SPI.begin(18, -1, 23, TFT_CS);
  if (TFT_RST > 0) {
    pinMode(TFT_RST, OUTPUT);
    digitalWrite(TFT_RST, HIGH);
    delay(20);
    digitalWrite(TFT_RST, LOW);
    delay(50);
    digitalWrite(TFT_RST, HIGH);
    delay(50);
  }

  tft.begin(20000000);
  tft.setRotation(3);
  drawBaseUI();

  pinMode(PIN_M0, OUTPUT);
  pinMode(PIN_M1, OUTPUT);
  pinMode(PIN_AUX, INPUT);

  LoRaSerial.begin(9600, SERIAL_8N1, LORA_RX_PIN, LORA_TX_PIN);
  setupLoRaMaxDistance();

  loadWifiCredentials();
  beginMqttWss();
  if (connectSavedWifi()) {
    reconnectMQTT();
  }
  updateWifiStatusLine();

  Serial.println("San sang. Giu BOOT 5 giay de cau hinh WiFi.");
  Serial.printf("MQTT WSS %s:%d%s | tele/hammo_*/status\n", MQTT_HOST, MQTT_PORT, MQTT_PATH);
  Serial.println("LED=GPIO25 | Coi=GPIO19 | Canh bao theo nguong CO/CH4.");
  Serial.println("Thu vien: WebSockets + MQTTPubSubClient (giong SmartHome).");
}

void loop() {
  checkBootButton();
  handleConfigPortal();
  pollWifiStatusIcon();
  handleAlertOutputs();
  handleMqttLoop();

  if (LoRaSerial.available()) {
    String receivedData = LoRaSerial.readStringUntil('\n');
    receivedData.trim();

    if (receivedData.length() > 0) {
      packetCount++;
      lastPacketTime = millis();

      Serial.println("------------------------------------------");
      Serial.printf("[Ban tin #%lu] %lu ms (%d bytes)\n", packetCount, lastPacketTime, receivedData.length());
      Serial.println(receivedData);

      ParsedSensors sensors = parseSensorPacket(receivedData);
      if (sensors.valid) {
        Serial.printf("  ID=%lu | Accel=%.2f,%.2f,%.2f | CO=%.1f | CH4=%.0f | FALL=%d\n",
                      sensors.id, sensors.ax, sensors.ay, sensors.az,
                      sensors.coPpm, sensors.ch4Ppm, sensors.fall ? 1 : 0);
        if (!configPortalActive) {
          updateSensorUI(sensors, receivedData);
          updateAlertFromSensors(sensors.coPpm, sensors.ch4Ppm, sensors.fall, sensors.warming);
          publishMqttSensors(sensors);
        } else {
          silenceAlerts();
        }
      } else if (!configPortalActive) {
        showRawFallback(receivedData);
      }
    }
  }
}
