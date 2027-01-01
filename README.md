# han-transfer (Hotspot Share)

แอปสำหรับรับ-ส่งไฟล์ความเร็วสูงระหว่างมือถือผ่านวง **Personal Hotspot / Local Wi-Fi** มีทั้งเวอร์ชัน **Web App (HTML + QR Code)** และ **Flutter App (Android / iOS)**

- 🌐 **ใช้งานเวอร์ชันเว็บทันที (GitHub Pages):** https://hanegg86-svg.github.io/han-transfer/ (ไฟล์ [docs/index.html](docs/index.html) — จับคู่ด้วย **รหัสห้อง 4 หลัก** หรือ **QR จุดใหญ่สแกนง่าย** + พรีวิวรูปปัดขึ้นเพื่อส่ง และรองรับติดตั้งเป็น PWA)

## ฟีเจอร์หลัก
- **โหมดส่งไฟล์ (Host / Local HTTP Server):**
  - ตรวจจับ IP ของวง Hotspot อัตโนมัติ (`192.168.43.x`, `172.20.10.x`, `ap0`, `wlan0`)
  - สร้าง **QR Code** และ **PIN 4 หลัก** ป้องกันคนอื่นในวง Wi-Fi เดียวกันเข้าถึง
  - ส่งไฟล์แบบ **Streaming** ไม่กิน RAM แม้ส่งไฟล์วิดีโอขนาดใหญ่
  - มี **หน้าเว็บในตัว** ให้เครื่องรับที่ไม่ได้ลงแอปสามารถสแกน QR เพื่อดาวน์โหลด/อัปโหลดผ่านเบราว์เซอร์ได้ทันที
  - เปิด **Wakelock** กันหน้าจอดับระหว่างส่งไฟล์
- **โหมดรับไฟล์ (Client):**
  - **ค้นหาเครื่องในวง Hotspot อัตโนมัติ (UDP Discovery)** แสดงชื่อเครื่อง IP และจำนวนไฟล์ที่แชร์ แตะเลือกได้ทันที
  - **สแกน QR Code ด้วยกล้อง** เพื่อกรอก IP, Port, PIN และเชื่อมต่อดึงรายการไฟล์อัตโนมัติ (รองรับไฟฉายและสลับกล้อง)
  - ปุ่มลัด IP Hotspot ของ Android และ iOS
  - ดาวน์โหลดไฟล์แบบ Streaming พร้อมแถบแสดงความคืบหน้า (Progress Bar)

## วิธีรันโปรเจกต์
```bash
flutter pub get
flutter run
```

## รันทดสอบ
```bash
flutter analyze --no-fatal-infos
flutter test
```
