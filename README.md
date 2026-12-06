# GameLingo

ต้นแบบ Rust + Slint สำหรับแปลข้อความเกม English → Thai บน Windows 64-bit

### v0.2.3

คง Hy-MT2 หนึ่งโปรเซสต่อรอบเล่น ใช้ CPU สองเธรด เมื่ออ่านซับใหม่ตรงกันสองรอบและคำขอเดิมเริ่มมาแล้วอย่างน้อย 1.6 วินาที จะยกเลิกคำขอเดิมแล้วอ่านซับล่าสุดต่อ หากเกมเสียโฟกัสเกิน 650 มิลลิวินาทีก็ยกเลิกงานที่ค้าง คำขอแปลมีเวลาไม่เกิน 10 วินาที

ใช้ `--smoke-cancel` ทดสอบยกเลิกคำขอแรกและให้โมเดล PID เดิมแปลคำขอถัดไป บันทึกการเล่นจะแสดง `CANCEL_REQUESTED` และ `CANCELLED` แยกจากข้อผิดพลาดหรือหมดเวลา

### v0.2.2

ทยอยแสดงคำแปลภาษาไทยเหนือซับเกมจากผลที่ Hy-MT2 ส่งมา คำขอที่ใช้เวลานานเกิน 14 วินาทีจะหมดเวลาโดยแอปอ่านซับถัดไปต่อ โมเดลยังใช้ CPU สองเธรดทั้งตอนอ่าน prompt และตอนสร้างคำแปล GTA V อ่านแถบล่างประมาณ 18% ของความสูงหน้าต่าง

บันทึกใน `%TEMP%/GameLingo-live.log` มี `ocrMs`, `FIRST_THAI`, `TRANSLATED`, `SKIPPED` และ `OVERLAY gapPx` สำหรับตรวจคอขวดและระยะเหนือซับอังกฤษโดยไม่เก็บประโยคที่จับได้

### v0.2.1

เปิด `gamelingo-v0.2.1.exe` หรือ `Run-GameLingo.cmd` รุ่นนี้โหลด Hy-MT2 เมื่อเริ่มเลือกหน้าต่างเกม เก็บโมเดลในโปรเซส llama-server ตลอดรอบเล่น และปิดโปรเซสเมื่อกดหยุดหรือปิดแอป การส่งข้อความใช้ `127.0.0.1` พร้อมคีย์เฉพาะรอบ และใช้ไฟล์ `runtime/llama-server.exe` ที่อยู่ในแพ็กเกจ llama.cpp ชุดเดิม

`gamelingo-v0.2.1.exe --smoke-image PATH` อ่านซับจากภาพทดสอบแล้วแปลสองคำขอผ่าน PID เดียวกัน รายงาน `ready_ms` และ `request_ms` แยกกัน

ตัวจับภาพเริ่มจากแถบกลางด้านล่าง สำหรับ GTA V จะอ่านเฉพาะแถบนี้เพื่อลดงาน OCR และลดการเลือกข้อความ HUD ตำแหน่งซับไทยคำนวณจากกรอบซับอังกฤษที่ตรวจพบและเว้นช่องว่าง 10 พิกเซล ผลที่กลับมาหลังตรวจพบประโยคใหม่ยังถูกทิ้งเพื่อไม่จับคู่คำแปลผิดบรรทัด

## เตรียมเครื่องและเริ่มใช้งาน

1. เตรียม Rust stable และเครื่องมือ build สำหรับ Windows เปิด English Optical Character Recognition ใน Windows Language settings
2. แตกแพ็กเกจ Windows CPU x64 จาก [llama.cpp releases](https://github.com/ggml-org/llama.cpp/releases) ให้ `runtime/llama-server.exe` อยู่คู่กับ DLL จากแพ็กเกจ เก็บไฟล์ [Tencent Hy-MT2 1.8B Q4_K_M](https://huggingface.co/tencent/Hy-MT2-1.8B-GGUF) ไว้ที่ `models/hy-mt2.gguf`
3. เปิด `Run-GameLingo.cmd` เพื่อเปิด build ล่าสุดที่เตรียมไว้ จาก source ของ Rust ให้ใช้ `cargo build --release` แล้วเปิด `target/release/gamelingo.exe`
4. เปิดเกมเป็น windowed หรือ borderless กด **เลือกหน้าต่างเกม** แล้วเลือกเกมจากรายการ กลับเข้าเกมและรอให้ข้อความอยู่บนจอสองรอบ OCR กด **หยุด** ในหน้าต่าง GameLingo เพื่อจบ session

ชุดที่ใช้ตรวจต้นแบบคือ llama.cpp Windows CPU `b13030` และ Tencent Q4_K_M revision `6c541cd9ceb0f6ae60efb2c29fb597a498203db1` โดยไฟล์ GGUF ที่ดาวน์โหลดมี SHA-256 `dc5f44fcf1fa496ee7ad725982c0c8c553a4de00259b53af84c4b89fb0c06699`

หลังเตรียมไฟล์ครบ การจับภาพ OCR และแปลทำในเครื่อง ใช้ CPU สอง threads และ cache ในหน่วยความจำต่อ session ต้นแบบใช้ Win32/GDI อ่านพิกเซลที่มองเห็นของหน้าต่างเกมด้านหน้า จึงควรให้หน้าต่างเกมอยู่บนจอและไม่มีหน้าต่างอื่นบัง โปรแกรมให้คะแนนบรรทัดจากตำแหน่ง OCR โดยเน้นซับใกล้กึ่งกลางด้านล่าง รองลงมาคือด้านบน เมนูหรือ HUD ที่อยู่ในตำแหน่งคล้ายกันอาจถูกเลือกได้

## ตรวจการทำงาน

- OCR อย่างเดียว: `powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File scripts/session.ps1 -SmokeTest`
- OCR → Hy-MT2: `python scripts/run-prototype.py --smoke-translate` หรือ `cargo run --release -- --smoke-translate`
- ทดสอบบนเดสก์ท็อป: เปิด Notepad หรือเกมแบบ windowed ซึ่งมีข้อความอังกฤษ เลือกหน้าต่าง แล้วตรวจว่าซับไทยปรากฏและหายเมื่อสลับหน้าต่าง

เอกสารออกแบบอยู่ใน `docs/` เก็บไฟล์โมเดลและ runtime แยกจาก source control
