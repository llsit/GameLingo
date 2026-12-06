# GameLingo

โครง Rust + Slint สำหรับโปรแกรมแปลข้อความเกม English → Thai บน Windows 64-bit

## เปิดหน้าต่างต้นแบบ

ติดตั้ง Rust stable สำหรับ Windows MSVC พร้อม Visual Studio Build Tools (Desktop development with C++) แล้วรัน `cargo run` จากโฟลเดอร์นี้ การ build ครั้งแรกต้องใช้เครือข่ายเพื่อดึง dependencies

ตอนนี้มีหน้าต่าง Slint และ interface แยก Capture, OCR, Translator และ Overlay ขั้นต่อไปคือเชื่อม Windows Graphics Capture สำหรับเลือกหน้าต่างและตัด ROI, Windows native OCR สำหรับอ่านข้อความ, Hy-MT2 1.8B GGUF ผ่าน llama.cpp บน CPU และ Win32 overlay สำหรับแสดงผลภาษาไทย

เอกสารออกแบบอยู่ใน `docs/` เก็บไฟล์โมเดลและ runtime แยกจาก source control
