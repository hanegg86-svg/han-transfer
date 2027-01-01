# han-transfer (Hotspot Share)

แอป Flutter สำหรับรับ-ส่งไฟล์ความเร็วสูงระหว่างมือถือผ่านวง **Personal Hotspot / Local Wi-Fi** โดยไม่ต้องใช้อินเทอร์เน็ต รองรับทั้ง Android และ iOS

## ฟีเจอร์หลัก
- **โหมดส่งไฟล์ (Host / Local HTTP Server):**
  - ตรวจจับ IP ของวง Hotspot อัตโนมัติ (`192.168.43.x`, `172.20.10.x`, `ap0`, `wlan0`)
  - สร้าง **QR Code** และ **PIN 4 หลัก** ป้องกันคนอื่นในวง Wi-Fi เดียวกันเข้าถึง
  - ส่งไฟล์แบบ **Streaming** ไม่กิน RAM แม้ส่งไฟล์วิดีโอขนาดใหญ่
  - มี **หน้าเว็บในตัว** ให้เครื่องรับที่ไม่ได้ลงแอปสามารถสแกน QR เพื่อดาวน์โหลด/อัปโหลดผ่านเบราว์เซอร์ได้ทันที
  - เปิด **Wakelock** กันหน้าจอดับระหว่างส่งไฟล์
- **โหมดรับไฟล์ (Client):**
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
