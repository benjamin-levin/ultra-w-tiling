# SPDX-FileCopyrightText: 2026 Powerhouse
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Builds Ultra-W Tiling on Windows (x64). Output: windows\dist\UltraWTiling.exe
# plus the test helpers. Run from anywhere:
#
#   powershell -ExecutionPolicy Bypass -File windows\build.ps1
#
# It uses the first compiler it finds: zig, clang++ or g++ (MinGW-w64, for
# example from MSYS2) on PATH, or a Zig it downloaded earlier. With none, it
# downloads Zig (about 80 MB, no installer, no admin rights) into
# windows\.tools after checking it against ziglang.org's published SHA-256.
# -NoDownload turns that off.

param([switch]$NoDownload)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'  # Invoke-WebRequest is slow with the progress bar
$root = $PSScriptRoot
$dist = Join-Path $root 'dist'
$tools = Join-Path $root '.tools'
$zigVersion = '0.13.0'

function Find-Compiler {
    foreach ($name in 'zig', 'clang++', 'g++') {
        $command = Get-Command $name -ErrorAction SilentlyContinue
        if ($command) { return @{ Kind = $name; Path = $command.Source } }
    }
    $local = Join-Path $tools "zig-windows-x86_64-$zigVersion\zig.exe"
    if (Test-Path $local) { return @{ Kind = 'zig'; Path = $local } }
    return $null
}

function Get-Zig {
    $index = Invoke-RestMethod 'https://ziglang.org/download/index.json'
    $release = $index.$zigVersion.'x86_64-windows'
    if (-not $release) { throw "ziglang.org lists no Windows x64 build of Zig $zigVersion" }
    New-Item -ItemType Directory -Force $tools | Out-Null
    $zip = Join-Path $tools "zig-$zigVersion.zip"
    Write-Host "Downloading Zig $zigVersion from $($release.tarball)"
    Invoke-WebRequest $release.tarball -OutFile $zip -UseBasicParsing
    $hash = (Get-FileHash $zip -Algorithm SHA256).Hash
    if ($hash -ne $release.shasum.ToUpper()) {
        Remove-Item $zip
        throw "Zig download failed its checksum (got $hash, expected $($release.shasum))"
    }
    Expand-Archive $zip -DestinationPath $tools -Force
    Remove-Item $zip
    @{ Kind = 'zig'; Path = (Join-Path $tools "zig-windows-x86_64-$zigVersion\zig.exe") }
}

# Started by double-click (build.cmd or Run with PowerShell from Explorer):
# keep the window open at the end so the result can be read.
function Test-StartedFromExplorer {
    try {
        $id = $PID
        for ($i = 0; $i -lt 2; $i++) {
            $id = (Get-CimInstance Win32_Process -Filter "ProcessId=$id").ParentProcessId
            if ((Get-Process -Id $id -ErrorAction Stop).ProcessName -eq 'explorer') { return $true }
        }
    } catch {}
    $false
}
$pauseAtEnd = Test-StartedFromExplorer

try {
    $compiler = Find-Compiler
    if (-not $compiler) {
        if ($NoDownload) { throw 'No C++ compiler found (zig, clang++ or g++). Install one, or run without -NoDownload.' }
        $compiler = Get-Zig
    }
    Write-Host "Compiler: $($compiler.Path)"
    if ($compiler.Kind -eq 'zig') {
        Write-Host 'The first build with Zig also compiles its C++ runtime; warnings from files under zig\lib are expected.'
    }

    # zig c++ is clang with its own MinGW-w64 headers and libraries; clang++ and
    # g++ from MinGW-w64 take the same flags.
    $prefix = if ($compiler.Kind -eq 'zig') { @('c++', '-target', 'x86_64-windows-gnu') } else { @() }
    $common = $prefix + @('-O2', '-std=c++20')
    $gui = $common + @('-fno-exceptions', '-fno-rtti', '-Wl,--subsystem,windows')
    $static = if ($compiler.Kind -eq 'g++') { @('-static') } else { @() }  # no MinGW DLLs to ship

    function Build($output, $source, $flags, $libraries) {
        $arguments = $flags + $static + @('-o', (Join-Path $dist $output), (Join-Path $root $source)) + ($libraries | ForEach-Object { "-l$_" })
        & $compiler.Path @arguments
        if ($LASTEXITCODE -ne 0) { throw "building $output failed" }
    }

    New-Item -ItemType Directory -Force $dist | Out-Null
    Build 'UltraWTiling.exe' 'src\ultrawtiling.cpp' ($gui + @('-Wall', '-Wextra', '-Wno-unused-parameter')) @('user32', 'gdi32', 'shell32', 'dwmapi', 'advapi32')
    # Test helpers used by tests\e2e*.ps1.
    Build 'uwz-testwin.exe' 'tests\testwin.cpp' $gui @('user32', 'gdi32', 'shell32')
    Build 'uwz-display.exe' 'tests\display.cpp' ($common + @('-municode')) @('user32', 'shcore')

    # Zig on Windows also writes debug databases and import libraries; keep only the programs.
    Get-ChildItem $dist -Include *.pdb, *.lib -Recurse | Remove-Item
    Write-Host "Built $(Join-Path $dist 'UltraWTiling.exe')"
} catch {
    Write-Host "Build failed: $_" -ForegroundColor Red
    $failed = $true
} finally {
    if ($pauseAtEnd) { Read-Host 'Press Enter to close' | Out-Null }
}
if ($failed) { exit 1 }
