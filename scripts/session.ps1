param([switch]$SmokeTest, [string]$TestImage, [string]$AppVersion = '0.2.0')
$ErrorActionPreference = 'Stop'
$tracePath = Join-Path ([IO.Path]::GetTempPath()) 'GameLingo-live.log'
function Trace-Stage([string]$Stage, [string]$Detail = '') {
    if ($SmokeTest -or $TestImage) { return }
    try {
        [IO.File]::AppendAllText($tracePath, ('{0:HH:mm:ss.fff} {1} {2}{3}' -f [DateTime]::Now,$Stage,$Detail,[Environment]::NewLine))
    } catch { }
}
function Send-Message([string]$Kind, [string]$Text) {
    $encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Text))
    [Console]::WriteLine("$Kind $encoded")
}

try {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing, System.Runtime.WindowsRuntime
    Add-Type -ReferencedAssemblies System.Windows.Forms,System.Drawing -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Text;
using System.Windows.Forms;
using System.Runtime.InteropServices;
public static class Native {
    static string Plain(string text) {
        var plain = new StringBuilder(text.Length);
        bool gap = false;
        foreach (char ch in text.ToLowerInvariant()) {
            if (!Char.IsLetterOrDigit(ch)) { gap = true; continue; }
            if (gap && plain.Length > 0) plain.Append(' ');
            plain.Append(ch); gap = false;
        }
        return plain.ToString();
    }
    static int Distance(string a, string b) {
        var previous = new int[b.Length + 1];
        var current = new int[b.Length + 1];
        for (int j = 0; j <= b.Length; j++) previous[j] = j;
        for (int i = 1; i <= a.Length; i++) {
            current[0] = i;
            for (int j = 1; j <= b.Length; j++)
                current[j] = Math.Min(Math.Min(current[j-1] + 1, previous[j] + 1), previous[j-1] + (a[i-1] == b[j-1] ? 0 : 1));
            var swap = previous; previous = current; current = swap;
        }
        return previous[b.Length];
    }
    // OCR reads one subtitle differently from frame to frame: one or both lines of a two-line
    // caption, a stray character, or a line partly hidden by the overlay. Treat those as the same.
    public static bool SameSubtitle(string left, string right) {
        if (String.IsNullOrEmpty(left) || String.IsNullOrEmpty(right)) return false;
        if (String.Equals(left, right, StringComparison.OrdinalIgnoreCase)) return true;
        string a = Plain(left), b = Plain(right);
        if (a.Length == 0 || b.Length == 0) return false;
        if (a.Length > b.Length) { string swap = a; a = b; b = swap; }
        if (a == b) return true;
        if (a.Length >= 8 && b.Contains(a)) return true;
        int allowed = Math.Max(1, b.Length / 5);
        if (a.Length >= 10 && b.Length - a.Length <= allowed && Distance(a, b) <= allowed) return true;
        var longWords = new HashSet<string>(b.Split(' '));
        int words = 0, hits = 0;
        foreach (string word in a.Split(' ')) {
            if (word.Length < 2) continue;
            words++;
            if (longWords.Contains(word)) hits++;
        }
        return words >= 3 && hits * 10 >= words * 7;
    }
    public static string Cached(Dictionary<string,string> cache, string text) {
        string value;
        if (String.IsNullOrEmpty(text)) return null;
        if (cache.TryGetValue(text, out value)) return value;
        foreach (var pair in cache) if (SameSubtitle(pair.Key, text)) return pair.Value;
        return null;
    }
    static readonly System.IO.StreamReader Input = new System.IO.StreamReader(Console.OpenStandardInput());
    public static System.Threading.Tasks.Task<string> ReadReply() {
        return System.Threading.Tasks.Task.Run(() => Input.ReadLine());
    }
    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int L,T,R,B; }
    [StructLayout(LayoutKind.Sequential)] public struct Point { public int X,Y; }
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h, out Rect r);
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr h, ref Point p);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr p);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
    public static Rectangle Client(IntPtr h) {
        Rect r; Point p = new Point();
        if (!GetClientRect(h, out r) || !ClientToScreen(h, ref p)) return Rectangle.Empty;
        return new Rectangle(p.X,p.Y,r.R,r.B);
    }
}
public sealed class Caption : Form {
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
        get {
            var p = base.CreateParams;
            p.ExStyle |= 0x08000000 | 0x00000020 | 0x00000080 | 0x00080000;
            return p;
        }
    }
}
'@
    [void][Native]::SetProcessDpiAwarenessContext([IntPtr](-4))
    $null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType=WindowsRuntime]
    $null = [Windows.Globalization.Language, Windows.Foundation, ContentType=WindowsRuntime]
    $null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType=WindowsRuntime]
    $null = [Windows.Graphics.Imaging.SoftwareBitmap, Windows.Foundation, ContentType=WindowsRuntime]
    $null = [Windows.Media.Ocr.OcrResult, Windows.Foundation, ContentType=WindowsRuntime]
    $asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.IsGenericMethodDefinition -and
        $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
    } | Select-Object -First 1
    function Await-WinRt($Operation, [Type]$Result) {
        $task = $asTask.MakeGenericMethod($Result).Invoke($null, @($Operation))
        return $task.GetAwaiter().GetResult()
    }
    $language = [Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages |
        Where-Object LanguageTag -Match '^en(?:-|$)' | Select-Object -First 1
    if (!$language) { throw 'Install English Optical Character Recognition in Windows Language settings.' }
    $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($language)
    if (!$engine) { throw 'Windows English OCR could not be initialized.' }
    function Read-Bitmap([Drawing.Bitmap]$Bitmap) {
        $memory = [IO.MemoryStream]::new()
        try {
            $Bitmap.Save($memory,[Drawing.Imaging.ImageFormat]::Bmp)
            $memory.Position=0
            $stream=[System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($memory)
            try {
                $decoder=Await-WinRt ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
                $software=Await-WinRt ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
                try { Await-WinRt ($engine.RecognizeAsync($software)) ([Windows.Media.Ocr.OcrResult]) }
                finally { $software.Dispose() }
            } finally { $stream.Dispose() }
        } finally { $memory.Dispose() }
    }
    function Find-Subtitle($Result, [int]$Width, [int]$Height, [int]$TopOffset = 0, [int]$LeftOffset = 0, [int]$FullWidth = $Width) {
        $lines = @(foreach ($line in $Result.Lines) {
            $text = ($line.Text -replace '\s+', ' ').Trim().Normalize()
            if ($text -notmatch '[A-Za-z]{2}' -or $text.Length -lt 4) { continue }
            $left = $Width; $right = 0; $top = $Height; $bottom = 0
            foreach ($word in $line.Words) {
                $box = $word.BoundingRect
                $left = [Math]::Min($left, $box.X)
                $right = [Math]::Max($right, $box.X + $box.Width)
                $top = [Math]::Min($top, $box.Y)
                $bottom = [Math]::Max($bottom, $box.Y + $box.Height)
            }
            $x = ($LeftOffset + ($left + $right) / 2) / $FullWidth
            $y = ($TopOffset + ($top + $bottom) / 2) / $Height
            $centerDistance = [Math]::Abs($x - 0.5)
            if ($centerDistance -gt 0.25 -or ($y -gt 0.30 -and $y -lt 0.56)) { continue }
            if ($TopOffset + $top -lt $Height * 0.03) { continue }
            if ($bottom - $top -gt $Height * 0.16) { continue }
            $lowerBonus = if ($y -ge 0.56) { 2 } else { 0 }
            [pscustomobject]@{
                Text = $text; X = $x; Y = $y; Top = $top; Bottom = $bottom
                Left = $LeftOffset + $left; Right = $LeftOffset + $right
                Score = $lowerBonus + [Math]::Min($text.Length, 60) / 16 - 8 * $centerDistance
            }
        })
        $best = $lines | Sort-Object Score -Descending | Select-Object -First 1
        if (!$best -or $best.Score -lt 0.4) { return }
        $group = $lines | Where-Object {
            [Math]::Abs($_.Y - $best.Y) -le 0.09 -and
            [Math]::Abs($_.X - $best.X) -le 0.12 -and
            [Math]::Max($_.Top - $best.Bottom, $best.Top - $_.Bottom) -le $Height * 0.035
        } | Sort-Object { [Math]::Abs($_.Y - $best.Y) } | Select-Object -First 3 | Sort-Object Top
        [pscustomobject]@{
            Text = ($group.Text -join ' '); Y = $best.Y
            Left = ($group | Measure-Object Left -Minimum).Minimum
            Right = ($group | Measure-Object Right -Maximum).Maximum
            Top = $TopOffset + ($group | Measure-Object Top -Minimum).Minimum
            Bottom = $TopOffset + ($group | Measure-Object Bottom -Maximum).Maximum
        }
    }
    function Get-CaptionBounds([Drawing.Rectangle]$Client, $Anchor, [int]$Width, [int]$Height) {
        $centre = $Client.X + $Client.Width / 2
        $top = $Client.Bottom - $Height - 12
        if ($Anchor) {
            $centre = $Client.X + ($Anchor.Left + $Anchor.Right) / 2
            $top = $Client.Y + [int][Math]::Floor($Anchor.Top) - $Height - 10
            if ($top -lt $Client.Top) { $top = $Client.Y + [int][Math]::Ceiling($Anchor.Bottom) + 10 }
        }
        $left = [Math]::Max($Client.Left,[Math]::Min($Client.Right-$Width,[int]($centre-$Width/2)))
        $top = [Math]::Max($Client.Top,[Math]::Min($Client.Bottom-$Height,$top))
        [Drawing.Rectangle]::new($left,$top,$Width,$Height)
    }
    function Read-Subtitle([Drawing.Bitmap]$Bitmap, [bool]$AllowFullWindow = $true) {
        $script:ocrLineCount = 0
        $x = [int]($Bitmap.Width * 0.19)
        $y = [int]($Bitmap.Height * 0.75)
        $area = [Drawing.Rectangle]::new($x,$y,$Bitmap.Width-2*$x,$Bitmap.Height-$y)
        $crop = $Bitmap.Clone($area,[Drawing.Imaging.PixelFormat]::Format32bppArgb)
        try {
            $ocr = Read-Bitmap $crop
            $script:ocrLineCount = @($ocr.Lines).Count
            $subtitle = Find-Subtitle $ocr $crop.Width $Bitmap.Height $y $x $Bitmap.Width
            if ($subtitle) { return $subtitle }
        } finally { $crop.Dispose() }
        if ($AllowFullWindow) {
            $fullOcr = Read-Bitmap $Bitmap
            $script:ocrLineCount = @($fullOcr.Lines).Count
            Find-Subtitle $fullOcr $Bitmap.Width $Bitmap.Height
        }
    }
    if ($TestImage) {
        $image = [Drawing.Bitmap]::new($TestImage)
        try {
            $detected = Read-Subtitle $image
            if (!$detected) { throw 'No subtitle detected in the test image.' }
            $bounds = Get-CaptionBounds ([Drawing.Rectangle]::new(0,0,$image.Width,$image.Height)) $detected ([int]($image.Width*0.75)) 62
            if ($detected.Y -ge 0.5 -and $bounds.Bottom -ge $detected.Top) { throw 'Overlay intersects the detected subtitle.' }
            Send-Message OK $detected.Text
            [Console]::Error.WriteLine("subtitleTop=$($detected.Top) overlayBottom=$($bounds.Bottom)")
        } finally { $image.Dispose() }
        exit
    }
    if ($SmokeTest) {
        $sample = [Drawing.Bitmap]::new(640,360)
        $paint = [Drawing.Graphics]::FromImage($sample)
        $font = [Drawing.Font]::new('Segoe UI',28)
        try {
            $paint.Clear([Drawing.Color]::White)
            $paint.DrawString('MAP',$font,[Drawing.Brushes]::Black,8,25)
            $paint.DrawString('SCORE',$font,[Drawing.Brushes]::Black,490,25)
            $paint.DrawString('Find the hidden key',$font,[Drawing.Brushes]::Black,150,258)
            $result = Read-Bitmap $sample
            $subtitle = Find-Subtitle $result $sample.Width $sample.Height
            if ($subtitle.Text -ne 'Find the hidden key') { throw "Unexpected subtitle: $($subtitle.Text)" }
            Send-Message OK $subtitle.Text
        } finally { $font.Dispose(); $paint.Dispose(); $sample.Dispose() }
        exit
    }

    $picker = New-Object Windows.Forms.Form
    $picker.Text = "GameLingo v$AppVersion - Choose game window"
    $picker.ClientSize = [Drawing.Size]::new(530,340)
    $picker.StartPosition = 'CenterScreen'
    $list = New-Object Windows.Forms.ListBox
    $list.Dock = 'Fill'
    $choose = New-Object Windows.Forms.Button
    $choose.Text = 'Select window'
    $choose.Dock = 'Bottom'
    $choose.DialogResult = 'OK'
    $targets = @(Get-Process | Where-Object {
        $_.MainWindowHandle -ne 0 -and $_.MainWindowTitle -and
        $_.ProcessName -ne 'gamelingo' -and [Native]::IsWindowVisible($_.MainWindowHandle) -and
        ![Native]::IsIconic($_.MainWindowHandle)
    } | Sort-Object MainWindowTitle)
    foreach ($target in $targets) { [void]$list.Items.Add($target.MainWindowTitle) }
    if (!$targets.Count) { throw 'No visible windows found. Open the game in borderless or windowed mode.' }
    $list.SelectedIndex = 0
    $picker.Controls.Add($list)
    $picker.Controls.Add($choose)
    $picker.AcceptButton = $choose
    $selection = $picker.ShowDialog()
    $index = $list.SelectedIndex
    $picker.Dispose()
    if ($selection -ne 'OK') { exit }
    $handle = $targets[$index].MainWindowHandle
    $isGta = $targets[$index].ProcessName -match '^GTA5(?:_Enhanced)?$'
    try { [IO.File]::WriteAllText($tracePath,'') } catch { }
    Trace-Stage SESSION "version=$AppVersion targetPid=$($targets[$index].Id) hwnd=$handle capture=anchored-crop gtaBottomBand=$isGta"
    # A busy game starves a normal-priority llama-server: in GTA V one line took ~19 s (past the 14 s
    # timeout) at Normal and ~5 s at AboveNormal. Boost the bundled server so translations finish.
    $serverPath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\runtime\llama-server.exe'))
    $boosted = 0
    foreach ($server in @(Get-Process llama-server -ErrorAction SilentlyContinue)) {
        try {
            if ($server.Path -eq $serverPath) { $server.PriorityClass = 'AboveNormal'; $boosted++ }
        } catch { }
    }
    Trace-Stage MODEL_PRIORITY "aboveNormal=$boosted"
    $client = [Native]::Client($handle)
    if ($client.Width -lt 20 -or $client.Height -lt 20) { throw 'Window has no usable client area.' }
    [void][Native]::SetForegroundWindow($handle)
    Start-Sleep -Milliseconds 300
    $caption = New-Object Caption
    $caption.FormBorderStyle = 'None'
    $caption.ShowInTaskbar = $false
    $caption.TopMost = $true
    $caption.BackColor = [Drawing.Color]::FromArgb(22,24,30)
    $caption.Opacity = 0.88
    $label = New-Object Windows.Forms.Label
    $label.Dock = 'Fill'
    $label.TextAlign = 'MiddleCenter'
    $label.ForeColor = [Drawing.Color]::White
    $label.Font = [Drawing.Font]::new('Leelawadee UI',16)
    $label.UseMnemonic = $false
    $caption.Controls.Add($label)
    [void][Native]::SetForegroundWindow($handle)
    $next = [Diagnostics.Stopwatch]::StartNew()
    $candidate = ''
    $stable = 0
    $pending = $null
    $pipe = $null
    $captionText = ''
    $cache = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    $lastClient = [Drawing.Rectangle]::Empty
    $scanCount = 0
    $candidateY = 1.0
    $captionAnchor = $null
    $missedCrop = 3
    $previousSubtitle = $null
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $lastSeenMs = -10000
    $lateUntilMs = 0
    $wasForeground = $false
    $lastOcrTrace = -5000
    $lastOverlayText = ''
    $requestMs = 0
    $firstPart = $false
    $previewUntil = 0
    $staleUntil = 0
    $failedText = ''
    $canCancel = [version]$AppVersion -ge [version]'0.2.3'
    $cancelSent = $false
    $focusLostAt = -1
    $probeUntil = 0
    $probeDone = $false
    while ([Native]::IsWindow($handle)) {
        [Windows.Forms.Application]::DoEvents()
        $isForeground = [Native]::GetForegroundWindow() -eq $handle -and ![Native]::IsIconic($handle)
        $now = $clock.ElapsedMilliseconds
        if ($isForeground -ne $wasForeground) {
            Trace-Stage FOCUS "gameForeground=$isForeground"
            $wasForeground = $isForeground
            $focusLostAt = if ($isForeground) { -1 } else { $now }
        }
        if (!$isForeground) {
            $caption.Hide()
            $candidate=''; $stable=0; $captionText=''
            $previousSubtitle=$null; $candidateY=1.0; $lateUntilMs=0
            $captionAnchor=$null; $missedCrop=3
            $previewUntil=0; $staleUntil=0
            if ($canCancel -and $pending -and !$cancelSent -and $focusLostAt -ge 0 -and $now-$focusLostAt -ge 650) {
                [Console]::WriteLine('CANCEL')
                $cancelSent=$true
                Trace-Stage CANCEL_REQUESTED "elapsedMs=$($now-$requestMs) reason=focus_lost"
            }
        }
        if ($null -ne $pipe -and $pipe.IsCompleted) {
            $reply=$pipe.GetAwaiter().GetResult()
            if (!$reply) { break }
            $parts=$reply.Split(' ',2)
            $value=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($parts[1]))
            if ($parts[0] -eq 'FAIL') { throw $value }
            $current=$isForeground -and !$cancelSent -and [Native]::SameSubtitle($pending,$candidate)
            if ($parts[0] -eq 'PART') {
                if (!$firstPart) { Trace-Stage FIRST_THAI "elapsedMs=$($now-$requestMs) current=$current"; $firstPart=$true }
                if ($current) { $captionText=$value + [char]0x2026; $previewUntil=$now+1800 }
                $pipe=[Native]::ReadReply()
            } else {
                if ($parts[0] -eq 'OK') {
                    Trace-Stage TRANSLATED "elapsedMs=$($now-$requestMs) current=$current"
                    if ($cache.Count -ge 128) { $cache.Clear() }
                    $cache[$pending]=$value
                    if ($current -and $now - $lastSeenMs -le 14000) { $lateUntilMs = $now + 1800; $previewUntil=0 }
                    elseif (!$current -and $isForeground -and !$cancelSent -and $now - $lastSeenMs -le 6000) {
                        # On CPU a translation usually finishes after GTA has moved to the next line. Show it
                        # for a few seconds anyway; otherwise fast dialogue never gets a Thai caption at all.
                        $captionText=$value; $previewUntil=0; $staleUntil=$now+4000
                        Trace-Stage LATE_SHOWN "elapsedMs=$($now-$requestMs)"
                    }
                } elseif ($parts[0] -eq 'CANCELLED') {
                    Trace-Stage CANCELLED "elapsedMs=$($now-$requestMs)"
                } else {
                    Trace-Stage SKIPPED "elapsedMs=$($now-$requestMs) reason=$value"
                    $failedText=$pending
                }
                $pipe=$null; $pending=$null; $cancelSent=$false
            }
        }
        if ($previewUntil -gt 0 -and $now -ge $previewUntil) {
            $captionText=''; $previewUntil=0; $caption.Hide()
        }
        if ($staleUntil -gt 0 -and $now -ge $staleUntil) {
            $staleUntil=0
            if ($null -eq [Native]::Cached($cache,$candidate)) { $captionText=''; $caption.Hide() }
        }
        if ($isForeground -and !$probeDone) {
            $probeClient = [Native]::Client($handle)
            $caption.Bounds = [Drawing.Rectangle]::new($probeClient.X + 20,$probeClient.Y + 20,380,48)
            $label.Text = "GameLingo v$AppVersion | Overlay test"
            $caption.Show()
            [Windows.Forms.Application]::DoEvents()
            Trace-Stage OVERLAY_PROBE "visible=$($caption.Visible) foregroundPreserved=$([Native]::GetForegroundWindow() -eq $handle)"
            $probeUntil = $now + 2200
            $probeDone = $true
        }
        if ($now -lt $probeUntil) { Start-Sleep -Milliseconds 40; continue }
        if ($probeUntil -gt 0) { $caption.Hide(); $probeUntil=0 }
        if ($next.ElapsedMilliseconds -lt 300) { Start-Sleep -Milliseconds 40; continue }
        $next.Restart()
        if ([Native]::GetForegroundWindow() -ne $handle -or [Native]::IsIconic($handle)) { continue }
        $client = [Native]::Client($handle)
        if ($client.Width -lt 20 -or $client.Height -lt 20) { continue }
        if (!$client.Equals($lastClient)) {
            Trace-Stage CAPTURE_AREA "x=$($client.X) y=$($client.Y) width=$($client.Width) height=$($client.Height)"
            $caption.Hide()
            $candidate=''; $stable=0; $captionText=''
            $previousSubtitle=$null; $candidateY=1.0; $lateUntilMs=0
            $captionAnchor=$null; $missedCrop=3; $staleUntil=0
            $lastClient=$client
        }
        $width=$client.Width
        $height=$client.Height
        $roi=$client
        if (![Windows.Forms.SystemInformation]::VirtualScreen.Contains($roi)) {
            if ($clock.ElapsedMilliseconds - $lastOcrTrace -ge 2000) {
                Trace-Stage CAPTURE_SKIPPED 'part_of_window_outside_desktop'
                $lastOcrTrace = $clock.ElapsedMilliseconds
            }
            $caption.Hide()
            $candidate=''; $stable=0; $captionText=''
            continue
        }
        $limit=[Windows.Media.Ocr.OcrEngine]::MaxImageDimension
        if ($width -gt $limit -or $height -gt $limit) { throw "OCR area exceeds $limit pixels. Select a smaller area." }
        $fullScan = !$isGta -and $missedCrop -ge 3 -and $scanCount % 5 -eq 0
        $capture = $client
        if (!$fullScan) {
            $side = [int]($width * 0.15)
            $bandTop = if ($isGta) { 0.82 } else { 0.75 }
            $captureTop = $client.Top + [int]($height * $bandTop)
            if ($caption.Visible -and $captionAnchor -and $captionAnchor.Y -ge 0.75 -and
                $caption.Bottom -lt $client.Top + $captionAnchor.Top -and $caption.Bottom -lt $client.Bottom - 40) {
                $captureTop = [Math]::Max($captureTop, $caption.Bottom + 2)
            }
            $capture = [Drawing.Rectangle]::new($client.X+$side,$captureTop,$width-2*$side,$client.Bottom-$captureTop)
        }
        $bmp=[Drawing.Bitmap]::new($capture.Width,$capture.Height)
        $g=[Drawing.Graphics]::FromImage($bmp)
        try {
            if ($caption.Visible -and $caption.Bounds.IntersectsWith($capture)) {
                $caption.Hide()
                [Windows.Forms.Application]::DoEvents()
                Start-Sleep -Milliseconds 35
            }
            if ([Native]::GetForegroundWindow() -ne $handle) { continue }
            $g.CopyFromScreen($capture.Location,[Drawing.Point]::Empty,$bmp.Size)
            $scanCount++
            $watch = [Diagnostics.Stopwatch]::StartNew()
            $ocr = Read-Bitmap $bmp
            $script:ocrLineCount = @($ocr.Lines).Count
            $subtitle = Find-Subtitle $ocr $capture.Width $height ($capture.Y-$client.Y) ($capture.X-$client.X) $width
            if ($subtitle) { $missedCrop=0 } else { $missedCrop++ }
            if ($clock.ElapsedMilliseconds - $lastOcrTrace -ge 2000) {
                $dark = 0
                foreach ($fx in @(0.2, 0.5, 0.8)) {
                    foreach ($fy in @(0.2, 0.5, 0.8)) {
                        $pixel = $bmp.GetPixel([int]($capture.Width*$fx),[int]($capture.Height*$fy))
                        if ($pixel.R -lt 8 -and $pixel.G -lt 8 -and $pixel.B -lt 8) { $dark++ }
                    }
                }
                Trace-Stage OCR "frame=$scanCount crop=$(!$fullScan) ocrMs=$($watch.ElapsedMilliseconds) darkSamples=$dark/9 lines=$script:ocrLineCount subtitle=$([bool]$subtitle)"
                $lastOcrTrace=$clock.ElapsedMilliseconds
            }
            if (!$subtitle -and !$fullScan -and $candidateY -lt 0.75) { $subtitle = $previousSubtitle }
        } finally { $g.Dispose(); $bmp.Dispose() }
        if ([Native]::GetForegroundWindow() -ne $handle) { continue }
        $previousSubtitle = $subtitle
        $candidateY = if ($subtitle) { $subtitle.Y } else { 1.0 }
        $text = if ($subtitle) { $subtitle.Text } else { '' }
        $now = $clock.ElapsedMilliseconds
        if ($text) {
            $lastSeenMs = $now
            if ($candidate -and [Native]::SameSubtitle($text,$candidate)) {
                # Same subtitle read differently: keep the fullest text and the union of the boxes so the
                # overlay stays above every English line instead of covering the one OCR missed.
                if ($text.Length -gt $candidate.Length) { $candidate = $text }
                $text = $candidate
                $near = $captionAnchor -and $subtitle.Bottom -ge $captionAnchor.Top - $height*0.08 -and
                    $subtitle.Top -le $captionAnchor.Bottom + $height*0.08
                if ($near) {
                    $captionAnchor = [pscustomobject]@{
                        Text = $candidate; Y = $captionAnchor.Y
                        Left = [Math]::Min($captionAnchor.Left,$subtitle.Left)
                        Right = [Math]::Max($captionAnchor.Right,$subtitle.Right)
                        Top = [Math]::Min($captionAnchor.Top,$subtitle.Top)
                        Bottom = [Math]::Max($captionAnchor.Bottom,$subtitle.Bottom)
                    }
                } else { $captionAnchor = $subtitle }
            } else { $captionAnchor = $subtitle }
        }
        $waitingForRecentSubtitle = !$text -and [Native]::SameSubtitle($pending,$candidate) -and ($now - $lastSeenMs -le 14000)
        if ($waitingForRecentSubtitle -or (!$text -and $now -lt $lateUntilMs)) { $text = $candidate }
        if ($text -cne $candidate) {
            if ($text) { Trace-Stage SUBTITLE "chars=$($text.Length) y=$candidateY" }
            if ($text -and ![Native]::SameSubtitle($text,$failedText)) { $failedText='' }
            $candidate=$text; $stable=1
            if ($now -ge $staleUntil) { $captionText=''; $caption.Hide() }
            $lateUntilMs=0; $previewUntil=0
        } else { $stable=[Math]::Min(2,$stable+1) }
        if ($canCancel -and $pending -and !$cancelSent -and $subtitle -and
            $stable -eq 2 -and ![Native]::SameSubtitle($candidate,$pending) -and !$firstPart -and $now-$requestMs -ge 6000) {
            [Console]::WriteLine('CANCEL')
            $cancelSent=$true
            Trace-Stage CANCEL_REQUESTED "elapsedMs=$($now-$requestMs) reason=new_subtitle"
        }
        if (($stable -eq 2 -or ($subtitle -and $subtitle.Y -ge 0.86 -and $text -match '[A-Za-z]+\s+[A-Za-z]+')) -and $candidate.Length -gt 0 -and $candidate.Length -le 512) {
            $cached = [Native]::Cached($cache,$candidate)
            if ($null -ne $cached) { $captionText=$cached }
            elseif ($null -eq $pipe -and ![Native]::SameSubtitle($candidate,$failedText)) {
                $pending=$candidate
                $requestMs=$now
                $firstPart=$false
                $cancelSent=$false
                Trace-Stage TRANSLATE_START "chars=$($pending.Length)"
                Send-Message TEXT $pending
                $pipe=[Native]::ReadReply()
            }
        }
        if ($captionText -and [Native]::GetForegroundWindow() -eq $handle) {
            $label.Text=$captionText
            $w=[Math]::Max(1,[int]($client.Width*0.75))
            $h=[Math]::Min([int]($client.Height/3),[Math]::Max(48,$label.GetPreferredSize([Drawing.Size]::new($w,0)).Height+20))
            $bounds=Get-CaptionBounds $client $captionAnchor $w $h
            $caption.Bounds=$bounds
            if (!$caption.Visible) { $caption.Show() }
            if ($captionText -cne $lastOverlayText) {
                [Windows.Forms.Application]::DoEvents()
                $gap = if ($captionAnchor) { $client.Top + $captionAnchor.Top - $bounds.Bottom } else { 'unknown' }
                Trace-Stage OVERLAY "visible=$($caption.Visible) foregroundPreserved=$([Native]::GetForegroundWindow() -eq $handle) gapPx=$gap elapsedMs=$($now-$requestMs) bounds=$bounds"
                $lastOverlayText=$captionText
            }
        }
    }
    Trace-Stage SESSION_END 'target_closed'
    $caption.Dispose()
} catch {
    Trace-Stage ERROR $_.Exception.Message
    Send-Message ERROR $_.Exception.Message
    exit 1
}
