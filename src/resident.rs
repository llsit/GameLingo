use crate::{AppResult, Helper, NO_WINDOW};
use serde_json::{json, Value};
use std::{
    io::{BufRead, BufReader, Read, Write},
    net::TcpListener,
    os::windows::process::CommandExt,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::atomic::{AtomicBool, Ordering},
    sync::mpsc,
    thread,
    time::{Duration, Instant},
};

#[link(name = "bcrypt")]
unsafe extern "system" {
    fn BCryptGenRandom(handle: usize, buffer: *mut u8, size: u32, flags: u32) -> i32;
}

pub struct ResidentModel {
    process: Helper,
    curl: PathBuf,
    port: u16,
    key: String,
    started: Instant,
    ready: bool,
}

impl ResidentModel {
    pub fn start(root: &Path) -> AppResult<Self> {
        let server = root.join("runtime/llama-server.exe");
        let model = root.join("models/hy-mt2.gguf");
        if !server.is_file() || !model.is_file() {
            return Err("Missing runtime/llama-server.exe or models/hy-mt2.gguf".into());
        }
        let curl = PathBuf::from(std::env::var_os("SystemRoot").ok_or("SystemRoot is missing")?)
            .join("System32/curl.exe");
        if !curl.is_file() { return Err("Windows curl.exe is missing".into()); }
        let socket = TcpListener::bind(("127.0.0.1", 0))?;
        let port = socket.local_addr()?.port();
        let mut bytes = [0_u8; 24];
        // The buffer is valid for its full length; flag 2 uses the OS RNG with no provider handle.
        let status = unsafe { BCryptGenRandom(0, bytes.as_mut_ptr(), bytes.len() as u32, 2) };
        if status < 0 { return Err("Could not generate local inference credentials".into()); }
        let key: String = bytes.iter().map(|byte| format!("{byte:02x}")).collect();

        drop(socket);
        // A busy game starves a normal-priority server: one GTA V line took ~19 s at Normal, ~5 s here.
        const ABOVE_NORMAL_PRIORITY: u32 = 0x00008000;
        let process = Helper(Command::new(server)
            .arg("-m").arg(model)
            .args(["--host", "127.0.0.1", "--port"]).arg(port.to_string())
            .arg("--api-key").arg(&key)
            .args(["--offline", "--no-webui", "--jinja", "--parallel", "1", "-ngl", "0", "-t", "2", "-tb", "2", "-c", "1024"])
            .creation_flags(NO_WINDOW | ABOVE_NORMAL_PRIORITY)
            .stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null())
            .spawn()?);
        Ok(Self { process, curl, port, key, started: Instant::now(), ready: false })
    }

    pub fn pid(&self) -> u32 { self.process.0.id() }

    fn request(&self, path: &str, body: Option<&Value>, seconds: u64, stop: &AtomicBool) -> AppResult<Vec<u8>> {
        let mut command = Command::new(&self.curl);
        command.args(["-q", "--noproxy", "*", "--silent", "--fail", "--max-time"])
            .arg(seconds.to_string())
            .arg("--header").arg(format!("Authorization: Bearer {}", self.key))
            .arg(format!("http://127.0.0.1:{}{path}", self.port))
            .creation_flags(NO_WINDOW)
            .stdout(Stdio::piped()).stderr(Stdio::null());
        if body.is_some() {
            command.args(["--header", "Content-Type: application/json", "--data-binary", "@-"])
                .stdin(Stdio::piped());
        } else { command.stdin(Stdio::null()); }
        let mut request = Helper(command.spawn()?);
        if let Some(body) = body {
            request.0.stdin.take().ok_or("Local request has no stdin")?
                .write_all(&serde_json::to_vec(body)?)?;
        }
        let mut stdout = request.0.stdout.take().ok_or("Local request has no stdout")?;
        let read = thread::spawn(move || {
            let mut output = Vec::new();
            stdout.read_to_end(&mut output).map(|_| output)
        });
        let status = loop {
            if let Some(status) = request.0.try_wait()? { break status; }
            if stop.load(Ordering::Relaxed) {
                drop(request);
                let _ = read.join();
                return Err("Translation cancelled".into());
            }
            thread::sleep(Duration::from_millis(20));
        };
        let output = read.join().map_err(|_| "Could not read local model response")??;
        if !status.success() {
            return Err(format!("Local Hy-MT2 request failed ({status})").into());
        }
        Ok(output)
    }

    pub fn wait_ready(&mut self, stop: &AtomicBool) -> AppResult<Duration> {
        while !self.ready && !stop.load(Ordering::Relaxed) {
            if let Some(status) = self.process.0.try_wait()? {
                return Err(format!("Hy-MT2 server stopped during startup ({status})").into());
            }
            if self.started.elapsed() > Duration::from_secs(120) {
                return Err("Hy-MT2 did not finish loading within 120 seconds".into());
            }
            if self.request("/health", None, 1, stop).is_ok() {
                self.ready = true;
            } else {
                thread::sleep(Duration::from_millis(250));
            }
        }
        if !self.ready { return Err("Model startup cancelled".into()); }
        Ok(self.started.elapsed())
    }

    pub fn translate(
        &mut self, text: &str, stop: &AtomicBool,
        cancelled: impl Fn() -> bool,
        mut partial: impl FnMut(&str) -> AppResult<()>,
    ) -> AppResult<String> {
        self.wait_ready(stop)?;
        let prompt = format!("Translate into Thai. Output only the translation:\n{text}");
        let tokens = (text.chars().count() + 24).clamp(32, 120);
        let body = json!({
            "messages": [{"role": "user", "content": prompt}],
            "stream": true,
            "temperature": 0.0,
            "max_tokens": tokens
        });
        let mut request = Helper(Command::new(&self.curl)
            .args(["-q", "--noproxy", "*", "--silent", "--fail", "--no-buffer",
                   "--max-time", "10", "--header"])
            .arg(format!("Authorization: Bearer {}", self.key))
            .args(["--header", "Content-Type: application/json", "--data-binary", "@-"])
            .arg(format!("http://127.0.0.1:{}/v1/chat/completions", self.port))
            .creation_flags(NO_WINDOW)
            .stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::null()).spawn()?);
        request.0.stdin.take().ok_or("Local request has no stdin")?
            .write_all(&serde_json::to_vec(&body)?)?;
        let output = request.0.stdout.take().ok_or("Local request has no stdout")?;
        let (send, receive) = mpsc::sync_channel(16);
        thread::spawn(move || {
            for line in BufReader::new(output).lines() {
                if send.send(line).is_err() { break; }
            }
        });
        let mut text = String::new();
        let mut sent = None::<Instant>;
        let mut finished = false;
        while !stop.load(Ordering::Relaxed) {
            if cancelled() { return Err("Subtitle superseded".into()); }
            let line = match receive.recv_timeout(Duration::from_millis(40)) {
                Ok(line) => line?,
                Err(mpsc::RecvTimeoutError::Timeout) => continue,
                Err(mpsc::RecvTimeoutError::Disconnected) => break,
            };
            let Some(data) = line.strip_prefix("data: ") else { continue };
            if data == "[DONE]" { break; }
            let event: Value = serde_json::from_str(data)?;
            let choice = &event["choices"][0];
            if let Some(fragment) = choice["delta"]["content"].as_str() {
                text.push_str(fragment);
                if text.chars().filter(|ch| ('\u{0e01}'..='\u{0e5b}').contains(ch)).count() >= 4
                    && sent.is_none_or(|time| time.elapsed() >= Duration::from_millis(250)) {
                    partial(text.trim())?;
                    sent = Some(Instant::now());
                }
            }
            if choice["finish_reason"].as_str() == Some("stop") { finished = true; }
        }
        if !finished {
            return Err("Subtitle request expired before completion".into());
        }
        if !text.chars().any(|ch| ('\u{0e01}'..='\u{0e5b}').contains(&ch)) {
            return Err("Hy-MT2 produced no Thai text".into());
        }
        Ok(text.trim().to_owned())
    }
}
