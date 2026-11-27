# SPDX-FileCopyrightText: 2026 Powerhouse
# SPDX-License-Identifier: GPL-2.0-or-later
#
# End-to-end tests for multiple monitors, display scaling, the Alt key after a
# drag, and the tray menu. Run on an interactive desktop with UltraWTiling.exe
# running, uwz-testwin.exe and uwz-display.exe next to this script.
#
#   e2e-displays.ps1 -Part main     monitors and scaling (two monitors with
#                                   different scales for full coverage), Alt
#                                   release, tray submenus, enables Start at
#                                   sign-in
#   e2e-displays.ps1 -Part signin   after signing out and in: the app started
#                                   by itself; disables Start at sign-in, Quit
#   e2e-displays.ps1 -Part tray     tray submenus only (for a single display)

param([string]$ShotDir = "$env:TEMP\uwz-shots", [ValidateSet('main', 'signin', 'tray')][string]$Part = 'main')

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $ShotDir | Out-Null
. (Join-Path $PSScriptRoot 'common.ps1')
Add-Content $progress "start $Part $(Get-Date -Format o)"

$displays = Get-Displays
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$app = Get-Process UltraWTiling -ErrorAction SilentlyContinue | Select-Object -First 1
$appWindow = [Uwz]::FindWindow('UltraWTilingMain', [NullString]::Value)

function MenuCount($window) { ([regex]::Matches([Uwz]::Title($window.Handle), '\{menu\}')).Count }

# ---------------------------------------------------------------- tray

function Show-TrayMenu {
    # Keep the icon on the taskbar rather than in the overflow.
    Get-ChildItem 'HKCU:\Control Panel\NotifyIconSettings' -ErrorAction SilentlyContinue |
        Where-Object { (Get-ItemProperty $_.PSPath).ExecutablePath -like '*UltraWTiling*' } |
        ForEach-Object { Set-ItemProperty $_.PSPath -Name IsPromoted -Value 1 -Type DWord }
    for ($i = 0; $i -lt 20; $i++) {
        $icon = [Uwz]::TrayIcon($appWindow, 1)
        if ($icon) { break }
        Start-Sleep -Milliseconds 250
    }
    if (-not $icon) { throw 'tray icon not found' }
    [Uwz]::Click([int](($icon.Left + $icon.Right) / 2), [int](($icon.Top + $icon.Bottom) / 2))
    $null = Wait-MenuItem '.'
}

function Wait-MenuItem($pattern) {
    for ($i = 0; $i -lt 30; $i++) {
        $item = [Uwz]::OpenMenuItems() | Where-Object { $_.Text -match $pattern } | Select-Object -First 1
        if ($item) { return $item }
        Start-Sleep -Milliseconds 100
    }
    throw "menu item matching '$pattern' not shown; open items: $(([Uwz]::OpenMenuItems() | ForEach-Object Text) -join ', ')"
}

# Click through a path of menu items with the mouse, e.g. 'DISPLAY2', 'Columns', '6 columns'.
function Select-Menu([string[]]$path) {
    foreach ($pattern in $path) {
        $item = Wait-MenuItem $pattern
        [Uwz]::Click([int](($item.Rect.Left + $item.Rect.Right) / 2), [int](($item.Rect.Top + $item.Rect.Bottom) / 2))
        Start-Sleep -Milliseconds 350
    }
    Start-Sleep -Milliseconds 400
}

function Close-Menus { for ($i = 0; $i -lt 3; $i++) { [Uwz]::Tap($VK.Esc) } }

