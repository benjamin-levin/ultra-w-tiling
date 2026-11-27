// SPDX-FileCopyrightText: 2026 Powerhouse
// SPDX-License-Identifier: GPL-2.0-or-later
//
// Display helper for tests/e2e.ps1: list monitors, set a monitor's mode, and
// set its scaling (the Settings > Display > Scale value) without signing out.
//
//   uwz-display list
//   uwz-display modes \\.\DISPLAY2
//   uwz-display mode \\.\DISPLAY2 1600 900
//   uwz-display scale \\.\DISPLAY2 150

#ifndef UNICODE
#define UNICODE
#endif
#undef WINVER
#undef _WIN32_WINNT
#define WINVER 0x0A00
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <shellscalingapi.h>

#include <cstdio>
#include <cwchar>
#include <vector>

namespace {

// Undocumented, used by the Settings app: scale steps relative to the
// display's recommended scale.
constexpr int kGetDpiScale = -3;
constexpr int kSetDpiScale = -4;
constexpr int kScales[] = {100, 125, 150, 175, 200, 225, 250, 300, 350, 400, 450, 500};

struct GetScale {
    DISPLAYCONFIG_DEVICE_INFO_HEADER header;
    int minimum;
    int current;
    int maximum;
};

struct SetScale {
    DISPLAYCONFIG_DEVICE_INFO_HEADER header;
    int relative;
};

bool sourceFor(const wchar_t *device, LUID *adapter, UINT32 *source) {
    UINT32 pathCount = 0;
    UINT32 modeCount = 0;
    GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &pathCount, &modeCount);
    std::vector<DISPLAYCONFIG_PATH_INFO> paths(pathCount);
    std::vector<DISPLAYCONFIG_MODE_INFO> modes(modeCount);
    if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &pathCount, paths.data(), &modeCount, modes.data(), nullptr) != 0) {
        return false;
    }
    for (UINT32 i = 0; i < pathCount; ++i) {
        DISPLAYCONFIG_SOURCE_DEVICE_NAME name{};
        name.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME;
        name.header.size = sizeof(name);
        name.header.adapterId = paths[i].sourceInfo.adapterId;
        name.header.id = paths[i].sourceInfo.id;
        if (DisplayConfigGetDeviceInfo(&name.header) == 0 && _wcsicmp(name.viewGdiDeviceName, device) == 0) {
            *adapter = paths[i].sourceInfo.adapterId;
            *source = paths[i].sourceInfo.id;
            return true;
        }
    }
    return false;
}

int scaleIndex(int percent) {
    for (int i = 0; i < static_cast<int>(sizeof(kScales) / sizeof(kScales[0])); ++i) {
        if (kScales[i] == percent) {
            return i;
        }
    }
    return -1;
}

int setScale(const wchar_t *device, int percent) {
    LUID adapter;
    UINT32 source;
    const int wanted = scaleIndex(percent);
    if (wanted < 0 || !sourceFor(device, &adapter, &source)) {
        fwprintf(stderr, L"no such display or scale\n");
        return 1;
    }
    GetScale get{};
    get.header.type = static_cast<DISPLAYCONFIG_DEVICE_INFO_TYPE>(kGetDpiScale);
    get.header.size = sizeof(get);
    get.header.adapterId = adapter;
    get.header.id = source;
    if (DisplayConfigGetDeviceInfo(&get.header) != 0) {
        fwprintf(stderr, L"cannot read the scale\n");
        return 1;
    }
    const int recommended = -get.minimum;  // index of the recommended scale
    SetScale set{};
    set.header.type = static_cast<DISPLAYCONFIG_DEVICE_INFO_TYPE>(kSetDpiScale);
    set.header.size = sizeof(set);
    set.header.adapterId = adapter;
    set.header.id = source;
    set.relative = wanted - recommended;
    if (set.relative < get.minimum || set.relative > get.maximum) {
        fwprintf(stderr, L"%d%% is outside this display's range\n", percent);
        return 1;
    }
    const LONG status = DisplayConfigSetDeviceInfo(&set.header);
    wprintf(L"scale %ls -> %d%% (status %ld)\n", device, percent, status);
    return status == 0 ? 0 : 1;
}

int setMode(const wchar_t *device, int width, int height) {
    DEVMODEW mode{};
    mode.dmSize = sizeof(mode);
    mode.dmPelsWidth = width;
    mode.dmPelsHeight = height;
    mode.dmFields = DM_PELSWIDTH | DM_PELSHEIGHT;
    const LONG status = ChangeDisplaySettingsExW(device, &mode, nullptr, CDS_UPDATEREGISTRY, nullptr);
    wprintf(L"mode %ls -> %dx%d (status %ld)\n", device, width, height, status);
    return status == DISP_CHANGE_SUCCESSFUL ? 0 : 1;
}

BOOL CALLBACK printMonitor(HMONITOR monitor, HDC, LPRECT, LPARAM) {
    MONITORINFOEXW info{};
    info.cbSize = sizeof(info);
    GetMonitorInfoW(monitor, &info);
    UINT dpiX = 96;
    UINT dpiY = 96;
    GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &dpiX, &dpiY);
    const RECT &b = info.rcMonitor;
    const RECT &w = info.rcWork;
    wprintf(L"%ls %ld %ld %ld %ld %ld %ld %ld %ld %u %d\n", info.szDevice, b.left, b.top, b.right, b.bottom, w.left,
            w.top, w.right, w.bottom, dpiX, (info.dwFlags & MONITORINFOF_PRIMARY) ? 1 : 0);
    return TRUE;
}

}  // namespace

int wmain(int argc, wchar_t **argv) {
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    if (argc >= 2 && wcscmp(argv[1], L"list") == 0) {
        // device, bounds (l t r b), work area (l t r b), dpi, primary
        EnumDisplayMonitors(nullptr, nullptr, printMonitor, 0);
        return 0;
    }
    if (argc == 3 && wcscmp(argv[1], L"modes") == 0) {
        DEVMODEW mode{};
        mode.dmSize = sizeof(mode);
        for (DWORD i = 0; EnumDisplaySettingsW(argv[2], i, &mode); ++i) {
            wprintf(L"%lux%lu ", mode.dmPelsWidth, mode.dmPelsHeight);
        }
        wprintf(L"\n");
        return 0;
    }
    if (argc == 5 && wcscmp(argv[1], L"mode") == 0) {
        return setMode(argv[2], _wtoi(argv[3]), _wtoi(argv[4]));
    }
    if (argc == 4 && wcscmp(argv[1], L"scale") == 0) {
        return setScale(argv[2], _wtoi(argv[3]));
    }
    fwprintf(stderr, L"usage: uwz-display list | mode DEVICE W H | scale DEVICE PERCENT\n");
    return 2;
}
