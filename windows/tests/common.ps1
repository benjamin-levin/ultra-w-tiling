# SPDX-FileCopyrightText: 2026 Powerhouse
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Shared helpers for the end-to-end tests: real mouse and keyboard input with
# SendInput across every monitor, window frames, menus and screenshots. The
# test process is per-monitor DPI aware, so every coordinate is in physical
# pixels, the same space Ultra-W Tiling works in.

Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class Uwz {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr extra; }
    [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr extra; }
    [StructLayout(LayoutKind.Explicit)] struct INPUTUNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public INPUTUNION u; }
    [StructLayout(LayoutKind.Sequential)] struct NOTIFYICONIDENTIFIER { public int cbSize; public IntPtr hWnd; public uint uID; public Guid guidItem; }

    [DllImport("user32.dll")] static extern uint SendInput(uint n, INPUT[] inputs, int size);
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
    [DllImport("user32.dll")] public static extern IntPtr FindWindow(string cls, string title);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hgt, uint flags);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder text, int max);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder text, int max);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc proc, IntPtr data);
    delegate bool EnumProc(IntPtr h, IntPtr data);
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] static extern int GetMenuItemCount(IntPtr menu);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetMenuString(IntPtr menu, uint item, StringBuilder text, int max, uint flags);
    [DllImport("user32.dll")] static extern uint GetMenuState(IntPtr menu, uint item, uint flags);
    [DllImport("user32.dll")] static extern bool GetMenuItemRect(IntPtr h, IntPtr menu, uint item, out RECT r);
    [DllImport("shell32.dll")] static extern int Shell_NotifyIconGetRect(ref NOTIFYICONIDENTIFIER id, out RECT r);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int attr, out RECT r, int size);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("gdi32.dll")] static extern bool BitBlt(IntPtr dst, int x, int y, int w, int h, IntPtr src, int sx, int sy, uint rop);

    // The virtual desktop (union of all monitors), for absolute mouse input.
    public static int VX, VY, VW = 1, VH = 1;

    // SRCCOPY | CAPTUREBLT, so layered windows (the grid overlay, the banner) are included.
    public static void CaptureScreen(IntPtr target, int x, int y, int width, int height) {
        IntPtr screen = GetDC(IntPtr.Zero);
        BitBlt(target, 0, 0, width, height, screen, x, y, 0x00CC0020 | 0x40000000);
        ReleaseDC(IntPtr.Zero, screen);
    }

    public static RECT Frame(IntPtr h) {
        RECT r;
        if (DwmGetWindowAttribute(h, 9, out r, Marshal.SizeOf(typeof(RECT))) != 0) GetWindowRect(h, out r);
        return r;
    }

    public static string Title(IntPtr h) {
        var text = new StringBuilder(512);
        GetWindowText(h, text, text.Capacity);
        return text.ToString();
    }

    static void Mouse(uint flags, int x, int y) {
        var input = new INPUT { type = 0 };
        // MOVE | ABSOLUTE | VIRTUALDESK, normalised over the whole desktop.
        input.u.mi = new MOUSEINPUT {
            dx = (int)(((long)(x - VX) * 65535 + (VW - 2)) / (VW - 1)),
            dy = (int)(((long)(y - VY) * 65535 + (VH - 2)) / (VH - 1)),
            dwFlags = flags | 0x8000 | 0x4000 | 0x0001 };
        SendInput(1, new[] { input }, Marshal.SizeOf(typeof(INPUT)));
    }
    public static void MoveTo(int x, int y) { Mouse(0, x, y); Thread.Sleep(15); }
    public static void Down(int x, int y) { Mouse(0x0002, x, y); Thread.Sleep(60); }
    public static void Up(int x, int y) { Mouse(0x0004, x, y); Thread.Sleep(60); }
    public static void Click(int x, int y) { MoveTo(x, y); Thread.Sleep(150); Down(x, y); Up(x, y); }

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

    // Where the notification-area icon (hWnd, id) is shown, or null.
    public static RECT? TrayIcon(IntPtr owner, uint id) {
        var nid = new NOTIFYICONIDENTIFIER { cbSize = Marshal.SizeOf(typeof(NOTIFYICONIDENTIFIER)), hWnd = owner, uID = id };
        RECT r;
        return Shell_NotifyIconGetRect(ref nid, out r) == 0 ? (RECT?)r : null;
    }

    public class MenuItem { public string Text; public RECT Rect; public bool Checked; public bool Popup; }

    // Every item of every open popup menu (class #32768), top-most menu first.
    public static List<MenuItem> OpenMenuItems() {
        var menus = new List<IntPtr>();
        EnumWindows((h, d) => {
            var cls = new StringBuilder(64);
            GetClassName(h, cls, cls.Capacity);
            if (cls.ToString() == "#32768" && IsWindowVisible(h)) menus.Add(h);
            return true;
        }, IntPtr.Zero);
        var items = new List<MenuItem>();
        foreach (IntPtr window in menus) {
            IntPtr menu = SendMessage(window, 0x01E1, IntPtr.Zero, IntPtr.Zero);  // MN_GETHMENU
            if (menu == IntPtr.Zero) continue;
            int count = GetMenuItemCount(menu);
            for (uint i = 0; i < count; i++) {
                var text = new StringBuilder(256);
                GetMenuString(menu, i, text, text.Capacity, 0x400);  // MF_BYPOSITION
                uint state = GetMenuState(menu, i, 0x400);
                RECT r;
                GetMenuItemRect(IntPtr.Zero, menu, i, out r);
                items.Add(new MenuItem { Text = text.ToString(), Rect = r, Checked = (state & 0x8) != 0, Popup = (state & 0x10) != 0 });
            }
        }
        return items;
    }
}
'@

