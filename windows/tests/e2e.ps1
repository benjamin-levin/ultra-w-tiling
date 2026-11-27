# SPDX-FileCopyrightText: 2026 Powerhouse
# SPDX-License-Identifier: GPL-2.0-or-later
#
# End-to-end test for Ultra-W Tiling on Windows. Run it on an interactive
# desktop with UltraWTiling.exe already running. It opens test windows in
# separate processes, drives real mouse and keyboard input with SendInput, and
# checks each window's visible frame against the expected grid cell.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File e2e.ps1 [-ShotDir DIR]

param([string]$ShotDir = "$env:TEMP\uwz-shots")

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $ShotDir | Out-Null

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Threading;

public static class Uwz {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr extra; }
    [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr extra; }
    [StructLayout(LayoutKind.Explicit)] struct INPUTUNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public INPUTUNION u; }

    [DllImport("user32.dll")] static extern uint SendInput(uint n, INPUT[] inputs, int size);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern IntPtr FindWindow(string cls, string title);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hgt, uint flags);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern int GetSystemMetrics(int index);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int attr, out RECT r, int size);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("gdi32.dll")] static extern bool BitBlt(IntPtr dst, int x, int y, int w, int h, IntPtr src, int sx, int sy, uint rop);

    // SRCCOPY | CAPTUREBLT, so layered windows (the grid overlay, the banner) are included.
    public static void CaptureScreen(IntPtr target, int width, int height) {
        IntPtr screen = GetDC(IntPtr.Zero);
        BitBlt(target, 0, 0, width, height, screen, 0, 0, 0x00CC0020 | 0x40000000);
        ReleaseDC(IntPtr.Zero, screen);
    }

    public static RECT Frame(IntPtr h) {
        RECT r;
        if (DwmGetWindowAttribute(h, 9, out r, Marshal.SizeOf(typeof(RECT))) != 0) GetWindowRect(h, out r);
        return r;
    }

    static void Mouse(uint flags, int x, int y) {
        int w = GetSystemMetrics(0) - 1, hgt = GetSystemMetrics(1) - 1;
        var input = new INPUT { type = 0 };
        input.u.mi = new MOUSEINPUT { dx = x * 65535 / w, dy = y * 65535 / hgt, dwFlags = flags | 0x8000 | 0x0001 };
        SendInput(1, new[] { input }, Marshal.SizeOf(typeof(INPUT)));
    }
    public static void MoveTo(int x, int y) { Mouse(0, x, y); Thread.Sleep(15); }
    public static void Down(int x, int y) { Mouse(0x0002, x, y); Thread.Sleep(60); }
    public static void Up(int x, int y) { Mouse(0x0004, x, y); Thread.Sleep(60); }

    // Smooth path, so the move loop and the 15 ms overlay timer both see it.
    public static void Glide(int x0, int y0, int x1, int y1, int steps) {
        for (int i = 1; i <= steps; i++) MoveTo(x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps);
    }

    public static void Key(ushort vk, bool up) {
        var input = new INPUT { type = 1 };
        input.u.ki = new KEYBDINPUT { wVk = vk, dwFlags = up ? 2u : 0u };
        SendInput(1, new[] { input }, Marshal.SizeOf(typeof(INPUT)));
        Thread.Sleep(40);
    }
    public static void Tap(ushort vk) { Key(vk, false); Key(vk, true); Thread.Sleep(80); }
}
'@

[Uwz]::SetProcessDPIAware() | Out-Null
$VK = @{ Alt = 0x12; Shift = 0x10; Ctrl = 0x11; A = 0x41; Z = 0x5A; C = 0x43; X = 0x58; Esc = 0x1B; D6 = 0x36 }
$work = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$device = [System.Windows.Forms.Screen]::PrimaryScreen.DeviceName
$regKey = 'HKCU:\Software\UltraWTiling\Displays'
$results = New-Object System.Collections.ArrayList
$progress = Join-Path $ShotDir 'progress.log'
Set-Content $progress "start $(Get-Date -Format o)"
function Step($text) { Add-Content $progress "$(Get-Date -Format HH:mm:ss.fff) $text" }

