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
. (Join-Path $PSScriptRoot 'common.ps1')
Set-Content $progress "start $(Get-Date -Format o)"

# Everything here runs on the primary display.
$display = Get-Displays | Where-Object Primary | Select-Object -First 1
$work = $display.Work
$screen = $display.Bounds

$tall = New-TestWindow 'UWZ Tall chat' 420 760
$wide = New-TestWindow 'UWZ Wide editor' 1100 520
$square = New-TestWindow 'UWZ Square viewer' 560 560
try {
    Step 'test 1'
    # 1. Alt pressed mid-drag, released with Alt held: snaps into one cell.
    Set-Grid $display 4 1
    Place $wide 200 150 1100 520
    $from = Start-Drag $wide
    [Uwz]::Key($VK.Alt, $false)
    $target = Cell $work 4 1 2 0
    $to = Center $target
    [Uwz]::Glide($from[0], $from[1], $to[0], $to[1], 25)
    Start-Sleep -Milliseconds 250
    Shot '1-alt-preview' $screen
    [Uwz]::Up($to[0], $to[1])
    [Uwz]::Key($VK.Alt, $true)
    Check 'Alt mid-drag snaps wide window into column 3 of 4' $wide $target

    Step 'test 2'
    # 2. Alt pressed, then released before the drop: a plain move, no snap.
    Place $square 300 200 560 560
    $before = [Uwz]::Frame($square.Handle)
    $from = Start-Drag $square
    [Uwz]::Key($VK.Alt, $false)
    $to = Center (Cell $work 4 1 1 0)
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
    $first = Center (Cell $work 4 1 0 0)
    [Uwz]::Glide($from[0], $from[1], $first[0], $first[1], 15)
    [Uwz]::Key($VK.Shift, $false)
    $last = Center (Cell $work 4 1 2 0)
    [Uwz]::Glide($first[0], $first[1], $last[0], $last[1], 20)
    Start-Sleep -Milliseconds 250
    Shot '3-shift-span' $screen
    [Uwz]::Up($last[0], $last[1])
    [Uwz]::Key($VK.Shift, $true)
    [Uwz]::Key($VK.Alt, $true)
    Check 'Alt+Shift spans the tall window over columns 1-3' $tall (Cell $work 4 1 0 0 3 1)

    Step 'test 4'
    # 4. A adds rows mid-drag; the drop lands in a row cell.
    Place $square 300 200 560 560
    $from = Start-Drag $square
    [Uwz]::Key($VK.Alt, $false)
    [Uwz]::Tap($VK.A)
    [Uwz]::Tap($VK.A)
    $target = Cell $work 4 3 1 1
    $to = Center $target
    [Uwz]::Glide($from[0], $from[1], $to[0], $to[1], 20)
    Start-Sleep -Milliseconds 250
    Shot '4-rows' $screen
    [Uwz]::Up($to[0], $to[1])
    [Uwz]::Key($VK.Alt, $true)
    Record 'A twice mid-drag sets 3 rows' ((Get-Grid $display) -eq '4,3') (Get-Grid $display) '4,3'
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
    $target = Cell $work 5 2 4 1
    $to = Center $target
    [Uwz]::Glide($from[0], $from[1], $to[0], $to[1], 20)
    Start-Sleep -Milliseconds 250
    Shot '5-columns-banner' $screen
    [Uwz]::Up($to[0], $to[1])
    [Uwz]::Key($VK.Alt, $true)
    Record 'C, C, X, Z mid-drag gives 5 columns x 2 rows' ((Get-Grid $display) -eq '5,2') (Get-Grid $display) '5,2'
    Check 'Wide window snaps into column 5, row 2 of 5x2' $wide $target

    Step 'test 6'
    # 6. Shift spans a rectangle over columns and rows.
    Place $tall 200 150 420 760
    $from = Start-Drag $tall
    [Uwz]::Key($VK.Alt, $false)
    $first = Center (Cell $work 5 2 1 0)
    [Uwz]::Glide($from[0], $from[1], $first[0], $first[1], 15)
    [Uwz]::Key($VK.Shift, $false)
    $last = Center (Cell $work 5 2 3 1)
    [Uwz]::Glide($first[0], $first[1], $last[0], $last[1], 20)
    [Uwz]::Up($last[0], $last[1])
    [Uwz]::Key($VK.Shift, $true)
    [Uwz]::Key($VK.Alt, $true)
    Check 'Alt+Shift spans a 3x2 rectangle of cells' $tall (Cell $work 5 2 1 0 3 2)

    Step 'test 7'
    # 7. The A/Z/C/X presses never reached the dragged apps.
    $titles = @($tall, $wide, $square) | ForEach-Object { (Get-Process -Id $_.Process.Id).MainWindowTitle }
    $clean = -not ($titles -match '\[|\{menu\}')
    Record 'Grid keys never reach the dragged app, Alt never opens its menu bar' $clean ($titles -join ' | ') 'no [typed] or {menu} suffix'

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
    Shot '9-hotkey-banner' $screen
    Record 'Ctrl+Alt+6 sets 6 columns' ((Get-Grid $display) -eq '6,2') (Get-Grid $display) '6,2'

    Start-Sleep -Milliseconds 1800
    Shot '10-final' $screen
} catch {
    Step "FAILED: $_ at $($_.InvocationInfo.PositionMessage)"
    throw
} finally {
    Step 'cleanup'
    foreach ($w in @($tall, $wide, $square)) { if ($w) { Stop-Process -Id $w.Process.Id -Force -ErrorAction SilentlyContinue } }
    Set-Grid $display 3 1
}

Show-Results
