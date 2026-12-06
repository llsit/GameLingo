"""Run the same Windows session when a Slint executable is unavailable."""

from pathlib import Path
import base64
import os
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
MODEL = ROOT / "models" / "hy-mt2.gguf"
RUNTIME = ROOT / "runtime" / "llama-completion.exe"
POWERSHELL = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
SESSION = ROOT / "scripts" / "session.ps1"


def translate(source):
    prompt = (
        "Translate the following text into Thai. "
        f"Output only the translated text without any explanation:\n{source}"
    )
    result = subprocess.run(
        [RUNTIME, "-m", MODEL, "--jinja", "-cnv", "-st", "-ngl", "0", "-t", "2",
         "-c", "1024", "-n", "192", "--no-display-prompt", "--simple-io",
         "--no-warmup", "-p", prompt],
        stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        encoding="utf-8", creationflags=subprocess.CREATE_NO_WINDOW, timeout=45, check=True,
    )
    lines = result.stdout.split("[end of text]", 1)[0].splitlines()
    answer = "\n".join(line.strip() for line in lines
                       if any("\u0e01" <= letter <= "\u0e5b" for letter in line))
    if not answer:
        raise ValueError("Hy-MT2 produced no Thai text.")
    return answer


def run(smoke):
    if not (MODEL.is_file() and RUNTIME.is_file()):
        raise FileNotFoundError("Prepare models/hy-mt2.gguf and runtime/llama-completion.exe.")
    command = [POWERSHELL, "-NoProfile", "-NonInteractive", "-STA",
               "-ExecutionPolicy", "Bypass", "-File", SESSION]
    if smoke:
        command.append("-SmokeTest")
    helper = subprocess.Popen(
        command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
        encoding="ascii", creationflags=subprocess.CREATE_NO_WINDOW,
    )
    try:
        for line in helper.stdout:
            kind, encoded = line.strip().split(" ", 1)
            text = base64.b64decode(encoded).decode("utf-8")
            if kind == "ERROR":
                raise RuntimeError(text)
            if smoke and kind == "OK":
                print(translate(text))
                return
            if kind == "TEXT":
                try:
                    result, status = translate(text), "OK"
                except (subprocess.SubprocessError, OSError, ValueError) as error:
                    result, status = str(error), "FAIL"
                payload = base64.b64encode(result.encode("utf-8")).decode("ascii")
                helper.stdin.write(f"{status} {payload}\n")
                helper.stdin.flush()
        if smoke or helper.wait():
            raise RuntimeError("Windows OCR session ended unexpectedly.")
    finally:
        if helper.poll() is None:
            helper.kill()
        helper.wait()
        helper.stdin.close()
        helper.stdout.close()


if __name__ == "__main__":
    try:
        run("--smoke-translate" in sys.argv[1:])
    except KeyboardInterrupt:
        pass
    except (RuntimeError, OSError, ValueError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