function Test-TrayGrid {
    $primary = $displays | Where-Object Primary | Select-Object -First 1
    $screen = $primary.Bounds
    if ($displays.Count -gt 1) {
        $first = $displays[0]; $second = $displays[1]
        Set-Grid $first 3 1; Set-Grid $second 4 2

        Show-TrayMenu
        $labels = ([Uwz]::OpenMenuItems() | ForEach-Object Text) -join ' | '
        $want = "$($first.Device.Substring(4)).*1:3.*$($second.Device.Substring(4)).*2:4"
        Record 'Tray menu lists each display with its rows:columns' ($labels -match $want) $labels $want
        $null = Wait-MenuItem $second.Device.Substring(4)
        Select-Menu @("^$($second.Device.Substring(4))", '^Columns', '^6 columns')
        Shot 'tray-1-after-click' $screen
        Record "Clicking $($second.Device.Substring(4)) > Columns > 6 columns sets 6 columns there" ((Get-Grid $second) -eq '6,2') (Get-Grid $second) '6,2'
        Record 'The other display keeps its grid' ((Get-Grid $first) -eq '3,1') (Get-Grid $first) '3,1'

        Show-TrayMenu
        Select-Menu @("^$($first.Device.Substring(4))", '^Rows', '^2 rows')
        Record "Clicking $($first.Device.Substring(4)) > Rows > 2 rows sets 2 rows there" ((Get-Grid $first) -eq '3,2') (Get-Grid $first) '3,2'

        # The submenus show the new values, checked.
        Show-TrayMenu
        $null = Select-Menu @("^$($second.Device.Substring(4))", '^Columns')
        $checked = ([Uwz]::OpenMenuItems() | Where-Object Checked | ForEach-Object Text) -join ', '
        Shot 'tray-2-submenu' $screen
        Close-Menus
        Record 'Columns submenu checks the current count' ($checked -match '6 columns') $checked '6 columns checked'
    } else {
        $only = $displays[0]
        Set-Grid $only 3 1
        Show-TrayMenu
        Select-Menu @('^Columns', '^5 columns')
        Record 'Single display: clicking Columns > 5 columns sets 5 columns' ((Get-Grid $only) -eq '5,1') (Get-Grid $only) '5,1'
        Show-TrayMenu
        Select-Menu @('^Rows', '^3 rows')
        Record 'Single display: clicking Rows > 3 rows sets 3 rows' ((Get-Grid $only) -eq '5,3') (Get-Grid $only) '5,3'
        Show-TrayMenu
        Select-Menu @('^Rows')
        $checked = ([Uwz]::OpenMenuItems() | Where-Object Checked | ForEach-Object Text) -join ', '
        Shot 'tray-single-rows' $screen
        Close-Menus
        Record 'Rows submenu checks the current count' ($checked -match '3 rows') $checked '3 rows checked'
    }
}

# ---------------------------------------------------------------- parts

