# GameLingo — Combined Implementation Specification

v1.0 • 6 ธันวาคม 2026

เอกสารภาษาไทยสำหรับ Windows offline game translator; ตัวเลข performance เป็น target ไม่ใช่ผลทดสอบจริง

## สารบัญ

1. [PRD](01-PRD.md)
2. [TRD](02-TRD.md)
3. [APP-FLOW](03-APP-FLOW.md)
4. [DESIGN-BRIEF](04-DESIGN-BRIEF.md)
5. [BACKEND-SCHEMA](05-BACKEND-SCHEMA.md)
6. [IMPLEMENTATION-PLAN](06-IMPLEMENTATION-PLAN.md)
7. [SOURCES-AND-ASSUMPTIONS](07-SOURCES-AND-ASSUMPTIONS.md)

# 1. Product Requirements Document

## 1.1 ปัญหาและเป้าหมาย

ผู้เล่นต้องการอ่านบทสนทนาและข้อความในเกมเป็นภาษาไทยโดยไม่สลับหน้าต่าง ไม่เสียค่า AI API และใช้ได้ขณะไม่มีเครือข่าย GameLingo จับภาพเฉพาะบริเวณที่เลือก อ่านข้อความ แปลในเครื่อง แล้วแสดงคำแปลใน overlay ที่ไม่แย่ง focus เกม

คำว่า real-time ในผลิตภัณฑ์นี้หมายถึงแปลข้อความที่นิ่งแล้วตามรอบ sampling ไม่ใช่แปลทุก rendered frame และไม่รับประกันตามบทพูดที่เปลี่ยนเร็วกว่า inference

## 1.2 ผู้ใช้และงานหลัก

- Primary: ผู้เล่นเกมเนื้อเรื่อง English → Thai บนคอมระดับเครื่องอ้างอิง
- Secondary: ผู้เล่นที่ต้องการ glossary คำเฉพาะ ชื่อตัวละคร หรือข้อความ UI ซ้ำ
- งานหลัก: เปิดแอป → เลือกเกม → เลือก ROI → ทดลอง OCR → เริ่มแปล → หยุด/ซ่อนด้วย hotkey

## 1.3 MVP scope และ functional requirements

- `FR-01 Setup`: ตรวจ WGC, OCR English pack, storage และ model manifest; import โมเดลได้โดยไม่บังคับสมัครสมาชิก
- `FR-02 Profile`: สร้าง/แก้ไข/ลบ game profile พร้อม executable identity, ภาษาต้นทาง/ปลายทาง, ROI และ overlay settings; ต้องเลือกหน้าต่างจริงใหม่ทุก session ไม่บันทึก HWND ถาวร
- `FR-03 Capture`: ผู้ใช้เลือกหน้าต่างผ่าน picker; ROI เดียวใน client content; preview และปรับใหม่ได้; ไม่จับทุกจอโดยอัตโนมัติ
- `FR-04 OCR`: ใช้ installed native OCR language ที่ตรง source; แสดงข้อความต้นฉบับให้ตรวจและแก้ใน manual mode; ไม่เดา language pack ที่ขาด
- `FR-05 Translate`: auto เมื่อข้อความนิ่ง และ manual snapshot; bounded queue, timeout, cancel, exact cache; ไม่มีคำแปลเก่าหลัง pause หรือเปลี่ยน ROI
- `FR-06 Overlay`: Thai text shaping, opacity, font size, width, position; click-through ขณะเล่น; edit mode แยกชัดเจน; hide/pause hotkeys
- `FR-07 Models`: ดู license/runtime/device/size และสถานะ available/verified/ready; เปลี่ยนได้ขณะ pause; validation ล้มเหลวต้องไม่แทนโมเดลเดิม
- `FR-08 Glossary`: คำแปลตายตัวแบบ exact normalized whole segment ใน MVP; ไม่อ้าง token-level term enforcement; การแก้ glossary ต้อง invalidate cache ผ่าน revision
- `FR-09 Storage`: cache เปิด/ปิด/ลบได้; history ปิดเป็นค่าเริ่มต้น; ลบ local data จาก UI; diagnostic export แบบไม่มีข้อความต้นฉบับเป็นค่าเริ่มต้น
- `FR-10 Recovery`: target closed/minimized, access denied, black capture, OCR pack missing, worker crash, model mismatch, disk full และ device lost มี error ที่แก้ได้และไม่ทำให้เกมหยุด

## 1.4 ขอบเขตที่เลื่อนไปหลัง MVP

Speech-to-text, เสียงพากย์, automatic full-screen text layout replacement, หลาย ROI/เกมพร้อมกัน, visual novel hooking, mobile/macOS/Linux, cloud translation, account/sync/payment, fine-tuning, context จากหลายบทสนทนา และการรองรับ exclusive fullscreen โดยรับประกัน ไม่อยู่ใน MVP

UI เตรียม adapter boundary สำหรับ platform อื่นได้ แต่ยังไม่ลงทุนทำ implementation ข้าม platform

## 1.5 Success gates

เกณฑ์นี้เป็นเป้าหมายทดลองบน fixture ที่กำหนดใน implementation plan ยังไม่มีผลวัดจริง

- `G-01 Offline`: หลังเตรียม assets และปิด network แล้วครบ flow 30 นาทีได้; core ไม่มี HTTP listener และไม่สร้าง outbound connection ระหว่าง capture/OCR/translate
- `G-02 Interactive`: warmed cache-miss end-to-end p50 ≤1,500 ms, p95 ≤3,000 ms; วัดตั้งแต่ fixture แสดงข้อความสมบูรณ์จน present overlay รวม sampling/debounce ส่วน cache-hit path วัดแยกจาก stable OCR text accepted ถึง overlay present p95 ≤100 ms และต้องรายงาน cache-hit end-to-end ที่รวม sampling ด้วย ห้ามเอาตัวเลขสองช่วงนี้มาเทียบตรงกัน
- `G-03 Resource`: Eco mode peak aggregate private bytes ของ app + worker ≤4 GiB; idle หลัง pause 10 วินาที CPU เฉลี่ย ≤2% ของทั้งเครื่อง; GPU inference off; peak GPU memory เพิ่มจาก app/capture/overlay ≤512 MiB ใน fixture ที่ระบุ
- `G-04 Game impact`: median FPS ลด ≤5%, p95 frame time เพิ่ม ≤10% เทียบ baseline เดียวกัน ในเกมทดสอบอย่างน้อย 2 เกม; ใช้ผลซ้ำ 3 รอบ ห้ามอ้างใช้ได้ทุกเกม
- `G-05 Quality`: clean-text EN→TH blind review 200 รายการ เฉลี่ย adequacy ≥4/5 และ critical error ≤2%; critical คือกลับความหมายปฏิเสธ ตัวเลข ภารกิจ หรือชื่อสำคัญจนผู้เล่นตัดสินใจผิด
- `G-06 OCR`: บน fixture EN แนวนอนที่ผ่านขอบเขต font/contrast, normalized CER ≤5%; แยก OCR error จาก translation error ไม่รวมเป็นคะแนนเดียว
- `G-07 Reliability`: soak 60 นาที ไม่มี crash, queue ไม่โต, stale result present = 0; live memory หลัง warm-up ไม่โตต่อเนื่อง >200 MiB ใน 30 นาทีสุดท้าย

ถ้าไม่ผ่าน G-02/G-03/G-04 ให้ปรับ sampling/threads/limits แล้ววัดใหม่; หากยังไม่ผ่านให้สถานะ preview หรือ manual mode ห้ามเปลี่ยนตัวเลขเป็นผลสำเร็จ

## 1.6 Acceptance scenarios

- `AT-01` fresh install แบบ standard user ตรวจ dependency และแสดง missing OCR/model ได้; เตรียม offline bundle แล้วเปิดใหม่โดยไม่ใช้ network ผ่าน G-01
- `AT-02` เลือกเกม borderless 1080p, ROI, source English, target Thai แล้วเห็น OCR preview และคำแปลจากโมเดลจริง; ผ่าน G-02/G-05/G-06
- `AT-03` สลับ A→B ระหว่าง inference, pause, เปลี่ยน profile และ resume; คำแปล A ห้ามแสดงใน generation ใหม่
- `AT-04` resize/move/Alt-Tab/minimize/close และจอ DPI ต่างกัน; overlay ไม่ลอยเหนือโปรแกรมอื่น ไม่แย่ง focus และหยุดเมื่อ target ไม่ active
- `AT-05` click-through ใช้งาน mouse ในเกมได้; edit overlay ผ่าน hotkey และ Esc คืนสู่เกมได้; hotkey conflict มีคำอธิบายและตั้งใหม่
- `AT-06` model checksum ผิด, worker timeout/crash, disk full และ DB corrupt ถูกจำลอง; UI ยังตอบสนอง ไม่ silent fallback ไป cloud
- `AT-07` cache hit ไม่เรียก engine; เปลี่ยน model/runtime/prompt/glossary/decoder แล้วไม่ hit ค่าเก่า; clear cache/history ลบจริงในระดับ logical records
- `AT-08` ผ่าน resource/FPS/soak gates และเก็บ raw benchmark metadata
- `AT-09` Thai combining marks ไม่ถูกตัด บรรทัดไม่ทับกันที่ 100/125/150/200% DPI; contrast และ keyboard navigation ผ่าน
- `AT-10` installer upgrade/migration/rollback และ uninstall มีตัวเลือกเก็บหรือลบข้อมูล; notices ของโมเดล/runtime/Slint ครบ

