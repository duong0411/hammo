# HamMo Safety — Hệ thống giám sát khí độc & an toàn hầm mỏ (ESP32 LoRa + Flutter + Docker Auth)

Dự án gồm 3 phần:
1. **`Receiver.ino`**: Firmware ESP32 thu gói tin LoRa AS32-TTL-100 (`HM#<id>|A:...|G:...|CO:...|CH4:...|F:...|W:...`), hiển thị màn hình TFT ILI9341, kích hoạt LED/còi cảnh báo và đẩy dữ liệu lên MQTT WSS.
2. **`backend/`**: Auth API bằng Node.js/Express + PostgreSQL chạy Docker Compose (đăng ký, đăng nhập, quên/đặt lại mật khẩu, lưu Chip ID).
3. **`mobile/`**: Ứng dụng Flutter (Android & iOS) kết nối MQTT WSS, hiển thị đầy đủ thông số cảm biến, phát hiện cảnh báo ngưỡng / ngã / mất dữ liệu và gửi thông báo cục bộ.

---

## 1. Thông số MQTT & Chip ID (khớp `Receiver.ino`)

- **Broker WSS**: `wss://mqtt.duynguyen.io.vn/mqtt` (`host: mqtt.duynguyen.io.vn`, `port: 443`, `path: /mqtt`)
- **Xác thực MQTT**: Mặc định kết nối mở (`""`, `""` như `Receiver.ino`); hỗ trợ cấu hình username/password trong màn hình Cài đặt nếu broker yêu cầu.
- **Chip ID mặc định**: `hammo` (`#define CHIP_ID "hammo"`)

| Topic MQTT | Nội dung payload |
|---|---|
| `tele/hammo/status` | `"online"` / `"offline"` (LWT) |
| `tele/hammo_vitals/status` | `{"id":1,"co":12.3,"ch4":500,"fall":0,"warming":0,"ax":0.01,"ay":-0.02,"az":0.99,"status":"AN TOAN","packets":42}` |
| `tele/hammo_co/status` | `{"value": 12.3}` (ppm) |
| `tele/hammo_ch4/status` | `{"value": 500}` (ppm) |
| `tele/hammo_fall/status` | `{"value": 0}` hoặc `1` |
| `tele/hammo_warming/status` | `{"value": 0}` hoặc `1` |
| `tele/hammo_status/status` | `{"value": "AN TOAN"}` |
| `tele/hammo_accel/status` | `{"value": "ax,ay,az"}` |
| `tele/hammo_gyro/status` | `{"value": "gx,gy,gz"}` |

### Ngưỡng cảnh báo (khớp `Receiver.ino`)
- **CO**: Cảnh báo `>= 25 ppm` • Nguy hiểm `>= 50 ppm`
- **CH4**: Cảnh báo `>= 5000 ppm` • Nguy hiểm `>= 10000 ppm`
- **Ngã / SOS**: `fall == 1` → Cảnh báo nguy hiểm ngay lập tức
- **Nóng máy (`warming == 1`)**: Tạm ẩn cảnh báo nồng độ khí ảo trong lúc làm nóng cảm biến
- **Mất tín hiệu / Stale data**: Cảnh báo khi không có gói tin mới quá `15s` (`ALERT_LINK_TIMEOUT_MS`)

---

## 2. Chạy Auth Backend bằng Docker

```bash
cd backend
cp .env.example .env   # Chỉnh JWT_SECRET, POSTGRES_PASSWORD, SMTP_* nếu cần
docker compose up -d --build
```

Mặc định API lắng nghe tại cổng **`8095`** (`http://localhost:8095`).

### Biến môi trường (`backend/.env.example`)
| Biến | Mặc định | Mô tả |
|---|---|---|
| `PORT` | `8095` | Cổng HTTP API |
| `POSTGRES_USER` | `hammo` | User PostgreSQL |
| `POSTGRES_PASSWORD` | `change_me_pg_password` | Mật khẩu PostgreSQL |
| `POSTGRES_DB` | `hammo` | Tên database |
| `DATABASE_URL` | `postgresql://hammo:...@db:5432/hammo` | Chuỗi kết nối PostgreSQL |
| `JWT_SECRET` | `...` | Khóa ký JWT (bắt buộc đổi khi deploy production) |
| `JWT_EXPIRES_IN` | `30d` | Thời hạn phiên đăng nhập |
| `RESET_TOKEN_TTL_MIN` | `15` | Thời hạn mã OTP quên mật khẩu (phút) |
| `DEV_RESET_PREVIEW` | `true` | Khi chưa cấu hình SMTP, log mã OTP ra stdout và trả `devResetCode` để test |
| `SMTP_HOST`, `SMTP_PORT`, `SMTP_SECURE`, `SMTP_USER`, `SMTP_PASS`, `SMTP_FROM` | rỗng | Cấu hình gửi email OTP thật (tùy chọn) |

### Endpoints chính
- `GET /health`
- `POST /api/auth/register` `{ name, email, phone?, password, chipId? }`
- `POST /api/auth/login` `{ email, password }`
- `GET /api/auth/me` (Bearer token)
- `PUT /api/auth/chip-id` (Bearer token) `{ chipId }`
- `POST /api/auth/forgot-password` `{ email }`
- `POST /api/auth/reset-password` `{ email, code, newPassword }`

---

## 3. Chạy & Cấu hình Flutter App (`mobile/`)

Mặc định app kết nối sẵn tới **MongoDB Docker + Cloudflare Tunnel** tại:
- **API Base URL mặc định**: `https://duynguyen.io.vn` (`/api/auth/register`, `/api/auth/login`, `/api/auth/reset-password`, `/api/auth/profile`, `/api/auth/chip-id`)
- **MQTT WSS mặc định**: `wss://mqtt.duynguyen.io.vn/mqtt`

```bash
cd mobile
flutter pub get
flutter analyze
flutter test
flutter run
```

Nếu muốn trỏ sang backend Docker tự host trong `backend/`:
- Chạy `flutter run --dart-define=API_BASE=http://10.0.2.2:8095` (Android Emulator) hoặc `http://<IP_LAN>:8095` (điện thoại thật), hoặc đổi trực tiếp trên màn hình **Đăng nhập** (biểu tượng server góc trên phải) / màn hình **Cài đặt**.
- Có thể cấu hình compile-time bằng `--dart-define=API_BASE=...`, `--dart-define=CHIP_ID=hammo`, `--dart-define=MQTT_USER=...`, `--dart-define=MQTT_PASS=...`.

---

## 4. Build Release (GitHub Actions)

Workflow `.github/workflows/release.yml` tự động chạy khi push tag `v*` (hoặc `workflow_dispatch`):
- Build Android APK (`HamMo-universal.apk`, `HamMo-arm64-v8a.apk`, `HamMo-armeabi-v7a.apk`, `HamMo-x86_64.apk`) & `HamMo.aab`
- Build iOS unsigned IPA (`HamMo-unsigned.ipa`) trên `macos-latest`
- Tạo GitHub Release và đính kèm toàn bộ artifact.