function Set-Grid($columns, $rows) {
    New-Item -Force $regKey | Out-Null
    Set-ItemProperty $regKey -Name $device -Value "$columns,$rows"
}

function Get-Grid { (Get-ItemProperty $regKey -Name $device).$device }

# Each test window is its own process, as a real app would be. The title gets
# a "[typed]" suffix if the app ever receives characters.
function New-TestWindow($title, $width, $height) {
    $exe = Join-Path $PSScriptRoot 'uwz-testwin.exe'
    $process = Start-Process $exe -ArgumentList "`"$title`"", $width, $height -PassThru
    for ($i = 0; $i -lt 100; $i++) {
        $h = [Uwz]::FindWindow('UwzTestWindow', $title)
        if ($h -ne [IntPtr]::Zero) { return @{ Handle = $h; Process = $process; Title = $title } }
        Start-Sleep -Milliseconds 100
    }
    throw "test window $title did not appear"
}

function Place($window, $x, $y, $w, $h) {
    # Topmost and back: the reliable way to raise another process's window.
    [Uwz]::SetWindowPos($window.Handle, [IntPtr](-1), $x, $y, $w, $h, 0x0040) | Out-Null
    [Uwz]::SetWindowPos($window.Handle, [IntPtr](-2), $x, $y, $w, $h, 0x0040) | Out-Null
    [Uwz]::SetForegroundWindow($window.Handle) | Out-Null
    Start-Sleep -Milliseconds 300
}

function Cell($columns, $rows, $column, $row, $span = 1, $rowSpan = 1) {
    $x = { param($i) $work.Left + [Math]::Round($work.Width * $i / $columns) }
    $y = { param($i) $work.Top + [Math]::Round($work.Height * $i / $rows) }
    @{ Left = & $x $column; Top = & $y $row; Right = & $x ($column + $span); Bottom = & $y ($row + $rowSpan) }
}

function Center($cell) {
    @([int](($cell.Left + $cell.Right) / 2), [int](($cell.Top + $cell.Bottom) / 2))
}

function Shot($name) {
    $bitmap = New-Object System.Drawing.Bitmap $work.Width, ($work.Height + 48)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $dc = $graphics.GetHdc()
    [Uwz]::CaptureScreen($dc, $bitmap.Width, $bitmap.Height)
    $graphics.ReleaseHdc($dc)
    $bitmap.Save((Join-Path $ShotDir "$name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $graphics.Dispose(); $bitmap.Dispose()
}

function Check($name, $window, $expected, $note = '') {
    Start-Sleep -Milliseconds 500
    $r = [Uwz]::Frame($window.Handle)
    $ok = ([Math]::Abs($r.Left - $expected.Left) -le 2) -and ([Math]::Abs($r.Top - $expected.Top) -le 2) -and
          ([Math]::Abs($r.Right - $expected.Right) -le 2) -and ([Math]::Abs($r.Bottom - $expected.Bottom) -le 2)
    [void]$results.Add([pscustomobject]@{
        Test = $name; Pass = $ok
        Actual = "$($r.Left),$($r.Top),$($r.Right),$($r.Bottom)"
        Expected = "$($expected.Left),$($expected.Top),$($expected.Right),$($expected.Bottom)"
        Note = $note
    })
}

function Record($name, $pass, $actual, $expected, $note = '') {
    [void]$results.Add([pscustomobject]@{ Test = $name; Pass = $pass; Actual = "$actual"; Expected = "$expected"; Note = $note })
}

# Grab the title bar 80 px in from the left edge, below the top border.
function TitlePoint($window) {
    $r = [Uwz]::Frame($window.Handle)
    @(($r.Left + 80), ($r.Top + 14))
}

function Start-Drag($window) {
    $p = TitlePoint $window
    [Uwz]::MoveTo($p[0], $p[1])
    [Uwz]::Down($p[0], $p[1])
    [Uwz]::Glide($p[0], $p[1], $p[0] + 40, $p[1] + 30, 6)
    @(($p[0] + 40), ($p[1] + 30))
}

$tall = New-TestWindow 'UWZ Tall chat' 420 760
$wide = New-TestWindow 'UWZ Wide editor' 1100 520
$square = New-TestWindow 'UWZ Square viewer' 560 560
try {
    Step 'test 1'
    # 1. Alt pressed mid-drag, released with Alt held: snaps into one cell.
    Set-Grid 4 1
    Place $wide 200 150 1100 520
    $from = Start-Drag $wide
    [Uwz]::Key($VK.Alt, $false)
    $target = Cell 4 1 2 0
    $to = Center $target
    [Uwz]::Glide($from[0], $from[1], $to[0], $to[1], 25)
    Start-Sleep -Milliseconds 250
    Shot '1-alt-preview'
    [Uwz]::Up($to[0], $to[1])
    [Uwz]::Key($VK.Alt, $true)
    Check 'Alt mid-drag snaps wide window into column 3 of 4' $wide $target

    Step 'test 2'
    # 2. Alt pressed, then released before the drop: a plain move, no snap.
    Place $square 300 200 560 560
    $before = [Uwz]::Frame($square.Handle)
    $from = Start-Drag $square
    [Uwz]::Key($VK.Alt, $false)
    $to = Center (Cell 4 1 1 0)
    [Uwz]::Glide($from[0], $from[1], $to[0], $to[1], 20)
    [Uwz]::Key($VK.Alt, $true)
    [Uwz]::Glide($to[0], $to[1], $to[0] + 10, $to[1] + 10, 3)
    [Uwz]::Up($to[0] + 10, $to[1] + 10)
    $r = [Uwz]::Frame($square.Handle)
    $sameSize = (($r.Right - $r.Left) -eq ($before.Right - $before.Left)) -and (($r.Bottom - $r.Top) -eq ($before.Bottom - $before.Top))
    $moved = $sameSize -and ($r.Left -ne $before.Left)
    Record 'Releasing Alt before the drop leaves a normal move' $moved "$($r.Left),$($r.Top) $($r.Right - $r.Left)x$($r.Bottom - $r.Top)" "moved, still $($before.Right - $before.Left)x$($before.Bottom - $before.Top)"

    Step 'test 3'
    # 3. Alt+Shift spans from the Shift cell to the drop cell.
    Place $tall 200 150 420 760
    $from = Start-Drag $tall
    [Uwz]::Key($VK.Alt, $false)
    $first = Center (Cell 4 1 0 0)
    [Uwz]::Glide($from[0], $from[1], $first[0], $first[1], 15)
    [Uwz]::Key($VK.Shift, $false)
    $last = Center (Cell 4 1 2 0)
    [Uwz]::Glide($first[0], $first[1], $last[0], $last[1], 20)
    Start-Sleep -Milliseconds 250
    Shot '3-shift-span'
    [Uwz]::Up($last[0], $last[1])
    [Uwz]::Key($VK.Shift, $true)
    [Uwz]::Key($VK.Alt, $true)
    Check 'Alt+Shift spans the tall window over columns 1-3' $tall (Cell 4 1 0 0 3 1)

    Step 'test 4'
    # 4. A adds rows mid-drag; the drop lands in a row cell.
    Place $square 300 200 560 560
    $from = Start-Drag $square
    [Uwz]::Key($VK.Alt, $false)
    [Uwz]::Tap($VK.A)
    [Uwz]::Tap($VK.A)
    $target = Cell 4 3 1 1
    $to = Center $target
    [Uwz]::Glide($from[0], $from[1], $to[0], $to[1], 20)
    Start-Sleep -Milliseconds 250
    Shot '4-rows'
    [Uwz]::Up($to[0], $to[1])
    [Uwz]::Key($VK.Alt, $true)
    Record 'A twice mid-drag sets 3 rows' ((Get-Grid) -eq '4,3') (Get-Grid) '4,3'
    Check 'Square window snaps into column 2, row 2 of 4x3' $square $target

    Step 'test 5'
    # 5. C adds a column, X removes one; Z removes a row.
    Place $wide 200 150 1100 520
    $from = Start-Drag $wide
    [Uwz]::Key($VK.Alt, $false)
    [Uwz]::Tap($VK.C)
    [Uwz]::Tap($VK.C)
    [Uwz]::Tap($VK.X)
    [Uwz]::Tap($VK.Z)
    $target = Cell 5 2 4 1
    $to = Center $target
    [Uwz]::Glide($from[0], $from[1], $to[0], $to[1], 20)
    Start-Sleep -Milliseconds 250
    Shot '5-columns-banner'
    [Uwz]::Up($to[0], $to[1])
    [Uwz]::Key($VK.Alt, $true)
    Record 'C, C, X, Z mid-drag gives 5 columns x 2 rows' ((Get-Grid) -eq '5,2') (Get-Grid) '5,2'
    Check 'Wide window snaps into column 5, row 2 of 5x2' $wide $target

    Step 'test 6'
    # 6. Shift spans a rectangle over columns and rows.
    Place $tall 200 150 420 760
    $from = Start-Drag $tall
    [Uwz]::Key($VK.Alt, $false)
    $first = Center (Cell 5 2 1 0)
    [Uwz]::Glide($from[0], $from[1], $first[0], $first[1], 15)
    [Uwz]::Key($VK.Shift, $false)
    $last = Center (Cell 5 2 3 1)
    [Uwz]::Glide($first[0], $first[1], $last[0], $last[1], 20)
    [Uwz]::Up($last[0], $last[1])
    [Uwz]::Key($VK.Shift, $true)
    [Uwz]::Key($VK.Alt, $true)
    Check 'Alt+Shift spans a 3x2 rectangle of cells' $tall (Cell 5 2 1 0 3 2)

    Step 'test 7'
    # 7. The A/Z/C/X presses never reached the dragged apps.
    $titles = @($tall, $wide, $square) | ForEach-Object { (Get-Process -Id $_.Process.Id).MainWindowTitle }
    $clean = -not ($titles -match '\[')
    Record 'Grid keys never reach the dragged app' $clean ($titles -join ' | ') 'no [typed] suffix'

    Step 'test 8'
    # 8. A border resize with Alt held does not snap.
    Place $square 300 200 560 560
    $r = [Uwz]::Frame($square.Handle)
    # Windows 11 resize handles sit in the invisible border just outside the frame.
    [Uwz]::MoveTo($r.Right + 3, $r.Bottom + 3)
    [Uwz]::Down($r.Right + 3, $r.Bottom + 3)
    [Uwz]::Key($VK.Alt, $false)
    [Uwz]::Glide($r.Right + 3, $r.Bottom + 3, $r.Right + 120, $r.Bottom + 80, 15)
    [Uwz]::Up($r.Right + 120, $r.Bottom + 80)
    [Uwz]::Key($VK.Alt, $true)
    Start-Sleep -Milliseconds 400
    $after = [Uwz]::Frame($square.Handle)
    $resized = ($after.Left -eq $r.Left) -and ($after.Top -eq $r.Top) -and (($after.Right - $after.Left) -gt 600)
    Record 'Alt held during a border resize does not snap' $resized "$($after.Left),$($after.Top),$($after.Right),$($after.Bottom)" 'same corner, bigger'

    Step 'test 9'
    # 9. Ctrl+Alt+6 sets 6 columns on the active display, keeping its rows.
    [Uwz]::SetForegroundWindow($wide.Handle) | Out-Null
    Start-Sleep -Milliseconds 200
    [Uwz]::Key($VK.Ctrl, $false); [Uwz]::Key($VK.Alt, $false); [Uwz]::Tap($VK.D6); [Uwz]::Key($VK.Alt, $true); [Uwz]::Key($VK.Ctrl, $true)
    Start-Sleep -Milliseconds 400
    Shot '9-hotkey-banner'
    Record 'Ctrl+Alt+6 sets 6 columns' ((Get-Grid) -eq '6,2') (Get-Grid) '6,2'

    Start-Sleep -Milliseconds 1800
    Shot '10-final'
} catch {
    Step "FAILED: $_ at $($_.InvocationInfo.PositionMessage)"
    throw
} finally {
    Step 'cleanup'
    foreach ($w in @($tall, $wide, $square)) { if ($w) { Stop-Process -Id $w.Process.Id -Force -ErrorAction SilentlyContinue } }
    Set-Grid 3 1
}

$results | Format-Table -AutoSize -Wrap | Out-String -Width 220
$passed = @($results | Where-Object Pass).Count
"PASSED $passed of $($results.Count)"