## 1.7 Distribution และธุรกิจ

MVP ไม่มี subscription หรือ activation server; อาจแจก installer กับ model pack แยกเพื่อไม่ให้ installer ใหญ่และจัดการสิทธิ์แยกกัน การขายในอนาคตเป็น product decision ที่ต้องผ่าน license review ของ artifact ทุกชิ้น รวม Slint, fonts และ dependency; ไม่ถือว่า local/offline แปลว่าแจก weights ได้เสมอ

## 1.8 ความเสี่ยงผลิตภัณฑ์

Native OCR อาจอ่าน stylized/vertical/typewriter text ไม่ดี; exclusive fullscreen หรือ protected surface อาจจับไม่ได้; CPU inference แย่ง CPU เกมได้แม้ไม่ใช้ GPU; ข้อกำหนดแต่ละเกมและ anti-cheat เปลี่ยนได้ แอปต้องแสดงคำเตือนเฉพาะก่อนเริ่มใช้กับเกมนั้น และให้ทางเลือกปิด overlay/หยุดใช้งาน โดยไม่รับรองความปลอดภัยจากการลงโทษ


---

# 2. Technical Requirements Document

## 2.1 Platform และ build baseline

Windows 10 22H2 x64 และ Windows 11 x64 เป็น test targets ของ MVP; การรองรับ API ไม่ได้หมายถึงรับรองสถานะ security support ของ OS ทุกเครื่อง ใช้ Rust stable ที่ pin ใน rust-toolchain.toml, Slint version ที่ pin, MSVC toolchain, Windows SDK และ C++ runtime ที่ installer ตรวจครบ

ใช้ `windows` crate สำหรับ WinRT/Win32, `rusqlite` สำหรับ SQLite, `serde` สำหรับ versioned settings/IPC, Tokio สำหรับ orchestration I/O/timers เท่านั้น ไม่รัน blocking OCR/inference บน async executor หรือ Slint UI thread การเลือก crate version ต้อง lock และทดสอบก่อน Phase 1 exit