[Uwz]::SetProcessDpiAwarenessContext([IntPtr](-4)) | Out-Null  # per-monitor v2

$VK = @{ Alt = 0x12; Shift = 0x10; Ctrl = 0x11; A = 0x41; Z = 0x5A; C = 0x43; X = 0x58; Esc = 0x1B; D6 = 0x36 }
$results = New-Object System.Collections.ArrayList
$progress = Join-Path $ShotDir 'progress.log'

function Step($text) { Add-Content $progress "$(Get-Date -Format HH:mm:ss.fff) $text" }

# Monitors in physical pixels, from uwz-display.exe: Device, Bounds, Work, Dpi, Primary.
function Get-Displays {
    $exe = Join-Path $PSScriptRoot 'uwz-display.exe'
    $displays = foreach ($line in (& $exe list)) {
        $f = $line -split ' '
        [pscustomobject]@{
            Device = $f[0]
            Bounds = @{ Left = [int]$f[1]; Top = [int]$f[2]; Right = [int]$f[3]; Bottom = [int]$f[4] }
            Work = @{ Left = [int]$f[5]; Top = [int]$f[6]; Right = [int]$f[7]; Bottom = [int]$f[8] }
            Dpi = [int]$f[9]; Primary = $f[10] -eq '1'
        }
    }
    $displays = @($displays | Sort-Object Device)
    [Uwz]::VX = ($displays | ForEach-Object { $_.Bounds.Left } | Measure-Object -Minimum).Minimum
    [Uwz]::VY = ($displays | ForEach-Object { $_.Bounds.Top } | Measure-Object -Minimum).Minimum
    [Uwz]::VW = ($displays | ForEach-Object { $_.Bounds.Right } | Measure-Object -Maximum).Maximum - [Uwz]::VX
    [Uwz]::VH = ($displays | ForEach-Object { $_.Bounds.Bottom } | Measure-Object -Maximum).Maximum - [Uwz]::VY
    $displays
}