$windows = @()
try {
    if (-not $app) { throw 'UltraWTiling.exe is not running' }

    if ($Part -eq 'main') {
        if ($displays.Count -lt 2) { throw "needs two monitors, found $($displays.Count)" }
        $d1 = $displays[0]; $d2 = $displays[1]
        Record 'Monitors under test' $true (($displays | ForEach-Object { "$($_.Device.Substring(4)) $($_.Bounds.Right - $_.Bounds.Left)x$($_.Bounds.Bottom - $_.Bounds.Top) at $([int]($_.Dpi * 100 / 96))%" }) -join '; ') 'two'
        Set-Grid $d1 3 1
        Set-Grid $d2 4 2

        $aware = New-TestWindow 'UWZ DPI-aware app' 900 600
        $unaware = New-TestWindow 'UWZ DPI-unaware app' 600 400 -Unaware
        $windows = @($aware, $unaware)

        Step 'M1 snap on the first display'
        Place $aware ($d1.Work.Left + 150) ($d1.Work.Top + 120) 900 600
        $from = Start-Drag $aware
        [Uwz]::Key($VK.Alt, $false)
        $target = Cell $d1.Work 3 1 1 0
        $to = Center $target
        [Uwz]::Glide($from[0], $from[1], $to[0], $to[1], 25)
        [Uwz]::Up($to[0], $to[1])
        Start-Sleep -Milliseconds 800   # Alt held well after the drop
        [Uwz]::Key($VK.Alt, $true)
        Check "Snap on $($d1.Device.Substring(4)) at $([int]($d1.Dpi * 100 / 96))% into column 2 of 3" $aware $target

        Step 'M2 drag the aware app onto the second display'
        Place $aware ($d1.Work.Left + 150) ($d1.Work.Top + 120) 900 600
        $from = Start-Drag $aware
        [Uwz]::Key($VK.Alt, $false)
        $target = Cell $d2.Work 4 2 2 1
        $to = Center $target
        [Uwz]::Glide($from[0], $from[1], $to[0], $to[1], 50)
        Start-Sleep -Milliseconds 300
        Shot 'm2-overlay-second-display' $d2.Bounds
        [Uwz]::Up($to[0], $to[1])
        [Uwz]::Key($VK.Alt, $true)
        Check "DPI-aware app dragged to $($d2.Device.Substring(4)) at $([int]($d2.Dpi * 100 / 96))% snaps into column 3, row 2 of 4x2" $aware $target

        Step 'M3 drag the unaware app across and span'
        Place $unaware ($d1.Work.Left + 200) ($d1.Work.Top + 200) 750 500
        $from = Start-Drag $unaware
        [Uwz]::Key($VK.Alt, $false)
        $first = Center (Cell $d2.Work 4 2 0 0)
        [Uwz]::Glide($from[0], $from[1], $first[0], $first[1], 50)
        [Uwz]::Key($VK.Shift, $false)
        $last = Center (Cell $d2.Work 4 2 1 1)
        [Uwz]::Glide($first[0], $first[1], $last[0], $last[1], 20)
        Start-Sleep -Milliseconds 300
        Shot 'm3-span-second-display' $d2.Bounds
        [Uwz]::Up($last[0], $last[1])
        [Uwz]::Key($VK.Shift, $true)
        [Uwz]::Key($VK.Alt, $true)
        Check "DPI-unaware app dragged to $($d2.Device.Substring(4)) spans a 2x2 block" $unaware (Cell $d2.Work 4 2 0 0 2 2) 'within 4 px: Windows rounds a DPI-unaware window whose hidden border sits on the other display' 4

        Step 'M3b unaware app into an inner cell'
        $from = Start-Drag $unaware
        [Uwz]::Key($VK.Alt, $false)
        $target = Cell $d2.Work 4 2 2 0
        $to = Center $target
        [Uwz]::Glide($from[0], $from[1], $to[0], $to[1], 25)
        [Uwz]::Up($to[0], $to[1])
        [Uwz]::Key($VK.Alt, $true)
        Check "DPI-unaware app snaps into column 3, row 1 on $($d2.Device.Substring(4))" $unaware $target

        Step 'M4 drag the unaware app back'
        $from = Start-Drag $unaware
        [Uwz]::Key($VK.Alt, $false)
        $target = Cell $d1.Work 3 1 0 0
        $to = Center $target
        [Uwz]::Glide($from[0], $from[1], $to[0], $to[1], 50)
        [Uwz]::Up($to[0], $to[1])
        [Uwz]::Key($VK.Alt, $true)
        Check "DPI-unaware app dragged back to $($d1.Device.Substring(4)) snaps into column 1" $unaware $target

        Step 'M5 A on the second display only'
        $from = Start-Drag $aware
        [Uwz]::Key($VK.Alt, $false)
        $mid = Center (Cell $d2.Work 4 2 3 0)
        [Uwz]::Glide($from[0], $from[1], $mid[0], $mid[1], 20)
        [Uwz]::Tap($VK.A)
        $target = Cell $d2.Work 4 3 3 2
        $to = Center $target
        [Uwz]::Glide($mid[0], $mid[1], $to[0], $to[1], 20)
        Start-Sleep -Milliseconds 300
        Shot 'm5-banner-second-display' $d2.Bounds
        [Uwz]::Up($to[0], $to[1])
        [Uwz]::Key($VK.Alt, $true)
        Record "A over $($d2.Device.Substring(4)) adds a row there only" (((Get-Grid $d2) -eq '4,3') -and ((Get-Grid $d1) -eq '3,1')) "$(Get-Grid $d1) / $(Get-Grid $d2)" '3,1 / 4,3'
        Check "Snap into column 4, row 3 of 4x3 on $($d2.Device.Substring(4))" $aware $target

        Step 'R alt release'
        $titles = ($windows | ForEach-Object { [Uwz]::Title($_.Handle) }) -join ' | '
        Record 'No Alt-drag above opened a menu bar or typed into the app' (-not ($titles -match '\{menu\}|\[')) $titles 'no {menu} or [typed]'

        # Control: a plain Alt tap still activates the menu bar.
        Place $aware ($d1.Work.Left + 150) ($d1.Work.Top + 120) 900 600
        $before = MenuCount $aware
        [Uwz]::Tap($VK.Alt)
        Start-Sleep -Milliseconds 400
        $after = MenuCount $aware
        [Uwz]::Tap($VK.Esc)
        Record 'Control: a plain Alt tap still opens the menu bar' ($after -eq $before + 1) $after ($before + 1)

        # Alt pressed during a drag and released before the drop.
        $before = MenuCount $aware
        $from = Start-Drag $aware
        [Uwz]::Key($VK.Alt, $false)
        [Uwz]::Glide($from[0], $from[1], $from[0] + 200, $from[1] + 60, 15)
        [Uwz]::Key($VK.Alt, $true)
        [Uwz]::Glide($from[0] + 200, $from[1] + 60, $from[0] + 220, $from[1] + 70, 3)
        [Uwz]::Up($from[0] + 220, $from[1] + 70)
        Start-Sleep -Milliseconds 400
        Record 'Alt released mid-drag does not open the menu bar' ((MenuCount $aware) -eq $before) (MenuCount $aware) $before

        # Alt-drag snap, Alt released a second later.
        $from = Start-Drag $aware
        [Uwz]::Key($VK.Alt, $false)
        $to = Center (Cell $d1.Work 3 1 2 0)
        [Uwz]::Glide($from[0], $from[1], $to[0], $to[1], 20)
        [Uwz]::Up($to[0], $to[1])
        Start-Sleep -Milliseconds 1000
        [Uwz]::Key($VK.Alt, $true)
        Start-Sleep -Milliseconds 400
        Record 'Alt released 1 s after a snap does not open the menu bar' ((MenuCount $aware) -eq $before) (MenuCount $aware) $before

        # And the next plain Alt tap works again.
        [Uwz]::Tap($VK.Alt)
        Start-Sleep -Milliseconds 400
        $after = MenuCount $aware
        [Uwz]::Tap($VK.Esc)
        Record 'A plain Alt tap after the drags opens the menu bar again' ($after -eq $before + 1) $after ($before + 1)
        foreach ($w in $windows) { Stop-Process -Id $w.Process.Id -Force -ErrorAction SilentlyContinue }
        $windows = @()

        Step 'T tray'
        Test-TrayGrid

        Step 'S start at sign-in'
        Remove-ItemProperty $runKey -Name UltraWTiling -ErrorAction SilentlyContinue
        Show-TrayMenu
        Select-Menu @('^Start at sign-in')
        $value = (Get-ItemProperty $runKey -ErrorAction SilentlyContinue).UltraWTiling
        $exe = "`"$($app.Path)`""
        Record 'Clicking Start at sign-in adds the Run entry' ($value -eq $exe) $value $exe
        Show-TrayMenu
        $item = Wait-MenuItem '^Start at sign-in'
        Close-Menus
        Record 'Start at sign-in shows as checked' $item.Checked $item.Checked $true
    }

    if ($Part -eq 'signin') {
        $boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
        $parent = Get-Process -Id (Get-CimInstance Win32_Process -Filter "ProcessId=$($app.Id)").ParentProcessId -ErrorAction SilentlyContinue
        Record 'After sign-in the app is running, started by Explorer from the Run entry' (($app.StartTime -gt $boot) -and ($parent.ProcessName -eq 'explorer')) "started $($app.StartTime) by $($parent.ProcessName); boot $boot" 'after boot, by explorer'
        Test-TrayGrid
        Show-TrayMenu
        Select-Menu @('^Start at sign-in')
        $value = (Get-ItemProperty $runKey -ErrorAction SilentlyContinue).UltraWTiling
        Record 'Clicking Start at sign-in again removes the Run entry' ($null -eq $value) "$value" '(none)'
        Show-TrayMenu
        Select-Menu @('^Quit')
        Start-Sleep -Milliseconds 1500
        $running = Get-Process -Id $app.Id -ErrorAction SilentlyContinue
        Record 'Quit closes the app and removes its icon' ((-not $running) -and -not [Uwz]::TrayIcon($appWindow, 1)) "running=$([bool]$running)" 'exited'
    }

    if ($Part -eq 'tray') { Test-TrayGrid }
} catch {
    Step "FAILED: $_ at $($_.InvocationInfo.PositionMessage)"
    Record "Aborted: $_" $false '' ''
} finally {
    Step 'cleanup'
    Close-Menus
    foreach ($w in $windows) { Stop-Process -Id $w.Process.Id -Force -ErrorAction SilentlyContinue }
    foreach ($d in $displays) { Set-Grid $d 3 1 }
}

Show-Results
