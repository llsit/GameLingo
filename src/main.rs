mod resident;

use resident::ResidentModel;
use base64::{engine::general_purpose::STANDARD, Engine};
use std::{
    io::{BufRead, BufReader, Write},
    os::windows::process::CommandExt,
    path::{Path, PathBuf},
    process::{Child, Command, Stdio},
    sync::{atomic::{AtomicBool, AtomicU64, Ordering}, Arc},
    thread,
    time::{Duration, Instant},
};

slint::include_modules!();

const NO_WINDOW: u32 = 0x08000000;
type AppResult<T> = Result<T, Box<dyn std::error::Error + Send + Sync>>;

fn project_dir() -> PathBuf {
    std::env::var_os("GAMELINGO_DIR").map(PathBuf::from)
        .or_else(|| std::env::current_exe().ok().and_then(|exe| {
            exe.ancestors().skip(1).find(|dir| dir.join("scripts/session.ps1").is_file())
                .map(Path::to_path_buf)
        }))
        .unwrap_or_else(|| PathBuf::from(env!("CARGO_MANIFEST_DIR")))
}

struct Helper(Child);

impl Drop for Helper {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

fn helper_command(root: &Path) -> AppResult<Command> {
    let windows = std::env::var_os("SystemRoot").ok_or("SystemRoot is missing")?;
    let powershell = PathBuf::from(windows).join("System32/WindowsPowerShell/v1.0/powershell.exe");
    let mut command = Command::new(powershell);
    command.args(["-NoProfile", "-NonInteractive", "-STA", "-ExecutionPolicy", "Bypass", "-File"])
        .arg(root.join("scripts/session.ps1")).creation_flags(NO_WINDOW);
    Ok(command)
}

fn smoke_translate(image: Option<PathBuf>) -> AppResult<()> {
    let root = project_dir();
    let stop = AtomicBool::new(false);
    let mut model = ResidentModel::start(&root)?;
    let mut ocr = helper_command(&root)?;
    match image {
        Some(path) => { ocr.arg("-TestImage").arg(path); }
        None => { ocr.arg("-SmokeTest"); }
    }
    let result = ocr.output()?;
    let output = String::from_utf8(result.stdout)?;
    let (kind, encoded) = output.trim().split_once(' ').ok_or("Invalid OCR smoke-test response")?;
    let text = String::from_utf8(STANDARD.decode(encoded)?)?;
    if kind != "OK" || !result.status.success() {
        return Err(text.into());
    }
    let load = model.wait_ready(&stop)?;
    println!("model_pid={} ready_ms={}", model.pid(), load.as_millis());
    for source in [text.as_str(), "I know who you are."] {
        let started = Instant::now();
        let mut first = None;
        let translated = model.translate(source, &stop, || false, |_| {
            first.get_or_insert_with(|| started.elapsed().as_millis());
            Ok(())
        })?;
        println!("first_thai_ms={}", first.unwrap_or_default());
        println!("model_pid={} request_ms={} {}", model.pid(), started.elapsed().as_millis(), translated);
    }
    Ok(())
}

fn session(root: PathBuf, stop: &AtomicBool) -> AppResult<()> {
    let mut model = ResidentModel::start(&root)?;
    let mut helper = Helper(helper_command(&root)?
        .arg("-AppVersion").arg(env!("CARGO_PKG_VERSION"))
        .stdin(Stdio::piped()).stdout(Stdio::piped()).spawn()?);
    let mut input = helper.0.stdin.take().unwrap();
    let output = helper.0.stdout.take().unwrap();
    let (send, receive) = std::sync::mpsc::sync_channel(8);
    let generation = Arc::new(AtomicU64::new(0));
    let reader_generation = generation.clone();
    thread::spawn(move || {
        for line in BufReader::new(output).lines() {
            if line.as_ref().is_ok_and(|line| line == "CANCEL") {
                reader_generation.fetch_add(1, Ordering::AcqRel);
                continue;
            }
            if send.send((reader_generation.load(Ordering::Acquire), line)).is_err() { break; }
        }
        reader_generation.fetch_add(1, Ordering::AcqRel);
    });
    while !stop.load(Ordering::Relaxed) {
        use std::sync::mpsc::RecvTimeoutError::*;
        let (request_generation, line) = match receive.recv_timeout(Duration::from_millis(80)) {
            Ok((id, line)) => (id, line?),
            Err(Timeout) => continue,
            Err(Disconnected) => break,
        };
        let Some((kind, payload)) = line.split_once(' ') else { continue };
        let text = String::from_utf8(STANDARD.decode(payload)?)?;
        if kind == "ERROR" { return Err(text.into()); }
        if kind == "TEXT" {
            model.wait_ready(stop)?;
            let cancelled = || generation.load(Ordering::Acquire) != request_generation;
            let result = if cancelled() { Err("Subtitle superseded".into()) } else {
                model.translate(&text, stop, cancelled, |partial| {
                writeln!(input, "PART {}", STANDARD.encode(partial))?;
                input.flush()?;
                Ok(())
                })
            };
            let reply = if cancelled() {
                format!("CANCELLED {}", STANDARD.encode("Subtitle superseded"))
            } else {
                match result {
                Ok(result) => format!("OK {}", STANDARD.encode(result)),
                Err(error) => format!("SKIP {}", STANDARD.encode(error.to_string())),
                }
            };
            if stop.load(Ordering::Relaxed) { break; }
            writeln!(input, "{reply}")?;
            input.flush()?;
        }
    }
    Ok(())
}

fn smoke_cancel() -> AppResult<()> {
    let stop = AtomicBool::new(false);
    let cancel = AtomicBool::new(false);
    let mut model = ResidentModel::start(&project_dir())?;
    model.wait_ready(&stop)?;
    let result = model.translate("The convoy is heading toward the bridge. Tell everyone to stay clear.", &stop,
        || cancel.load(Ordering::Relaxed), |_| {
            cancel.store(true, Ordering::Relaxed);
            Ok(())
        });
    if result.as_ref().err().map(ToString::to_string).as_deref() != Some("Subtitle superseded") {
        return Err("Cancellation did not stop the first request".into());
    }
    println!("model_pid={} first_request_cancelled=true", model.pid());
    let next = model.translate("I know who you are.", &stop, || false, |_| Ok(()))?;
    println!("model_pid={} next={next}", model.pid());
    Ok(())
}

fn main() -> Result<(), slint::PlatformError> {
    if std::env::args().nth(1).as_deref() == Some("--version") {
        println!("GameLingo {}", env!("CARGO_PKG_VERSION"));
        return Ok(());
    }
    let mode = std::env::args().nth(1);
    if mode.as_deref() == Some("--smoke-cancel") {
        if let Err(error) = smoke_cancel() { eprintln!("{error}"); std::process::exit(1); }
        return Ok(());
    }
    if matches!(mode.as_deref(), Some("--smoke-translate" | "--smoke-image")) {
        let image = if mode.as_deref() == Some("--smoke-image") {
            Some(PathBuf::from(std::env::args_os().nth(2).unwrap_or_default()))
        } else { None };
        match smoke_translate(image) {
            Ok(()) => {},
            Err(error) => { eprintln!("{error}"); std::process::exit(1); }
        }
        return Ok(());
    }
    let window = MainWindow::new()?;
    let stop = Arc::new(AtomicBool::new(false));
    let stop_button = stop.clone();
    window.on_stop(move || stop_button.store(true, Ordering::Relaxed));
    let weak = window.as_weak();
    let stop_start = stop.clone();
    let worker = std::rc::Rc::new(std::cell::RefCell::new(None::<thread::JoinHandle<()>>));
    let slot = worker.clone();
    window.on_start(move || {
        let Some(ui) = weak.upgrade() else { return };
        if ui.get_running() { return; }
        if let Some(previous) = slot.borrow_mut().take() { let _ = previous.join(); }
        let root = project_dir();
        ui.set_running(true);
        ui.set_status("เลือกหน้าต่างเกมเพื่อเริ่มตรวจหาซับอัตโนมัติ".into());
        stop_start.store(false, Ordering::Relaxed);
        let stop = stop_start.clone();
        let update = weak.clone();
        *slot.borrow_mut() = Some(thread::spawn(move || {
            let status = match session(root, &stop) {
                Ok(()) => "หยุดการแปลแล้ว".to_owned(),
                Err(error) => error.to_string(),
            };
            let _ = update.upgrade_in_event_loop(move |ui| {
                ui.set_running(false);
                ui.set_status(status.into());
            });
        }));
    });
    let result = window.run();
    stop.store(true, Ordering::Relaxed);
    if let Some(handle) = worker.borrow_mut().take() { let _ = handle.join(); }
    result
}