# Registry value names are display devices such as \\.\DISPLAY1, which the
# PowerShell registry provider mishandles; use the .NET API.
$gridKey = 'HKEY_CURRENT_USER\Software\UltraWTiling\Displays'
function Set-Grid($display, $columns, $rows) { [Microsoft.Win32.Registry]::SetValue($gridKey, $display.Device, "$columns,$rows") }
function Get-Grid($display) { [Microsoft.Win32.Registry]::GetValue($gridKey, $display.Device, $null) }

# Each test window is its own process, as a real app would be. Its title gets
# "[typed]" if the app ever receives characters and "{menu}" each time its
# menu bar is activated.
function New-TestWindow($title, $width, $height, [switch]$Unaware) {
    $exe = Join-Path $PSScriptRoot 'uwz-testwin.exe'
    $arguments = @("`"$title`"", $width, $height)
    if ($Unaware) { $arguments += 'unaware' }
    $process = Start-Process $exe -ArgumentList $arguments -PassThru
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

# The cell rectangle exactly as Ultra-W Tiling computes it.
function Cell($area, $columns, $rows, $column, $row, $span = 1, $rowSpan = 1) {
    $width = $area.Right - $area.Left
    $height = $area.Bottom - $area.Top
    $x = { param($i) $area.Left + [Math]::Round($width * $i / $columns, [MidpointRounding]::AwayFromZero) }
    $y = { param($i) $area.Top + [Math]::Round($height * $i / $rows, [MidpointRounding]::AwayFromZero) }
    @{ Left = & $x $column; Top = & $y $row; Right = & $x ($column + $span); Bottom = & $y ($row + $rowSpan) }
}

function Center($cell) {
    @([int][Math]::Floor(($cell.Left + $cell.Right) / 2), [int][Math]::Floor(($cell.Top + $cell.Bottom) / 2))
}

function Shot($name, $area) {
    $width = $area.Right - $area.Left
    $height = $area.Bottom - $area.Top
    $bitmap = New-Object System.Drawing.Bitmap $width, $height
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $dc = $graphics.GetHdc()
    [Uwz]::CaptureScreen($dc, $area.Left, $area.Top, $width, $height)
    $graphics.ReleaseHdc($dc)
    $bitmap.Save((Join-Path $ShotDir "$name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $graphics.Dispose(); $bitmap.Dispose()
}

function Record($name, $pass, $actual, $expected, $note = '') {
    [void]$results.Add([pscustomobject]@{ Test = $name; Pass = [bool]$pass; Actual = "$actual"; Expected = "$expected"; Note = $note })
}

function Check($name, $window, $expected, $note = '', $tolerance = 2) {
    Start-Sleep -Milliseconds 500
    $r = [Uwz]::Frame($window.Handle)
    $ok = ([Math]::Abs($r.Left - $expected.Left) -le $tolerance) -and ([Math]::Abs($r.Top - $expected.Top) -le $tolerance) -and
          ([Math]::Abs($r.Right - $expected.Right) -le $tolerance) -and ([Math]::Abs($r.Bottom - $expected.Bottom) -le $tolerance)
    Record $name $ok "$($r.Left),$($r.Top),$($r.Right),$($r.Bottom)" "$($expected.Left),$($expected.Top),$($expected.Right),$($expected.Bottom)" $note
}

# Press on the title bar (80 px in from the left, half the caption height
# down) and start moving.
function Start-Drag($window) {
    $r = [Uwz]::Frame($window.Handle)
    $x = $r.Left + 80
    $y = $r.Top + 14
    [Uwz]::MoveTo($x, $y)
    [Uwz]::Down($x, $y)
    [Uwz]::Glide($x, $y, $x + 40, $y + 30, 6)
    @(($x + 40), ($y + 30))
}

function Show-Results {
    $results | Format-Table -AutoSize -Wrap | Out-String -Width 240
    $passed = @($results | Where-Object Pass).Count
    "PASSED $passed of $($results.Count)"
}