WGC ตรวจ `GraphicsCaptureSession::IsSupported()` ก่อนเปิด capture; OCR ตรวจ `AvailableRecognizerLanguages`, `TryCreateFromLanguage` และ `MaxImageDimension` ทุกเครื่อง [Microsoft capture](https://learn.microsoft.com/en-us/windows/uwp/audio-video-camera/screen-capture), [OcrEngine](https://learn.microsoft.com/en-us/uwp/api/windows.media.ocr.ocrengine)

## 2.2 Architecture และ ownership

```mermaid
flowchart LR
 UI[Slint control UI] --> C[SessionController]
 C --> W[WGC capture adapter]
 W --> R[ROI crop / change detector]
 R --> O[Native OCR worker]
 O --> S[Text stabilization]
 S --> G[Exact glossary]
 G --> K[Cache service]
 K -->|miss| E[TranslationEngine adapter]
 E --> P[Local inference worker]
 P --> V[Result validation / generation check]
 K -->|hit| V
 V --> X[Win32 overlay thread]
 K --> DB[(SQLite)]
```

`SessionController` เป็นเจ้าของ state/generation และกำหนด stop order; UI ส่ง command และรับ immutable snapshots ผ่าน channel; overlay มี Win32 message loop ของตัวเอง; capture มี D3D11 device/frame pool; OCR อยู่ worker ที่ initialize WinRT apartment ตาม API และใช้ engine serially; DB มี single writer actor และ read connections ระยะสั้น

App เรียก inference worker process เพียงตัวเดียวผ่าน named pipe ที่ ACL จำกัด current user ไม่มี TCP server ไม่ต้องเปิด firewall Worker ช่วยหยุด inference ที่ไม่ยอม cancel และจำกัด crash scope แต่ไม่ถือเป็น security sandbox; model import จึงยังต้องตรวจแหล่งที่มา

## 2.3 Capture / ROI / OCR

1. เปิด picker ให้ผู้ใช้เลือกหน้าต่าง ไม่ auto-capture ตาม executable โดยไม่ยืนยัน ใช้ content size ของ frame เป็นแหล่งพิกัด ไม่สมมติเท่ากับ outer window rect
2. เก็บ ROI เป็น normalized `(x,y,w,h)` ในช่วง [0,1] และอ้างอิง client content; transform frame pixels ↔ client ↔ screen ผ่าน `CoordinateMapper` ที่ทดสอบด้วย DPI/multi-monitor/negative screen coordinates
3. รับ latest frame; sample เริ่มต้นทุก 500 ms (ปรับ 200–2000 ms); crop ก่อน CPU readback, ห้ามเก็บ full-frame backlog; คืน frame/surface ทันทีเมื่อใช้เสร็จ
4. pixel diff บน downscaled ROI เป็น optimization; บังคับ OCR refresh อย่างน้อยทุก 2 s ขณะ active เพื่อไม่พลาดการเปลี่ยนเล็กน้อย
5. resize/frame-pool recreate เพิ่ม generation และล้าง text stability; invalid ROI หยุดพร้อมให้เลือกใหม่ ไม่ silently crop คนละพื้นที่
6. scale OCR image โดยไม่เกิน `MaxImageDimension`; ส่ง SoftwareBitmap format ที่ API รองรับ พร้อมตรวจ stride/alpha; image preprocessing grayscale/upscale เป็น setting ที่ benchmark แยก
7. รวมบรรทัดตาม reading order, Unicode NFC, trim และ collapse horizontal whitespace; เก็บ punctuation/digits/case; ไม่ลบอักขระที่คิดว่าเป็น noise แบบไม่รู้บริบท
8. OCR ไม่มี calibrated confidence ที่แอปพึ่งได้เสมอ: ใช้ stability/empty/length/script heuristics และแสดงว่าเป็น heuristic; native OCR adapter คืน `confidence: None` หากไม่มีค่าจาก API
9. ต้องพบ normalized text เดียวกันสอง OCR samples จึงแปลอัตโนมัติ; manual snapshot ข้าม stability ได้; เมื่อ text hash ใหม่ต่างจากที่แสดง ให้ล้างคำแปลเดิมและตั้ง pending ทันที
10. ไม่มีข้อความต่อเนื่อง 2 samples ให้ clear overlay และ invalidate งาน; sample ยังเปลี่ยนตลอดให้รอ ไม่คิวแต่ละตัวอักษรจาก typewriter animation

## 2.4 Overlay contract

ใช้ external top-level Win32 HWND ของแอปเอง, Direct2D + DirectWrite; styles เริ่มต้น `WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_LAYERED` และ hit-testing/click-through ที่ตรวจจริงตาม renderer; ห้ามถือว่า `WS_EX_TRANSPARENT` อย่างเดียวรับประกัน input pass-through

Normal mode ไม่รับ focus; edit mode จึงเปิด interaction ชั่วคราวและแสดงกรอบ/ปุ่มกลับ edit mode ต้องไม่เปิดโดย accident จาก click เกม วาง overlay ตาม client content, clamp เข้าหน้าจอ, ซ่อนเมื่อ target ไม่ foreground/minimized/closed หรือ capture paused

ใช้ window capture เป็น default เพื่อไม่จับ overlay; หากใช้ display capture ต้องเรียก `SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE)` กับ HWND ที่แอปเป็นเจ้าของ ตรวจ return value และทดสอบ feedback loop หาก exclude ไม่ได้ให้ห้าม display-capture auto mode และเสนอ window capture หรือ manual แบบซ่อน overlay ตอน snapshot ห้ามถือว่า affinity เป็น DRM [Microsoft API](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setwindowdisplayaffinity)

Exclusive fullscreen, HDR สีผิด, protected/black capture หรือ anti-cheat block: แสดง unsupported/recovery; ไม่แก้ด้วย inject/hook/driver และไม่ขอ admin โดยอัตโนมัติ

## 2.5 TranslationEngine และ worker protocol

```rust
pub trait TranslationEngine: Send {
    fn capabilities(&self) -> EngineCapabilities;
    fn load(&mut self, spec: &ModelSpec) -> Result<(), EngineError>;
    fn translate(&mut self, req: &TranslationRequest,
                 cancel: &CancelFlag) -> Result<TranslationResult, EngineError>;
    fn unload(&mut self) -> Result<(), EngineError>;
}
```

Trait ใช้แบบ synchronous ภายใน worker ที่ทำงานทีละ request; parent ใช้ async IPC แยกต่างหาก ไม่มีข้อสมมติว่า engine thread-safe หรือ FFI call interrupt ได้ทันที

- `ModelSpec`: artifact_id, artifact_sha256, runtime_id/version/build_hash, quantization, device, tokenizer_hash, template_hash, model_language_map
- `artifact_sha256` คือ SHA256 ของ immutable model pack archive; pack manifest แจกแจง path/size/SHA256 ของไฟล์ทุกชิ้น รวม weights หลายไฟล์ของ CTranslate2, tokenizer และ template; verify archive แล้ว verify extracted contents ป้องกัน file mutation ก่อน load; directory เปล่าไม่ใช่ artifact identity
- `TranslationRequest`: protocol_version=1, request_id(UUID), session_id, generation(u64), profile_id, text_id(SHA256), source_lang(BCP47), target_lang, normalized_text, deadline_ms, decode_config_hash; MVP context=[]
- `TranslationResult`: request_id, generation, translated_text, finish_reason, truncated, load_ms, inference_ms, cache_key; ไม่เปิดเผย chain-of-thought หรือสันนิษฐานว่าทุกโมเดลคืน token usage
- Protocol: length-prefixed UTF-8 JSON, max message 1 MiB, Hello/Ready/Load/Translate/Cancel/Unload/Shutdown/Error; validate lengths, version และ request ID ก่อนอ่าน payload
- Input จำกัด 512 Unicode scalar values และ ≤256 source tokens หลัง tokenize; total runtime context cap 1024 tokens สำหรับ default LLM profile; output cap 256 tokens ปรับลดตาม context ที่เหลือ แยก NMT max input/output lengths ตาม adapter
- ข้อความเกิน cap แบ่งที่ sentence/line boundary เป็นสูงสุด 4 chunks ใน manual mode; auto mode แจ้ง ROI ใหญ่เกินไป ไม่ตัดข้อความเงียบ ๆ
- Language map: app ใช้ `en`,`th`; M2M100 ตั้ง src language และ forced target BOS ตาม tokenizer; LLM ใช้ official translation template ของแต่ละรุ่น; TranslateGemma ต้อง adapter ของมันเอง ไม่ใช้ generic chat template
- Decode parameters ต้อง version/hash, benchmark ด้วย fixed seed หาก runtime รองรับ; output reject เมื่อ empty, truncated, malformed หรือเป็น explanation นอก translation contract; ไม่ cache ข้อผิดพลาด; heuristic script check ให้ warning ไม่ถือเป็น quality score
- Exact whole-segment glossary lookup ก่อน engine; ไม่มี arbitrary prompt จาก OCR ที่ให้สิทธิ์ execute tool; translation model ไม่มี tools หรือ network

## 2.6 Runtime / model decision

Hy-MT2 มี official GGUF และแสดงตัวอย่าง llama.cpp; เป็นหลักฐานการรองรับรูปแบบ แต่ยังไม่ยืนยัน binary/version/quantization บนเครื่องนี้ ต้อง pin build และรัน smoke test EN→TH [official GGUF](https://huggingface.co/tencent/Hy-MT2-1.8B-GGUF)

M2M100 เป็น encoder-decoder; ใช้ CTranslate2 C++ API ผ่าน worker และ conversion ที่ทำซ้ำได้ เป็น baseline CPU INT8 เนื่องจาก upstream รองรับ M2M-100 ไม่ใช้ llama.cpp แทนโดยสมมติว่าเหมือน LLM [CTranslate2](https://github.com/OpenNMT/CTranslate2), [conversion guide](https://github.com/OpenNMT/CTranslate2/blob/master/docs/guides/transformers.md)

HY-MT1.5 ต้องตรวจ runtime/artifact จริงและ Tencent HY Community License แยกจาก Hy-MT2; TranslateGemma 4B ใช้เป็น quality comparator หลังตรวจ language pair/template/conversion และ Gemma terms; ไม่รับประกัน text-only runtime conversion จากการที่ upstream เป็น multimodal checkpoint

ONNX Runtime เป็นทางเลือกในอนาคต ไม่ใช่ runtime ที่ต้องทำพร้อม CTranslate2 ใน MVP; ต้องมี validated encoder/decoder/cache graph, tokenizer และ parity tests ก่อนเพิ่ม CUDA/Vulkan เป็น optional post-MVP; Eco ไม่มี GPU offload, ไม่เลือก FP8 เพียงเพราะไฟล์เล็ก

MVP เปิดให้เลือกเฉพาะ Eco config ที่ผ่าน gate; enum Balanced/Quality ใน data model สงวนไว้ก่อน UI จะ enable ได้เมื่อ config นั้นมี benchmark ของตัวเอง และทั้งสองไม่หมายถึงเปิด GPU อัตโนมัติ

## 2.7 Scheduling, deadlines และ stale results

- Capture/OCR/inference แต่ละ stage มี one in-flight + one replaceable latest slot; ไม่ใช้ unbounded FIFO
- Session generation เพิ่มเมื่อ start ใหม่, pause, target inactive/closed, ROI/language/model/glossary/profile/settings ที่เปลี่ยน semantic output หรือ text candidate ใหม่
- Result present ได้เมื่อ session/generation/text_id ตรง current candidate และ target active เท่านั้น; เช็คอีกครั้งที่ overlay receiver เพื่อกัน race ระหว่าง enqueue กับ present
- งานใหม่ส่ง cancel งานเก่า; ถ้า worker ยกเลิกไม่ได้ให้ทิ้ง result และใช้ latest หลังจบ ไม่ spawn workers เพิ่ม
- Hard inference timeout เริ่มต้น 10 s; cancel grace 500 ms แล้ว terminate worker หากยังติด; หลัง crash ให้หนึ่ง supervised restart ต่อ user retry ไม่ restart loop อัตโนมัติ
- End-to-end auto result age >3 s จาก complete source onset เป็น failed latency gate ใน benchmark; live app แสดงสถานะช้าและไม่ present หาก source ไม่ตรง; timeout 10 s ไม่ใช่ latency ที่ยอมรับสำหรับ release
- Thread default `min(4, max(1, physical_cores - 2))`; benchmark 1/2/4 threads ตามจำนวน core จริง, worker priority BelowNormal; ไม่สมมติว่า i5 gen10 ทุกตัวมี cores เท่ากัน
- Pause ปิด capture/OCR scheduler, invalidate, clear overlay และ cancel; เก็บโมเดลไว้ 60 s แล้ว unload หากไม่ได้ resume

## 2.8 Storage, privacy และ nonfunctional requirements

- `%LOCALAPPDATA%/GameLingo/`: app.db, models/, licenses/, logs/; import copy เข้า managed directory, ป้องกัน path traversal/symlink escape, checksum ก่อน atomic rename จาก .partial; disk free ต้องพอ temporary + final artifact
- `NFR-01`: ไม่มี network ใน translation path; model download เป็น explicit user action แยกจาก core; ไม่มี telemetry/crash upload ใน MVP
- `NFR-02`: ไม่บันทึก screenshots; cache มีข้อความ เปิดเป็นค่าเริ่มต้นโดยแจ้ง onboarding; history opt-in ปิดเริ่มต้น; ทั้งสองเป็นข้อมูลส่วนตัว ไม่ใช่ encrypted DB
- `NFR-03`: logs มี error codes/timing/model ID ไม่มี OCR text, window title/full path หรือ image; rotating logs 10 MiB ×3; diagnostic export ให้ preview/redaction ก่อนบันทึก
- `NFR-04`: DB WAL, FK, transactions, migrations, backup/recovery ตาม schema doc; failure cache write ไม่ทำให้ผลแปลล้มเหลว
- `NFR-05`: hotkeys ใช้ RegisterHotKey และ configurable; ไม่มี keyboard injection; application manifest PerMonitorV2; standard-user execution
- `NFR-06`: installer ไม่ติดตั้ง model/license ที่ยังไม่ผ่าน review; SBOM/notices, artifact hash และ reproducible conversion recipe เป็น release outputs

## 2.9 Error taxonomy

`CaptureUnsupported`, `CaptureDenied`, `TargetUnavailable`, `CaptureBlank`, `OcrLanguageMissing`, `OcrImageTooLarge`, `ModelInvalid`, `UnsupportedLanguage`, `EngineUnavailable`, `EngineTimeout`, `EngineCrashed`, `OutputInvalid`, `StorageFull`, `DatabaseCorrupt`, `HotkeyConflict` ต้องมี user action และ retry policy ใน App Flow; ไม่ retry permission denied แบบวนลูป ไม่เปลี่ยน engine/device เองโดยไม่ให้ผู้ใช้รู้


---

# 3. App Flow

## 3.1 First launch

```mermaid
flowchart TD
 A[เปิดแอป] --> B[ตรวจ Windows / WGC / OCR]
 B -->|ไม่พร้อม| C[แสดงสิ่งที่ขาดและวิธีแก้]
 B -->|พร้อม| D[อธิบาย capture / cache / ข้อจำกัดเกม]
 D --> E[Import หรือเตรียม model pack]
 E --> F[ดู license และตรวจ SHA256 / runtime]
 F -->|ผิด| G[ปฏิเสธ pack คงโมเดลเดิม]
 F -->|ผ่าน| H[Smoke test EN to TH บน CPU]
 H --> I[สร้าง profile และเลือกเกม]
 I --> J[เลือก ROI / OCR preview]
 J --> K[ทดสอบคำแปลและตำแหน่ง overlay]
 K --> L[พร้อมเริ่ม session]
```

ไม่ดาวน์โหลด OCR pack/โมเดลเบื้องหลังเอง หาก offline และไม่มี asset ให้แสดงรายการที่ต้อง import พร้อม version และขนาดจริง ไม่ใช้ข้อความ “offline พร้อมแล้ว” ก่อน smoke test สำเร็จ Checkbox history เริ่ม unchecked; cache แจ้งว่าบันทึกข้อความในเครื่องและปิดได้

## 3.2 State machine

State หลักเป็น enum เดียว: `SetupRequired`, `Idle`, `Preparing`, `Running`, `Paused`, `RecoverableError`, `Stopping` ส่วน stage status เช่น OCR/Translating เป็น child status ไม่ใช่ state หลักอีกชุดที่ขัดกัน

1. `SetupRequired → Idle`: capability, OCR source pack และ verified model พร้อม
2. `Idle → Preparing`: Start; validate target/ROI/languages, load worker, allocate capture และ overlay; ยังไม่จับภาพจนผู้ใช้เลือก target
3. `Preparing → Running`: ทุก component ready; เพิ่ม generation และแสดงสถานะกำลังอ่าน
4. `Running → Paused`: pause hotkey, target inactive/minimized หรือเปิด edit mode; cancel/clear ตาม TRD
5. `Paused → Preparing`: Resume โดยผู้ใช้; ตรวจ target identity/size และ reload model หาก unload แล้ว; กลับ foreground อย่างเดียวไม่ resume อัตโนมัติ
6. `Running/Preparing → RecoverableError`: hard failure; stop scheduling, invalidate และ clear overlay ก่อนแสดง error
7. `RecoverableError → Preparing`: ผู้ใช้แก้สาเหตุแล้ว Retry; หาก model/pack ไม่พร้อมกลับ SetupRequired
8. `Running/Paused/RecoverableError → Stopping → Idle`: Stop; dispose capture/frame pool, cancel worker, flush DB แบบ bounded 2 s และซ่อน overlay
9. ออกจากแอป: Stopping แล้วปิด worker ด้วย graceful shutdown 2 s ก่อน terminate; ไม่รอ DB เขียนไม่สิ้นสุด

ทุก transition มี sequence ID; double-click Start ไม่สร้าง session ซ้อน; Stop เป็น idempotent

## 3.3 Running translation flow

- Timer เลือก latest frame; crop ROI → pixel change gate → native OCR → normalize
- ถ้าข้อความใหม่ต่างจาก current text: เพิ่ม generation, clear คำแปลเก่า, ตั้ง candidate ใหม่; รอ OCR ตรงกันสอง samples
- ถ้าว่างสอง samples: invalidate/clear; ถ้าข้อความยังไม่นิ่ง: แสดง “รอข้อความนิ่ง” ใน control UI ไม่กระพริบ overlay
- เมื่อ stable: exact glossary whole segment → semantic cache → engine; แต่ละคำขอมี request ID, generation และ deadline
- ผล valid และยัง current: present overlay, update last result ใน UI; cache เฉพาะ output ที่สำเร็จ; history เมื่อ opt-in เท่านั้น
- Text ซ้ำและ overlay ยัง valid: ไม่ OCR-to-engine ซ้ำ; force refresh OCR ตามช่วงที่กำหนด
- Engine ช้า: UI ยังใช้งานได้, รับ latest candidate, ไม่สะสมคำขอ; แสดง “กำลังแปล” พร้อม elapsed time และปุ่มหยุด

## 3.4 Manual snapshot

จาก Running หรือ Paused ผู้ใช้กด snapshot hotkey จะอ่าน ROI หนึ่งครั้ง ไม่เริ่ม auto scheduler ใน Paused; แสดง OCR text ให้แก้ก่อน Translate ได้ ผลแสดงใน result panel และ overlay เฉพาะเมื่อ target active และไม่อยู่ edit mode การแปลซ้ำที่แก้ OCR ถือ text_id ใหม่และผ่าน cache key ใหม่

Manual mode ไม่ใช่การจับ clipboard หรือ keylog; จะไม่รันเมื่อ target หายหรือไม่ active

## 3.5 Settings และ model switch

เปลี่ยน model/source/target/ROI/glossary หรือ decode settings: pause ก่อน → validate draft settings → load/smoke test เมื่อจำเป็น → commit SQLite transaction → invalidate generation → รอผู้ใช้ Resume ถ้า validation fail ให้ rollback draft และคง config เดิม ไม่มี silent partial switch

เปลี่ยน appearance เช่น font/opacity ไม่ต้อง retranslate; ส่ง overlay settings snapshot แบบ atomic; geometry ที่เปลี่ยน ROI ต้อง invalidate capture ตามเดิม

## 3.6 Error และ recovery contract

- `CaptureUnsupported/CaptureDenied`: หยุดและแสดง “จับภาพหน้าต่างนี้ไม่ได้”; เลือก target ใหม่หรือเปิด borderless; ไม่ retry เรื่อย ๆ
- `CaptureBlank`: ตรวจจาก preview/ผู้ใช้ยืนยันร่วมกับ heuristic เพราะฉากดำจริงไม่ใช่ protected เสมอ; ให้ลอง windowed/manual; ไม่พยายามหลบ protection
- `TargetUnavailable`: ซ่อน overlay ทันที ปิด capture; ต้องเลือกหน้าต่างใหม่ หาก executable เดิมเปิดใหม่ห้ามใช้ HWND เดิม
- `OcrLanguageMissing`: แสดงภาษาที่ขาดและวิธีติดตั้ง Windows language feature; ไม่ใช้ภาษา OCR อื่นอัตโนมัติ
- `OcrImageTooLarge`: ปรับ scale ตาม cap หรือให้ลด ROI; บอกว่าคุณภาพอาจลด
- `ModelInvalid/UnsupportedLanguage`: ไม่เริ่ม session; แสดง artifact/runtime/language ที่ไม่ผ่าน และกลับ Model Manager
- `EngineTimeout/EngineCrashed`: clear result, cancel/terminate ตาม deadline; Retry โดยผู้ใช้เท่านั้น; เสนอ CPU thread ลดลงหรือโมเดลอื่นที่ติดตั้งแล้ว
- `OutputInvalid`: ไม่ cache ไม่แสดงคำแปลค้าง; เก็บ error code ไม่เก็บ raw text ใน log; manual retry ได้
- `StorageFull`: ยังแปลได้แบบ memory-only, แจ้งว่า cache/history ไม่บันทึก; ไม่ลบ model เอง
- `DatabaseCorrupt`: ปิด connection, quarantine DB รวม WAL/SHM อย่างปลอดภัยแล้วเสนอ backup restore หรือสร้าง DB ใหม่; ห้าม overwrite ของเดิมทันที
- `HotkeyConflict`: บอก shortcut ใดใช้ไม่ได้และให้เลือกใหม่; ปุ่มบน UI ยังทำงานได้

## 3.7 เกมที่มี anti-cheat

ก่อนใช้ profile ครั้งแรก แสดงว่า “บางเกมไม่อนุญาตโปรแกรมจับภาพหรือ overlay โปรดตรวจข้อกำหนดของเกม การทำงานภายนอกเกมไม่ได้รับประกันว่าจะไม่ถูกลงโทษ” บันทึกการรับทราบต่อ profile เพื่อไม่ถามทุกครั้ง; game policy ที่เปลี่ยนต้องตรวจใหม่ ไม่มี badge “anti-cheat safe” ใน UI


---

# 4. Design Brief

## 4.1 แนวทาง

หน้าต่างควบคุมต้องบอกได้ทันทีว่าเลือกเกมใด อ่านบริเวณไหน โมเดลพร้อมหรือยัง และกำลังแปลหรือพักอยู่ ส่วน overlay ให้ผู้เล่นอ่านภาษาไทยได้โดยไม่บังข้อมูลสำคัญของเกม ไม่ตกแต่งให้ดูเหมือน FPS overlay หรือแจ้ง performance ที่ยังไม่ได้วัด

ใช้ Slint สำหรับ control window และ native Win32 overlay เป็นสอง surface ที่ share design tokens/typed settings แต่ไม่ได้ฝืนให้ Slint window กลายเป็น transparent overlay

## 4.2 Information architecture

- `Home / Session`: target selector, source→target, ROI preview, Start/Pause/Stop/Snapshot, stage status, latest source/translation
- `Game Profiles`: list, duplicate, rename, delete; ระบุ ROI ยังต้องยืนยันเมื่อ resolution เปลี่ยน
- `Models`: artifact/license/runtime/language/device/status, import/verify/smoke-test/remove; remove ไม่ได้ขณะโมเดลถูกใช้งาน
- `Glossary`: source segment, target segment, source/target language, scope profile; อธิบายว่า MVP จับคู่ทั้งข้อความ
- `Settings`: hotkeys, performance, appearance, privacy/storage, About และ third-party notices

หน้าต่างเริ่มต้น 1040×720 logical px, minimum 800×600; เนื้อหายาว scroll ได้ ไม่มีปุ่มสำคัญหลุดจอที่ 200% DPI Sidebar 180 px, main padding 24 px, spacing scale 4/8/12/16/24/32 px

## 4.3 Session layout

```text
GameLingo                         [สถานะ: หยุดพัก]
Session      เกม [เลือกหน้าต่าง...]    English → ไทย
Profiles     [ROI preview / เลือกบริเวณใหม่]
Models       Model: ...  | CPU | พร้อมใช้งาน
Glossary     [เริ่ม] [พัก] [หยุด] [แปลภาพเดียว]
Settings     ต้นฉบับ: ...
             คำแปล: ...
             กำลังแปล 0.8 s / cache hit / รอข้อความนิ่ง
```

ค่าเวลาบน UI เป็น current measurement ไม่ใช่การรับประกัน; หากยังไม่วัดให้ซ่อน metric ไม่แสดงศูนย์หรือค่าจำลอง แยก “อ่านภาพ”, “รอข้อความนิ่ง”, “กำลังแปล”, “พร้อม” เพื่อให้รู้สาเหตุ latency

## 4.4 Tokens และ typography

- Control dark theme: background `#15171B`, surface `#20242B`, text `#F5F7FA`, secondary `#BEC6D2`, accent `#8DB7FF`, error `#FFB4AB`; ตรวจ contrast จริงทุกสถานะ ห้ามใช้สีอย่างเดียวสื่อ error/running
- Font control: Segoe UI หรือ installed Thai-capable fallback; overlay เริ่มต้น Leelawadee UI/Thai fallback ที่ทดสอบกับ DirectWrite; ไม่ redistribute Microsoft fonts
- Base control text 14–16 logical px; headings 20–24 px; overlay เริ่มต้น 26 px ปรับ 18–40 px, line height ≥1.45 พร้อม top/bottom padding กันสระ/วรรณยุกต์ถูกตัด
- Thai wrapping ใช้ DirectWrite line breaking/shaping; ไม่ insert spaces ทุกตัวอักษร; วัด glyph layout จริงก่อนกำหนด panel height
- ไม่มี animation ต่อเนื่อง; status spinner จำกัดเฉพาะงาน active; high-contrast และ keyboard focus ring ต้องเห็นชัด

## 4.5 Overlay behavior

Default เป็น subtitle panel กึ่งกลางด้านล่างกว้าง 70% ของ game client, margin ล่าง 8%, background opacity 75% ปรับ 20–95%; ให้ผู้ใช้ย้ายออกจาก HUD และ ROI ได้ ไม่พยายามลบข้อความต้นฉบับในเกม

แสดงคำแปลไทยไม่เกิน 4 บรรทัดใน auto mode ถ้ายาวเกินให้ขยายตาม safe area ที่ผู้ใช้กำหนดหรือแสดงเครื่องหมายและปุ่มดูเต็มใน control UI; ไม่ย่อจนอ่านไม่ได้ ไม่ marquee; source text ปิดเริ่มต้นและเปิดได้

ขณะ playing: ไม่มี close button/drag handles ที่คลิกโดยไม่ได้ตั้งใจ; ขณะ edit: แสดงกรอบ, handles, label “โหมดจัดตำแหน่ง — Esc เพื่อกลับ”, pause capture เพื่อไม่เกิด feedback loop; overlay opacity กับ text opacity ปรับแยกกันได้

ข้อความหมดอายุเมื่อ source เปลี่ยน/ว่างสอง samples/target inactive/pause/stop; ไม่ทิ้งคำแปลเก่าไว้เหมือนยังเป็นปัจจุบัน มี hide toggle แยกจาก pause: Hide ยังประมวลผลและแสดงคำอธิบายใน UI; Pause หยุดงานด้วย

## 4.6 Keyboard และ accessibility

Hotkeys ที่เสนอ: `Ctrl+Alt+T` Start/Pause, `Ctrl+Alt+H` Hide, `Ctrl+Alt+R` Snapshot, `Ctrl+Alt+E` Edit overlay; ทั้งหมดเปลี่ยนได้และต้องตรวจ RegisterHotKey conflict ก่อนยืนยัน ไม่บังคับใช้ถ้าเกมชน shortcut

Tab order ตามงาน, Enter activate, Esc cancel edit/dialog, destructive delete มีชื่อสิ่งที่จะลบและยืนยันเฉพาะรายการนั้น Slint accessibility support ต้อง smoke-test กับ Windows Narrator รุ่นที่ pin; ไม่อ้าง screen-reader support จนทดสอบผ่าน; error มี text label, focus ไม่กระโดดตาม frame update

## 4.7 UX acceptance และ handoff

ส่งมอบ `MainWindow.slint`, `SessionView.slint`, `ModelManager.slint`, `SettingsView.slint`, shared `DesignTokens`, overlay text layout sample ภาษาไทย และ screenshots ของ Ready/Translating/Paused/Error/Edit ที่ DPI 100/150/200%

ผ่าน `AT-05/AT-09`: focus เกมไม่ถูกแย่งใน 100 updates, mouse click-through ใช้งานได้, Thai vowels/marks ไม่ clipped, long text ไม่ซ้อน, keyboard navigation ครบ, UI แสดง missing model/OCR และ recovery โดยไม่ต้องอ่าน log


---

# 5. Backend / Local Data Schema

## 5.1 MVP ไม่มี remote backend

`ProfileService`, `ModelRegistry`, `SettingsService`, `GlossaryService`, `CacheService`, `HistoryService` และ `BenchmarkRecorder` เป็น Rust local services ในแอป ใช้ SQLite เป็น durable store; model weights เป็นไฟล์ภายนอก DB; screenshots/frame buffers อยู่ RAM เท่านั้น ไม่สร้าง user/account/API server

DDL ที่ใช้เริ่ม implementation ได้อยู่ใน [schema.sql](schema.sql) SQLite ≥3.37 เพื่อใช้ STRICT tables; เวอร์ชันที่ bundle ต้อง pin ทดสอบ WAL/FK และเปิด `foreign_keys=ON` บนทุก connection

## 5.2 Entity relationships

```mermaid
erDiagram
 MODEL_ARTIFACTS ||--o{ GAME_PROFILES : selects
 GAME_PROFILES ||--|| CAPTURE_REGIONS : owns
 GAME_PROFILES ||--|| OVERLAY_SETTINGS : owns
 GAME_PROFILES ||--o{ GLOSSARY_ENTRIES : owns
 GAME_PROFILES ||--o{ TRANSLATION_CACHE : scopes
 GAME_PROFILES ||--o{ TRANSLATION_HISTORY : records
 MODEL_ARTIFACTS ||--o{ TRANSLATION_CACHE : fingerprints
 MODEL_ARTIFACTS ||--o{ BENCHMARK_RUNS : evaluates
 BENCHMARK_RUNS ||--o{ BENCHMARK_SAMPLES : contains
```

## 5.3 Data dictionary และ invariants

- `model_artifacts`: UUID ต่อ immutable artifact, official repo/revision/file SHA256, local relative path, runtime/build/template/tokenizer/quantization/license references และ approval status; แก้ artifact bytes ต้องสร้าง record ใหม่ ไม่ใช้ชื่อโมเดลแทน identity
- Artifact ใน DB เป็น immutable pack archive ไม่ใช่ไฟล์ weight เดียว: `artifact_sha256`/`size_bytes` อ้าง archive, `filename` เป็นชื่อ archive, `local_relpath` อ้าง managed extraction directory; manifest ภายในมี per-file hashes สำหรับ multi-file runtime ตรวจทุกไฟล์ก่อนพร้อมใช้ และเก็บ archive hash ใน metadata โดยไม่ต้องเก็บ archive ซ้ำหลัง import สำเร็จ
- `game_profiles`: UUID, display name, executable hint, language pair, selected artifact, performance config และ glossary revision; executable_hint ใช้ช่วยเลือก ไม่ใช้เรียก executable อัตโนมัติหรือ persist HWND
- `capture_regions`: หนึ่ง ROI ต่อ profile; normalized coordinates อ้าง client content; reference dimensions ใช้ตรวจการเปลี่ยน resolution
- `overlay_settings`: หนึ่ง row ต่อ profile; anchor/offset/width เป็น normalized client values; offsets ที่บันทึกต้องอยู่ใน safe range และ renderer clamp อีกครั้ง
- `glossary_entries`: per-profile exact whole-segment override; unique source normalized ต่อภาษาใน profile; transaction แก้ glossary พร้อม increment `glossary_revision`
- `app_settings`: versioned JSON ต่อ key; application deserialize เป็น typed struct แล้ว validate ก่อน commit; DB ไม่ตรวจ JSON shape แทน application
- `translation_cache`: semantic SHA256 key พร้อม metadata, source/target text, timestamps และ hit count; successful outputs เท่านั้น
- `translation_history`: opt-in snapshot ของ source/translation และ provenance; history_id ไม่ reuse request_id เพื่อรองรับการแสดงซ้ำ; profile delete cascade ลบ history/cache ของ profile
- `benchmark_runs/samples`: เก็บ reproducibility metadata และ numeric results; ไม่ FK samples เข้ากับ runtime sessions ที่หายไป; source fixture ใช้ fixture_id ไม่เก็บ copyrighted screenshots ใน DB
- `schema_migrations`: version/checksum/applied timestamp; ห้ามแก้ migration ที่ deploy แล้ว

ทุก timestamp เป็น UTC Unix milliseconds INTEGER; IDs เป็น UUID TEXT ยกเว้น semantic hashes; UI แสดงตาม timezone ของระบบเท่านั้น All SQL ใช้ bound parameters

## 5.4 Cache identity และ invalidation

สร้าง UTF-8 canonical JSON ด้วย key order คงที่และไม่รวม whitespace ที่แปรผัน แล้ว SHA256 จาก:

```text
cache_key = SHA256({
  cache_schema: 1,
  profile_id,
  source_lang, target_lang,
  normalization_version,
  normalized_text,
  artifact_sha256,
  tokenizer_sha256,
  runtime_id, runtime_version, runtime_build_hash,
  template_sha256,
  decode_config_sha256,
  glossary_revision,
  context_sha256: SHA256([])
})
```

ไม่รวม text_id อย่างเดียวเพราะ model/template/glossary เปลี่ยนความหมายได้; `engine_fingerprint` เป็น SHA256 ของ model/runtime/tokenizer/template/decoder ส่วนย่อยข้างต้น เก็บไว้ตรวจ audit ผล exact glossary ไม่ต้องลง translation cache เพราะอ่าน glossary ได้โดยตรง

LRU ใน RAM cap 200 entries/8 MiB; disk cache cap 200 MiB และ TTL 30 วัน; evict oldest `last_accessed_at_ms` แบบ batch ไม่ block present; cache-disabled ห้าม read/write disk หรือ RAM semantic cache ยกเว้น current displayed result สำหรับไม่กระพริบ History default off, retention เมื่อเปิดเริ่มต้น 7 วัน/10,000 records; logs แยกตาม TRD

## 5.5 Transactions และ failure policy

- สร้าง profile + region + overlay ใน transaction เดียว; selected model nullable เพื่อให้ profile อยู่ได้แม้ยังไม่มี weights
- ก่อนลบ artifact ตรวจว่าไม่ loaded, ตั้ง profile.model_artifact_id เป็น NULL ผ่าน FK; delete row แล้วค่อย garbage-collect file ที่ไม่มี reference; file removal fail แสดง cleanup pending ไม่ย้อนสร้าง row ผิด
- Model import: `.partial` → validate/hash → atomic rename → DB transaction insert; crash ก่อน insert เหลือ orphan file ให้ scan quarantine; DB ready ต้องตรวจ file hash อีกครั้งหลัง file เปลี่ยน
- Cache write failure เป็น warning ไม่หยุดแปล; profile/settings write failure ไม่แสดงว่าบันทึกสำเร็จ
- ใช้ WAL และ busy_timeout 3000 ms; single writer; ไม่ถือ transaction ค้างระหว่าง model load, capture หรือ inference
- ใช้ SQLite online backup API ก่อน migration; ไม่ copy เฉพาะ app.db ขณะ WAL เปิดอยู่; migration ใน transaction ที่รองรับ และตรวจ integrity/FK หลังอัปเกรด
- DB corrupt: ปิด workers/connections แล้ว quarantine DB/WAL/SHM เป็นชุด; restore verified backup เมื่อผู้ใช้เลือก หรือสร้างใหม่โดยรักษาของเดิมไว้
- Clear cache/history: transaction DELETE, memory purge, checkpoint/truncate WAL เมื่อทำได้; เปิด `secure_delete` ตาม DDL แต่ไม่อ้างลบ forensic บน SSD/backup ได้หมด; UI แสดง backup retention และให้ลบ backup ที่แอปสร้างด้วย

## 5.6 ตัวอย่าง local service operations

`create_profile(ProfileDraft) -> ProfileId`, `save_roi(ProfileId, NormalizedRect)`, `set_model(ProfileId, VerifiedArtifactId)`, `upsert_glossary(ProfileId, Entry) -> Revision`, `lookup_cache(CacheIdentity)`, `purge_private_data(PurgeOptions)`, `record_benchmark(BenchmarkReport)`; return typed errors ไม่เปิด SQL หรือ arbitrary file path จาก UI

## 5.7 Optional backend ในอนาคต

แยก milestone ใหม่หลัง MVP ไม่ติดตั้ง code ที่ติดต่อ backend โดย default; อาจเพิ่ม accounts/devices, encrypted profile sync, model catalog และ opt-in aggregate diagnostics ไม่ sync screenshots/OCR/history โดยอัตโนมัติ

หากทำ sync ให้ใช้ UUID, server revision + explicit conflict copy (ไม่ last-write-wins เงียบ ๆ), tombstone สำหรับ delete, schema-version negotiation, TLS/auth และ consent แยก; model weights ไม่ upload/rehost จนผ่าน distribution rights; translation local ใช้ต่อได้เมื่อ server ล่ม ไม่มี API endpoint ที่จำเป็นต่อ offline MVP


---

# 6. Implementation Plan

## 6.1 วิธีใช้แผน

แต่ละ phase มี deliverable และ exit gate ที่ตรวจได้ เวลาประมาณสำหรับผู้พัฒนา desktop/native 1 คนเป็น planning estimate ไม่ใช่กำหนดส่ง: รวมราว 9–14 สัปดาห์ ไม่รวมการแก้ runtime upstream, certificate procurement หรือการขอสิทธิ์โมเดล เริ่มจาก feasibility ก่อนสร้างหน้าจอครบเพื่อลดการลงทุนกับโมเดลที่ไม่ผ่าน

Critical path: official assets/license → native capture/OCR/overlay spike + runtime spike → benchmark selection → integrated pipeline → hardening → release ไม่มี phase ใดแทนผลทดสอบจริงด้วยขนาด parameter

## 6.2 Phase 0 — Scope lock และ asset audit (2–4 วัน)

- เก็บ CPU SKU/core count, Windows build, RAM/storage, driver, monitor DPI/HDR และชื่อเกม 2 เกมที่ผู้ใช้จะเล่น; ยืนยัน default EN→TH, borderless 1080p
- ทำ artifact manifests สำหรับ candidate ทั้ง 4: repo ID, immutable revision, filename/hash, tokenizer/template/license hash, conversion recipe/runtime build; ช่องที่ยังไม่ทราบต้องสถานะ pending ไม่ใส่ hash สมมติ
- อ่านเงื่อนไข model/runtime/Slint/font ที่ exact revision; HY-MT1.5 มี territory restrictions ต้องแยกจาก Apache-2.0 ของ Hy-MT2; pack ที่ review ไม่ผ่านห้าม bundle
- ทำ authored/license-cleared benchmark corpus และ Windows fixture app ที่แสดงข้อความตามเวลา; ไม่เอาเกมทั้งชุดไปแจกใน repository

Exit: `ADR-001 Baseline`, `model-manifests/`, `THIRD-PARTY-NOTICES`, corpus manifest และ unresolved risk list พร้อม owner; ยังไม่เลือก default engine

## 6.3 Phase 1 — Feasibility spikes (1–2 สัปดาห์)

งาน `P1-Capture`: Rust WGC picker, one ROI crop, D3D11 readback, native OCR English, frame-pool resize/device lost; ตรวจว่า unpackaged/installer distribution ที่เลือกเรียก OCR ได้จริงบน clean Windows VM หากติด package identity ให้กำหนด packaging ใหม่ก่อนเดินต่อ ไม่สรุปว่าตัวอย่าง UWP ใช้ได้กับ Win32 ทุกแบบ

งาน `P1-Overlay`: external HWND + DirectWrite ภาษาไทย, no activation, click-through/edit, multi-monitor DPI, window capture exclusion และ display capture feedback test

งาน `P1-Engine`: worker protocol skeleton, Hy-MT2 official Q4_K_M + pinned llama.cpp CPU และ M2M100 converted INT8 + CTranslate2 CPU; smoke-test tokenization, target language, output extraction/cancel/timeout; Python/Transformers ใช้เฉพาะ conversion/reference harness ไม่เป็น dependency ของ installer

งาน `P1-Compare`: HY-MT1.5 และ TranslateGemma ใช้ reference harness เพื่อ quality comparison ก่อน; native worker adapter ทำเมื่อ license/format/template/Thai support ผ่านและมีเหตุผลจากข้อมูล หาก conversion ไม่พร้อมให้บันทึก unsupported ไม่แปลงโมเดลแบบคาดเดา

Exit: `AT-02` แบบ prototype แยกส่วน, native packaging proof, compatibility report ของทุก candidate และ benchmark เบื้องต้น CPU 1/2/4 threads; ถ้า WGC/OCR/overlay ใช้ไม่ได้ใน distribution เป้าหมายต้องแก้ก่อนทำ polished UI

## 6.4 Phase 2 — Model selection gate (1–2 สัปดาห์)

ทำ benchmark ตาม protocol ด้านล่าง เลือก model+artifact+runtime+thread setting หนึ่งชุดเป็น Eco default ที่ผ่าน `G-02/G-03/G-04/G-05/G-06`; เปรียบเทียบ Pareto quality/latency/game impact แทนคะแนนรวมที่ซ่อน trade-off

M2M100 เป็น small-model baseline, Hy-MT2 เป็น 1.8B baseline; ไม่มีข้อสรุปว่าเล็กกว่าเร็วกว่า/ไทยดีกว่าเสมอ TranslateGemma ไม่ถูกตั้งเป็น quality mode จนได้ผลจริง และไม่บังคับทำ adapters ครบทุก candidate หากไม่ผ่าน spike

Exit: `ADR-002 ModelSelection`, raw CSV/JSON, environment metadata, quality review sheet, notices/license decision, fallback choice และข้อจำกัด; หากไม่มีชุดผ่านให้หยุด real-time release แล้วระบุ manual preview plan

## 6.5 Phase 3 — Local core และ integrated pipeline (2–3 สัปดาห์)

- สร้าง typed `SessionController`, bounded channels, generation validation ทั้ง controller/overlay, latest-wins, cancellation watchdog และ resource ownership ตาม TRD
- สร้าง schema migration/repositories, profile/ROI/overlay transaction, semantic cache, exact glossary, privacy settings, retention/clear และ model import atomic flow
- เชื่อม WGC→OCR→stability→cache→worker→overlay ด้วย timing spans ที่ไม่ log raw content
- Implement error taxonomy + recovery, Start/Pause/Stop/Snapshot, active-window gating และ shutdown cleanup

Exit: `AT-03/AT-04/AT-06/AT-07` ผ่านใน automated fixture; integration เริ่มใช้งานได้โดยไม่พึ่ง mock engine; DB schema tests ผ่าน

## 6.6 Phase 4 — Slint UI และ usability (1–2 สัปดาห์)

- สร้าง Session, Profiles, Models, Glossary, Settings/About ตาม Design Brief; UI ไม่ block ตอน load/inference และแสดง real status
- Onboarding offline readiness, license viewer/import, OCR preview, Thai typography, hotkeys, edit overlay และ deletion controls
- ทดสอบ keyboard-only, Narrator smoke test, DPI/Thai long text/error states; เก็บภาพ reference ของแต่ละ state เพื่อ review

Exit: `AT-01/AT-05/AT-09` ผ่าน; ผู้ทดสอบใหม่ทำ first successful translation โดยอ่าน onboarding ได้โดยไม่มี developer ช่วย; accessibility ที่ยังไม่รองรับต้องระบุชัดใน release notes

## 6.7 Phase 5 — Hardening และ release candidate (2–3 สัปดาห์)

- Soak, failure injection, RAM/VRAM/game FPS benchmark ซ้ำกับ release build; ไม่ใช้ debug build ตัดสิน gate
- NSIS installer per-user หรือ packaging ที่ native spike พิสูจน์แล้ว, install/upgrade/uninstall บน clean supported OS; no admin runtime; จัดการ bundled VC runtime ตามเงื่อนไข distribution
- Code signing เมื่อมี certificate, hash releases, SBOM, third-party notices, model pack manifests, offline install guide, known game compatibility notes และ privacy policy ภาษาอ่านง่าย
- CI Windows: fmt/clippy/test, schema migration, worker protocol, release build/artifact hash และ notices check; hardware game benchmark เป็น manual release evidence ไม่อ้างว่า CI VM พิสูจน์ GTX1650 ได้

Exit: `AT-01` ถึง `AT-10` และ `G-01` ถึง `G-07` มี evidence ครบ ไม่มี blocker crash/data loss/stale translation; tag release พร้อม model/runtime matrix; signing ที่ยังไม่มีต้องระบุใน distribution notes ไม่อ้าง signed

## 6.8 Benchmark protocol ที่ทำซ้ำได้

### Dataset และ quality

สร้าง 300 authored EN game-like snippets: dialogue 120, quest/objective 60, menu/item/stat 60, idiom/negation/names/numbers 60; ความยาวกลุ่ม ≤40, 41–120, 121–300 Unicode characters กระจายทุกประเภท ใช้ 100 รายการ dev tuning และ freeze 200 รายการ holdout ก่อนเลือกโมเดล ห้ามปรับ prompt บน holdout แล้วเรียก independent test

Clean-text benchmark แยก translation ออกจาก OCR; rendered subset 100 ข้อความสำหรับ OCR CER ที่ 1080p, font sizes 18/24/32 px, high contrast และ controlled background; stylized/vertical/low contrast เป็น stress set แยก ไม่ปนกับ supported gate

Reviewer ที่อ่านอังกฤษ/ไทยได้ 2 คน blind model identity ให้ adequacy 1–5 และ critical error; score 1=ความหมายผิด/ใช้ไม่ได้, 3=พอเข้าใจแต่ตกหล่น, 5=ถูกครบและอ่านเป็นธรรมชาติ; adjudicate critical disagreement และรายงานคะแนนแยก category อย่าใช้ COMET/BLEU ตัวเดียวตัดสินภาษาเกม หากใช้ metric ให้ระบุ model/license/version ของ evaluator

### Timing และ resources

- Record CPU SKU, clocks/power plan/thermal, physical cores, Windows build, driver, game settings/resolution/FPS cap, app commit, exact model/runtime/quantization/template/decoder/threads; warm-up 10 snippets แยกจาก measured samples
- วัด cold load 5 รอบหลัง unload และ warmed translation 3 passes ของ 200 holdout snippets; รายงาน p50/p95/max/errors แยก length bucket และ cache hit/miss ไม่รวมค่า cache hit ไปทำให้ inference ดูเร็ว
- End-to-end fixture มี monotonic timestamp ตอนข้อความแสดงครบ `t0` และ overlay present `t1`; `t1-t0` รวม sampling + stability + queue + OCR + inference + present; stage times อาจ overlap จึงห้ามบวกโดยไม่ดู spans
- Cache-hit latency gate วัดจาก stable OCR accepted ถึง present แยกจาก end-to-end ตั้งแต่ t0; record `cache_path_ms` ใน report metadata/sample export และรายงานทั้งสองช่วง เพื่อไม่ตั้งเป้าเร็วกว่า sampling interval โดยไม่ตั้งใจ
- รายงาน first-token latency ได้เป็นข้อมูลเสริม แต่ gate ใช้ final displayed translation; output incomplete/truncated นับ failure ไม่ตัดออกจาก sample
- Resource sampler ≥5 Hz: aggregate private bytes parent+worker, CPU normalized ต่อทั้งเครื่อง, GPU dedicated/shared เมื่อเครื่องมือแยกได้; ระบุ limitation หาก accounting ทำไม่ได้ ไม่เอาขนาด weights แทน runtime memory
- เครื่องเดียวกันสลับ baseline/app-run 3 คู่ต่อเกมอย่างน้อย 2 เกม, scene/route deterministic 10 นาทีต่อ run; baseline มีเครื่องมือวัดเหมือนกัน, warm-up ก่อนเก็บ; median FPS drop = (baseline-app)/baseline×100 และ p95 frame-time increase = (app-baseline)/baseline×100
- Soak active 60 นาที: text changes, cache cycling, resize/Alt-Tab/pause/resume/model unload; บันทึก crash, queue depth และ stale_result_rejected/presented counters
- ทุก unsupported/timeout/error เก็บในผล ไม่ silently exclude; noisy runs มีเหตุผลและเก็บ raw ของเดิมไว้

### Gate decision

รายงานแยก clean translation, OCR และ integrated UX; ผ่าน G-05 แต่ OCR ไม่ผ่านยังไม่ถือ integrated success ใช้ G-02/G-03/G-04 บน final default config ไม่เอาความเร็วจาก 4 threads กับ FPS จาก 1 thread มารวมเป็นผลเดียว

หาก gate fail: ลด threads/ROI/input cap หรือ sampling แล้ววัดใหม่พร้อม version ของ config; sampling ช้าลงอาจทำให้ latency แย่ขึ้นจึงต้องทดสอบทั้งชุด ห้ามเสนอ GPU offload เป็นคำตอบอัตโนมัติสำหรับ VRAM 4GB

## 6.9 โครงสร้าง repository

```text
apps/desktop/             Slint UI + app entry
crates/domain/            types, commands, state machine
crates/session/           orchestration, generation, deadlines
crates/capture-windows/   WGC, ROI, CoordinateMapper
crates/ocr-windows/       native OCR adapter
crates/overlay-windows/   HWND, D2D/DirectWrite, hit-test
crates/translation/       engine contract, cache identity
crates/storage/           SQLite repositories/migrations
workers/inference/        named-pipe host + runtime adapters
native/llama-adapter/     pinned C API bridge
native/ct2-adapter/       pinned C++ bridge
ui/                      .slint components/tokens
model-manifests/          metadata only, no unreviewed weights
tools/benchmark/          corpus runner/review templates
tests/fixtures/          authored text + fixture app
installer/               package scripts/notices
docs/adr/                decisions and evidence
```

C++/FFI boundaries ใช้ opaque handles, explicit free functions และ error codes; อย่าให้ C++ exceptions ข้าม C ABI; Rust owning wrappers ทดสอบ destroy/load/unload/error path

## 6.10 Test traceability และ completion checklist

- `FR-01/FR-07 → AT-01/AT-06/AT-10`: offline assets, invalid manifests, notices และ install matrix
- `FR-02/FR-03/FR-04 → AT-02/AT-04 → G-06`: normalized ROI, OCR languages, target lifecycle/DPI
- `FR-05 → AT-03/AT-06/AT-08 → G-02/G-07`: burst A/B/C, delayed worker, timeout, pause races และ soak
- `FR-06 → AT-05/AT-09`: focus, mouse routing, Thai shaping, scaling และ edit recovery
- `FR-08/FR-09 → AT-07`: cache version invalidation, exact glossary revision, TTL/LRU/disabled storage และ purge
- `NFR-01/02 → AT-01/AT-07 → G-01`: network blocked/full flow, no screenshot files, content-free logs และ history opt-in
- `NFR-03/04/05/06 → AT-06/AT-10`: corrupted DB, disk full, backup migration, hotkey conflict และ packaging
- `AT-08 → G-03/G-04/G-07`: raw resource/FPS/soak reports พร้อม hardware/config เดียวกัน

Meaningful automated tests: state machine/race simulation, canonical cache key mutations ทุก field, SQLite constraints/FK/migration rollback, malformed IPC length/version, import path traversal/hash mismatch และ FFI lifecycle; native capture/overlay/OCR/เกมต้องมี Windows integration/manual evidence เพิ่มเติม

## 6.11 หลัง MVP

เพิ่มภาษา JA/ZH/KO ทีละคู่เมื่อ native OCR pack และ holdout quality/latency ผ่าน; optional context-aware engine ต้องเพิ่ม context fingerprint, reset policy และ privacy retention; GPU offload ต้องทดสอบ VRAM/FPS ใหม่; multiple ROI และ cloud/profile sync ต้องมี PRD ใหม่ ไม่มีการเปิด server/network เพื่อเตรียมอนาคตโดยไม่จำเป็น


---

# Sources, Verification and Assumptions

ตรวจแหล่งทางการวันที่ 6 ธันวาคม 2026 ลิงก์ main/model cards เปลี่ยนได้; ยังไม่ได้ดาวน์โหลด weights หรือ freeze commit ในงานจัดทำเอกสารนี้ ขั้นตอน Phase 0 ต้อง pin revision/hash/license text ก่อน build หรือแจก

## S1 — Hy-MT2 1.8B

[Tencent model card](https://huggingface.co/tencent/Hy-MT2-1.8B) ระบุ Apache-2.0 และมี Thai (`th`) ใน supported languages [Official GGUF](https://huggingface.co/tencent/Hy-MT2-1.8B-GGUF) มีตัวอย่าง llama.cpp และ Q4_K_M รวมคำแนะนำ Windows

จึงยืนยัน candidate identity, Thai language listing, license label และ official GGUF path ได้ ยังไม่ยืนยัน exact binary compatibility, artifact size, RAM/VRAM, คุณภาพไทยหรือ latency บน i5 10th gen/GTX1650 ต้องทดสอบตาม gate ไม่คัดลอกคะแนนผู้ผลิตมาเป็นผลเกม

## S2 — HY-MT1.5 1.8B

[Tencent model card](https://huggingface.co/tencent/HY-MT1.5-1.8B) ระบุรุ่น 1.8B, Thai และ translation prompt examples แต่หน้า card ที่ตรวจไม่แสดง license label แบบ Hy-MT2 จึงตรวจ [official repository License.txt](https://github.com/Tencent-Hunyuan/HY-MT/blob/main/License.txt) เพิ่ม พบ Tencent HY Community License ที่ระบุ HY-MT1.5 โดยตรง และจำกัด Territory โดยไม่ครอบคลุม EU, UK และ South Korea

ห้ามสรุปว่า HY-MT1.5 เป็น Apache-2.0 หรือใช้เชิงพาณิชย์ได้ไร้เงื่อนไข สถานะสำหรับ pack ของโครงการคือ `license review required`; ต้องผูก license snapshot กับ exact artifact, ตรวจเงื่อนไขการใช้/แจกและตลาดเป้าหมายก่อนอนุมัติ ข้อจำกัดนี้ไม่ถูกยกไปเหมารวม Hy-MT2

## S3 — M2M100 418M

[Meta model card](https://huggingface.co/facebook/m2m100_418M) ระบุ MIT, Thai (`th`), tokenizer และการบังคับ target language token เป็น encoder-decoder ไม่ใช่ causal LLM [OpenNMT CTranslate2](https://github.com/OpenNMT/CTranslate2) ระบุ M2M-100 ใน supported models; [conversion guide](https://github.com/OpenNMT/CTranslate2/blob/master/docs/guides/transformers.md) และ [quantization documentation](https://github.com/OpenNMT/CTranslate2/blob/master/docs/quantization.md) เป็นฐานของ INT8 spike

การรองรับ upstream ไม่ใช่หลักฐานว่า Rust bridge/Windows package ที่จะสร้างทำงานแล้ว ต้องเทียบ output กับ reference implementation และตรวจ supported compute types จริง; ไม่อ้างว่าเร็วที่สุดจากจำนวน parameters

## S4 — TranslateGemma 4B

[Google model card](https://huggingface.co/google/translategemma-4b-it) ระบุ Gemma license, text/image translation, 55 ภาษา, specific chat template และการยอมรับเงื่อนไขก่อนเข้าถึงไฟล์ [Gemma Terms](https://ai.google.dev/gemma/terms) เป็นเงื่อนไขแยกจาก Apache/MIT

Verified: checkpoint มีจริงและต้องใช้ template เฉพาะ ยังไม่ freeze supported language-code list ของ exact tokenizer/template สำหรับ EN→TH ในงานนี้ ให้ Phase 1 ทดสอบ `source_lang_code=en`, `target_lang_code=th` และ tokenizer template validation ก่อนประกาศรองรับ Thai ไม่อนุมานจากจำนวน 55 ภาษา และไม่อนุมานว่า GGUF text-only conversion ใดก็ใช้ได้

## S5 — Windows capture / OCR / overlay

- [Microsoft screen capture](https://learn.microsoft.com/en-us/windows/uwp/audio-video-camera/screen-capture): WGC จับ display/window และตรวจ capability ผ่าน IsSupported; surface/แอปเป้าหมายอาจจำกัดการจับได้
- [Microsoft OcrEngine](https://learn.microsoft.com/en-us/uwp/api/windows.media.ocr.ocrengine): ตรวจ installed recognizer languages และ maximum image dimensions; จึงไม่ถือว่าลง Windows แล้ว OCR ทุกภาษาพร้อมเสมอ
- [Microsoft SetWindowDisplayAffinity](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setwindowdisplayaffinity): `WDA_EXCLUDEFROMCAPTURE` รองรับตั้งแต่ Windows 10 version 2004 และมีข้อจำกัด ไม่ใช่การป้องกัน capture ที่รับประกันทุกกรณี

Choice เรื่อง Windows 10 22H2/11, sampling, queue และ ROI เป็นข้อกำหนดของโครงการ ไม่ใช่ claim จาก Microsoft; packaging ของ native OCR และการจับ overlay ต้องมี feasibility spike

## S6 — Slint distribution

[Slint LICENSE.md](https://github.com/slint-ui/slint/blob/master/LICENSE.md) และ [Terms](https://www.slint.dev/terms-and-conditions) แสดงทางเลือก license รวม GPL, royalty-free และ commercial; royalty-free มีข้อกำหนด disclosure ตามเงื่อนไขที่ตรวจ ห้ามตั้งสมมติฐานว่า proprietary desktop ต้องซื้อเสมอหรือไม่มีข้อผูกพันเลย ต้องเลือก license ของ pinned version และรวม notices/About ที่จำเป็น

## สมมติฐานที่ใช้เดินงานได้

- `A-01` ผู้ใช้ต้องการ EN→TH เป็น release baseline; ภาษาอื่นยังไม่ committed
- `A-02` game subtitles แนวนอนและ ROI ค่อนข้างคงที่ เหมาะกับ capture/OCR; ไม่รับรอง stylized/vertical text
- `A-03` ใช้ borderless/windowed และจอ 1080p เป็น baseline; DPI/multi-monitor เป็น compatibility tests
- `A-04` ต้องเตรียม model/OCR assets ก่อน offline session; ดาวน์โหลดไม่เป็นส่วนจำเป็นของ core
- `A-05` RAM 24GB ไม่เท่ากับ RAM ว่าง 24GB; actual CPU SKU, OS และเกมอาจทำให้ gates ไม่ผ่าน
- `A-06` ไม่มี live benchmark ในงานนี้; default model, weights hash/runtime versions และ commercial distribution approval ยังเป็น Phase 0–2 decisions
- `A-07` CPU-first ยังต้องวัด CPU contention; parameter count/file size ไม่ใช้ประมาณ performance แบบรับประกัน
- `A-08` external capture/overlay ลดความจำเป็นต้องแตะ process เกม แต่ไม่ยืนยันว่า anti-cheat หรือกฎเกมอนุญาต ต้องตรวจเกมเป้าหมายก่อน test

## สิ่งที่ต้องเก็บก่อนลงมือพัฒนา

CPU SKU/cores, Windows build, SSD free space, monitor/DPI/HDR, เกม 2 เกมและ display modes, สิทธิ์ใช้ fixture data และตลาด distribution เป้าหมาย ข้อมูลเหล่านี้ไม่ขวางการเริ่ม Phase 0/native spike แต่ขวางการรับรอง performance และ release compatibility

## การแก้ข้อมูลจากบทสนทนาเดิม

สเปกนี้ไม่รับช่วงข้ออ้างว่า M2M100 เร็วมาก, Hy-MT2 ใช้ RAM ต่ำกว่า 3GB หรือทุกโมเดลแปลใน 1 วินาทีบนเครื่องนี้ เพราะไม่มีผลวัดจริง และไม่ใช้ข้อความ “ใช้เชิงพาณิชย์ได้” โดยละเงื่อนไขของ HY-MT1.5/Gemma/Slint หลักฐานจากผู้ผลิตเป็นจุดเริ่มต้นของการทดลอง ไม่ใช่ acceptance evidence ของผลิตภัณฑ์
