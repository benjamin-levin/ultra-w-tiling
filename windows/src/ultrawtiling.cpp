// SPDX-FileCopyrightText: 2026 Powerhouse
// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ultra-W Tiling for Windows: a tray app that snaps windows into a per-display
// grid of columns and rows, matching the Linux (KWin) and macOS versions.
//
//   Alt while dragging a window   preview the cell under the pointer
//   release with Alt held         snap into it (release Alt first to cancel)
//   Shift (with Alt)              span from where Shift was pressed
//   A / Z (with Alt, mid-drag)    add / remove a row on that display
//   C / X (with Alt, mid-drag)    add / remove a column on that display
//   Ctrl+Alt+1..8                 set the column count of the active display
//
// Each display keeps its own columns and rows (1 to 12) in
// HKCU\Software\UltraWTiling\Displays.

#ifndef UNICODE
#define UNICODE
#endif
#define WIN32_LEAN_AND_MEAN
#undef WINVER
#undef _WIN32_WINNT
#define WINVER 0x0A00  // Windows 10: per-monitor DPI APIs
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <dwmapi.h>
#include <shellapi.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cwchar>
#include <set>
#include <string>
#include <vector>

namespace {

constexpr wchar_t kMainClass[] = L"UltraWTilingMain";
constexpr wchar_t kOverlayClass[] = L"UltraWTilingOverlay";
constexpr wchar_t kBannerClass[] = L"UltraWTilingBanner";
constexpr wchar_t kRegistryRoot[] = L"Software\\UltraWTiling";
constexpr wchar_t kRunKey[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunValue[] = L"UltraWTiling";

constexpr int kMaxCount = 12;
constexpr int kDefaultColumns = 3;
constexpr int kMinDragDistance = 8;
constexpr ULONG_PTR kInjectedTag = 0x55575a54;  // "UWZT": our own synthetic keys

constexpr UINT WM_TRAY = WM_APP + 1;
constexpr UINT WM_APP_LAYOUT_KEY = WM_APP + 2;  // wParam = virtual key
constexpr UINT WM_APP_SNAP = WM_APP + 3;

constexpr UINT_PTR kTimerDrag = 1;
constexpr UINT_PTR kTimerIcon = 2;
constexpr UINT_PTR kTimerBanner = 3;
constexpr UINT_PTR kTimerSnapCheck = 4;

constexpr UINT kMenuQuit = 1;
constexpr UINT kMenuStartup = 2;
constexpr UINT kMenuColumnsBase = 1000;  // + display index * 100 + count
constexpr UINT kMenuRowsBase = 3000;

struct Layout {
    int columns = kDefaultColumns;
    int rows = 1;
};

struct Cell {
    int column = 0;
    int row = 0;
};

struct Selection {
    RECT area{};
    Layout layout;
    int column = 0;
    int span = 1;
    int row = 0;
    int rowSpan = 1;
};

struct Drag {
    bool active = false;
    bool resizing = false;
    bool hitKnown = false;  // the hit test told move from resize
    HWND window = nullptr;
    RECT startRect{};       // last seen window rectangle
    HMONITOR lastMonitor = nullptr;
    POINT startPoint{};
    bool spanActive = false;
    HMONITOR spanMonitor = nullptr;
    Cell spanStart;
    Selection selection;
    bool selectionValid = false;
};

HINSTANCE g_instance;
HWND g_main;
HWND g_overlay;
HWND g_banner;
HHOOK g_keyboardHook;
HWINEVENTHOOK g_moveHook;
HWINEVENTHOOK g_foregroundHook;
NOTIFYICONDATAW g_tray{};
HICON g_trayIcon;
std::wstring g_iconText;
Drag g_drag;
HWND g_lastForeground;
HWND g_snapWindow;  // last snap, checked again once the app settles
RECT g_snapTarget;
bool g_altUsedInDrag = false;
std::set<DWORD> g_swallowedKeyUps;
std::wstring g_bannerText;
FILE *g_log;

void log(const wchar_t *format, ...) {
    if (!g_log) {
        return;
    }
    SYSTEMTIME now;
    GetLocalTime(&now);
    fwprintf(g_log, L"%02d:%02d:%02d.%03d ", now.wHour, now.wMinute, now.wSecond, now.wMilliseconds);
    va_list args;
    va_start(args, format);
    vfwprintf(g_log, format, args);
    va_end(args);
    fputwc(L'\n', g_log);
    fflush(g_log);
}

void openLog() {
    wchar_t path[MAX_PATH];
    DWORD length = GetEnvironmentVariableW(L"LOCALAPPDATA", path, MAX_PATH);
    if (length == 0 || length >= MAX_PATH) {
        return;
    }
    std::wstring dir = std::wstring(path) + L"\\UltraWTiling";
    CreateDirectoryW(dir.c_str(), nullptr);
    g_log = _wfopen((dir + L"\\ultrawtiling.log").c_str(), L"w, ccs=UTF-8");
}

int clampCount(int value) {
    return std::clamp(value, 1, kMaxCount);
}

// ---------------------------------------------------------------- displays

struct Display {
    HMONITOR monitor;
    std::wstring device;  // \\.\DISPLAY1, the per-display settings key
    std::wstring name;    // DISPLAY1, shown to the user
    RECT work;
};

std::wstring shortName(const std::wstring &device) {
    size_t slash = device.find_last_of(L'\\');
    return slash == std::wstring::npos ? device : device.substr(slash + 1);
}

Display displayFor(HMONITOR monitor) {
    MONITORINFOEXW info{};
    info.cbSize = sizeof(info);
    GetMonitorInfoW(monitor, &info);
    return {monitor, info.szDevice, shortName(info.szDevice), info.rcWork};
}

BOOL CALLBACK collectMonitor(HMONITOR monitor, HDC, LPRECT, LPARAM data) {
    reinterpret_cast<std::vector<Display> *>(data)->push_back(displayFor(monitor));
    return TRUE;
}

std::vector<Display> allDisplays() {
    std::vector<Display> displays;
    EnumDisplayMonitors(nullptr, nullptr, collectMonitor, reinterpret_cast<LPARAM>(&displays));
    std::sort(displays.begin(), displays.end(), [](const Display &a, const Display &b) { return a.device < b.device; });
    return displays;
}

bool isShellWindow(HWND window) {
    wchar_t cls[64];
    if (!window || !GetClassNameW(window, cls, 64)) {
        return true;
    }
    return wcscmp(cls, L"Shell_TrayWnd") == 0 || wcscmp(cls, L"Shell_SecondaryTrayWnd") == 0 ||
           wcscmp(cls, L"NotifyIconOverflowWindow") == 0 || wcscmp(cls, L"TopLevelWindowForOverflowXamlIsland") == 0 ||
           wcscmp(cls, L"Progman") == 0 || wcscmp(cls, L"WorkerW") == 0 || wcscmp(cls, kMainClass) == 0;
}

// The active display is the one holding the last focused app window, so the
// tray menu still targets it after a click on the taskbar moves the focus.
HMONITOR activeMonitor() {
    if (g_lastForeground && IsWindow(g_lastForeground)) {
        return MonitorFromWindow(g_lastForeground, MONITOR_DEFAULTTONEAREST);
    }
    POINT cursor;
    GetCursorPos(&cursor);
    return MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
}

// ---------------------------------------------------------------- settings

Layout loadLayout(const std::wstring &device) {
    Layout layout;
    wchar_t value[32];
    DWORD size = sizeof(value);
    std::wstring key = std::wstring(kRegistryRoot) + L"\\Displays";
    if (RegGetValueW(HKEY_CURRENT_USER, key.c_str(), device.c_str(), RRF_RT_REG_SZ, nullptr, value, &size) == ERROR_SUCCESS) {
        int columns = 0;
        int rows = 0;
        if (swscanf(value, L"%d,%d", &columns, &rows) == 2) {
            layout.columns = clampCount(columns);
            layout.rows = clampCount(rows);
        }
    }
    return layout;
}

void saveLayout(const std::wstring &device, const Layout &layout) {
    wchar_t value[32];
    swprintf(value, 32, L"%d,%d", layout.columns, layout.rows);
    std::wstring key = std::wstring(kRegistryRoot) + L"\\Displays";
    RegSetKeyValueW(HKEY_CURRENT_USER, key.c_str(), device.c_str(), REG_SZ, value,
                    static_cast<DWORD>((wcslen(value) + 1) * sizeof(wchar_t)));
}

bool startsAtSignIn() {
    return RegGetValueW(HKEY_CURRENT_USER, kRunKey, kRunValue, RRF_RT_REG_SZ, nullptr, nullptr, nullptr) == ERROR_SUCCESS;
}

void setStartsAtSignIn(bool enabled) {
    if (!enabled) {
        RegDeleteKeyValueW(HKEY_CURRENT_USER, kRunKey, kRunValue);
        return;
    }
    wchar_t exe[MAX_PATH];
    GetModuleFileNameW(nullptr, exe, MAX_PATH);
    std::wstring command = L"\"" + std::wstring(exe) + L"\"";
    RegSetKeyValueW(HKEY_CURRENT_USER, kRunKey, kRunValue, REG_SZ, command.c_str(),
                    static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
}

// ---------------------------------------------------------------- geometry

int cellIndex(LONG position, LONG start, LONG length, int count) {
    if (length <= 0) {
        return 0;
    }
    return std::clamp(static_cast<int>((position - start) * count / length), 0, count - 1);
}

Cell cellAt(const RECT &area, const Layout &layout, POINT point) {
    return {cellIndex(point.x, area.left, area.right - area.left, layout.columns),
            cellIndex(point.y, area.top, area.bottom - area.top, layout.rows)};
}

RECT selectionRect(const Selection &s) {
    const LONG width = s.area.right - s.area.left;
    const LONG height = s.area.bottom - s.area.top;
    auto edge = [](LONG start, LONG length, int index, int count) {
        return start + static_cast<LONG>(std::lround(static_cast<double>(length) * index / count));
    };
    return {edge(s.area.left, width, s.column, s.layout.columns), edge(s.area.top, height, s.row, s.layout.rows),
            edge(s.area.left, width, s.column + s.span, s.layout.columns),
            edge(s.area.top, height, s.row + s.rowSpan, s.layout.rows)};
}

RECT visibleFrame(HWND window) {
    RECT frame;
    if (FAILED(DwmGetWindowAttribute(window, DWMWA_EXTENDED_FRAME_BOUNDS, &frame, sizeof(frame)))) {
        GetWindowRect(window, &frame);
    }
    return frame;
}

// Windows 10/11 frames carry invisible resize borders; position the visible
// frame on the cell rather than the outer window rectangle.
void placeFrame(HWND window, RECT target) {
    RECT outer;
    RECT visible;
    GetWindowRect(window, &outer);
    if (SUCCEEDED(DwmGetWindowAttribute(window, DWMWA_EXTENDED_FRAME_BOUNDS, &visible, sizeof(visible)))) {
        target.left -= visible.left - outer.left;
        target.top -= visible.top - outer.top;
        target.right += outer.right - visible.right;
        target.bottom += outer.bottom - visible.bottom;
    }
    SetWindowPos(window, nullptr, target.left, target.top, target.right - target.left, target.bottom - target.top,
                 SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
    log(L"snapped window %p to %ld,%ld %ldx%ld", window, target.left, target.top, target.right - target.left,
        target.bottom - target.top);
}

bool frameMatches(HWND window, const RECT &target) {
    RECT frame = visibleFrame(window);
    return std::abs(frame.left - target.left) <= 1 && std::abs(frame.top - target.top) <= 1 &&
           std::abs(frame.right - target.right) <= 1 && std::abs(frame.bottom - target.bottom) <= 1;
}

void moveWindowTo(HWND window, RECT target) {
    if (IsZoomed(window) || IsIconic(window)) {
        ShowWindow(window, SW_RESTORE);
    }
    placeFrame(window, target);
    // A move onto a display with another scale makes a DPI-aware app resize
    // itself (WM_DPICHANGED) after the move. Place it again once it settles.
    g_snapWindow = window;
    g_snapTarget = target;
    SetTimer(g_main, kTimerSnapCheck, 150, nullptr);
}

void checkSnap() {
    KillTimer(g_main, kTimerSnapCheck);
    if (g_snapWindow && IsWindow(g_snapWindow) && !frameMatches(g_snapWindow, g_snapTarget)) {
        // Either the app resized itself for a new scale, or Windows rounded a
        // DPI-unaware window's scaled position. Correct by the measured error.
        RECT frame = visibleFrame(g_snapWindow);
        RECT outer;
        GetWindowRect(g_snapWindow, &outer);
        outer.left += g_snapTarget.left - frame.left;
        outer.top += g_snapTarget.top - frame.top;
        outer.right += g_snapTarget.right - frame.right;
        outer.bottom += g_snapTarget.bottom - frame.bottom;
        SetWindowPos(g_snapWindow, nullptr, outer.left, outer.top, outer.right - outer.left, outer.bottom - outer.top,
                     SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
        frame = visibleFrame(g_snapWindow);
        log(L"window %p was off its cell after the snap; corrected to %ld,%ld,%ld,%ld", g_snapWindow, frame.left,
            frame.top, frame.right, frame.bottom);
    }
    g_snapWindow = nullptr;
}

// ---------------------------------------------------------------- banner

void showBanner(const std::wstring &text) {
    g_bannerText = text;
    HMONITOR monitor = g_drag.active ? MonitorFromPoint(g_drag.startPoint, MONITOR_DEFAULTTONEAREST) : activeMonitor();
    if (g_drag.active) {
        POINT cursor;
        GetCursorPos(&cursor);
        monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
    }
    RECT work = displayFor(monitor).work;
    const UINT dpi = GetDpiForWindow(g_main);
    const int width = MulDiv(420, dpi, 96);
    const int height = MulDiv(48, dpi, 96);
    SetWindowPos(g_banner, HWND_TOPMOST, (work.left + work.right - width) / 2, work.top + MulDiv(24, dpi, 96), width,
                 height, SWP_NOACTIVATE | SWP_SHOWWINDOW);
    InvalidateRect(g_banner, nullptr, TRUE);
    SetTimer(g_main, kTimerBanner, 1500, nullptr);
    log(L"banner: %ls", text.c_str());
}

std::wstring plural(int count, const wchar_t *word) {
    return std::to_wstring(count) + L" " + word + (count == 1 ? L"" : L"s");
}

void announceLayout(const Display &display, const Layout &layout) {
    showBanner(display.name + L": " + plural(layout.columns, L"column") + L" \u00d7 " + plural(layout.rows, L"row"));
}

LRESULT CALLBACK bannerProc(HWND window, UINT message, WPARAM wParam, LPARAM lParam) {
    if (message == WM_PAINT) {
        PAINTSTRUCT paint;
        HDC dc = BeginPaint(window, &paint);
        RECT client;
        GetClientRect(window, &client);
        HBRUSH background = CreateSolidBrush(RGB(32, 32, 32));
        FillRect(dc, &client, background);
        DeleteObject(background);
        const UINT dpi = GetDpiForWindow(window);
        HFONT font = CreateFontW(-MulDiv(16, dpi, 96), 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE, DEFAULT_CHARSET, 0, 0,
                                 CLEARTYPE_QUALITY, 0, L"Segoe UI");
        HGDIOBJ old = SelectObject(dc, font);
        SetBkMode(dc, TRANSPARENT);
        SetTextColor(dc, RGB(255, 255, 255));
        DrawTextW(dc, g_bannerText.c_str(), -1, &client, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
        SelectObject(dc, old);
        DeleteObject(font);
        EndPaint(window, &paint);
        return 0;
    }
    return DefWindowProcW(window, message, wParam, lParam);
}

// ---------------------------------------------------------------- overlay

constexpr COLORREF kOverlayKey = RGB(1, 2, 3);

void drawCell(HDC dc, RECT rect, bool selected) {
    InflateRect(&rect, -3, -3);
    HBRUSH fill = CreateSolidBrush(selected ? RGB(0, 120, 215) : RGB(96, 96, 96));
    FillRect(dc, &rect, fill);
    DeleteObject(fill);
    HBRUSH frame = CreateSolidBrush(RGB(235, 235, 235));
    FrameRect(dc, &rect, frame);
    DeleteObject(frame);
}

LRESULT CALLBACK overlayProc(HWND window, UINT message, WPARAM wParam, LPARAM lParam) {
    if (message == WM_PAINT) {
        PAINTSTRUCT paint;
        HDC dc = BeginPaint(window, &paint);
        RECT client;
        GetClientRect(window, &client);
        HBRUSH key = CreateSolidBrush(kOverlayKey);
        FillRect(dc, &client, key);
        DeleteObject(key);

        const Selection &s = g_drag.selection;
        const LONG width = client.right;
        const LONG height = client.bottom;
        auto x = [&](int i) { return static_cast<LONG>(std::lround(static_cast<double>(width) * i / s.layout.columns)); };
        auto y = [&](int i) { return static_cast<LONG>(std::lround(static_cast<double>(height) * i / s.layout.rows)); };
        for (int column = 0; column < s.layout.columns; ++column) {
            const bool inSpan = column >= s.column && column < s.column + s.span;
            if (inSpan && s.layout.rows > 1) {
                continue;  // drawn row by row below
            }
            drawCell(dc, {x(column), 0, x(column + 1), height}, inSpan);
        }
        if (s.layout.rows > 1) {
            for (int row = 0; row < s.layout.rows; ++row) {
                const bool selected = row >= s.row && row < s.row + s.rowSpan;
                drawCell(dc, {x(s.column), y(row), x(s.column + s.span), y(row + 1)}, selected);
            }
        }
        EndPaint(window, &paint);
        return 0;
    }
    if (message == WM_NCHITTEST) {
        return HTTRANSPARENT;
    }
    return DefWindowProcW(window, message, wParam, lParam);
}

// ---------------------------------------------------------------- drag

bool altDown() {
    return GetAsyncKeyState(VK_MENU) & 0x8000;
}

bool shiftDown() {
    return GetAsyncKeyState(VK_SHIFT) & 0x8000;
}

void hideOverlay() {
    ShowWindow(g_overlay, SW_HIDE);
    g_drag.selectionValid = false;
}

void updateDrag() {
    if (!g_drag.active || g_drag.resizing) {
        return;
    }
    RECT now;
    if (!IsWindow(g_drag.window) || !GetWindowRect(g_drag.window, &now)) {
        log(L"dragged window is gone");
        KillTimer(g_main, kTimerDrag);
        hideOverlay();
        g_drag.active = false;
        return;
    }
    // Without a hit test answer, a size change means a border drag, unless
    // the window just crossed onto a display with another scale and resized
    // itself to match.
    const HMONITOR nowMonitor = MonitorFromRect(&now, MONITOR_DEFAULTTONEAREST);
    const bool sizeChanged = std::abs((now.right - now.left) - (g_drag.startRect.right - g_drag.startRect.left)) > 2 ||
                             std::abs((now.bottom - now.top) - (g_drag.startRect.bottom - g_drag.startRect.top)) > 2;
    if (sizeChanged && !g_drag.hitKnown && nowMonitor == g_drag.lastMonitor) {
        g_drag.resizing = true;  // a border drag resizes; leave it alone
        hideOverlay();
        log(L"drag is a resize (%ldx%ld -> %ldx%ld); ignoring", g_drag.startRect.right - g_drag.startRect.left,
            g_drag.startRect.bottom - g_drag.startRect.top, now.right - now.left, now.bottom - now.top);
        return;
    }
    g_drag.startRect = now;
    g_drag.lastMonitor = nowMonitor;

    if (!altDown()) {
        g_drag.spanActive = false;
        hideOverlay();
        return;
    }
    g_altUsedInDrag = true;

    POINT cursor;
    GetCursorPos(&cursor);
    HMONITOR monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
    Display display = displayFor(monitor);
    Layout layout = loadLayout(display.device);
    Cell end = cellAt(display.work, layout, cursor);

    // Shift latches the corner where it was pressed; releasing it drops the span.
    if (shiftDown()) {
        if (!g_drag.spanActive || g_drag.spanMonitor != monitor) {
            g_drag.spanActive = true;
            g_drag.spanMonitor = monitor;
            g_drag.spanStart = end;
        }
    } else {
        g_drag.spanActive = false;
    }
    Cell start = g_drag.spanActive ? g_drag.spanStart : end;

    Selection s;
    s.area = display.work;
    s.layout = layout;
    s.column = std::min(start.column, end.column);
    s.span = std::abs(start.column - end.column) + 1;
    s.row = std::min(start.row, end.row);
    s.rowSpan = std::abs(start.row - end.row) + 1;

    const bool moved = !g_drag.selectionValid || memcmp(&s, &g_drag.selection, sizeof(s)) != 0;
    g_drag.selection = s;
    g_drag.selectionValid = true;
    if (moved) {
        SetWindowPos(g_overlay, HWND_TOPMOST, s.area.left, s.area.top, s.area.right - s.area.left,
                     s.area.bottom - s.area.top, SWP_NOACTIVATE | SWP_SHOWWINDOW);
        InvalidateRect(g_overlay, nullptr, TRUE);
        UpdateWindow(g_overlay);
    }
}

// Ask the window what is under the pointer where the drag began: a sizing
// border means a resize, anything on the caption a move. Returns false if the
// answer is unclear (hung app, custom hit testing).
bool classifyDrag(HWND window, bool *resizing) {
    // Hit testing uses the coordinates of the window's own DPI awareness.
    DPI_AWARENESS_CONTEXT previous = SetThreadDpiAwarenessContext(GetWindowDpiAwarenessContext(window));
    POINT cursor;
    GetCursorPos(&cursor);
    DWORD_PTR hit = HTNOWHERE;
    const bool answered = SendMessageTimeoutW(window, WM_NCHITTEST, 0, MAKELPARAM(cursor.x, cursor.y),
                                              SMTO_ABORTIFHUNG | SMTO_BLOCK, 100, &hit) != 0;
    SetThreadDpiAwarenessContext(previous);
    const LONG code = static_cast<LONG>(static_cast<LONG_PTR>(hit));
    log(L"hit test %ls %ld", answered ? L"answered" : L"timed out", code);
    if (!answered) {
        return false;
    }
    if ((code >= HTLEFT && code <= HTBOTTOMRIGHT) || code == HTSIZE) {
        *resizing = true;
        return true;
    }
    if (code == HTCAPTION || code == HTSYSMENU || code == HTMINBUTTON || code == HTMAXBUTTON || code == HTCLOSE ||
        code == HTMENU) {
        *resizing = false;
        return true;
    }
    return false;
}

void beginDrag(HWND window) {
    window = GetAncestor(window, GA_ROOT);
    if (!window || window == g_overlay || window == g_banner || window == g_main) {
        return;
    }
    g_drag = Drag{};
    g_drag.active = true;
    g_drag.window = window;
    GetWindowRect(window, &g_drag.startRect);
    g_drag.lastMonitor = MonitorFromRect(&g_drag.startRect, MONITOR_DEFAULTTONEAREST);
    GetCursorPos(&g_drag.startPoint);
    bool resizing = false;
    g_drag.hitKnown = classifyDrag(window, &resizing);
    g_drag.resizing = g_drag.hitKnown && resizing;
    SetTimer(g_main, kTimerDrag, 15, nullptr);
    log(L"move start %p%ls", window, g_drag.resizing ? L" (resize)" : L"");
    updateDrag();
}

void endDrag() {
    if (!g_drag.active) {
        return;
    }
    KillTimer(g_main, kTimerDrag);
    updateDrag();
    POINT cursor;
    GetCursorPos(&cursor);
    const LONG dx = cursor.x - g_drag.startPoint.x;
    const LONG dy = cursor.y - g_drag.startPoint.y;
    const bool farEnough = dx * dx + dy * dy >= kMinDragDistance * kMinDragDistance;
    const bool snap = !g_drag.resizing && altDown() && farEnough && g_drag.selectionValid;
    log(L"move end: alt=%d resize=%d far=%d -> %ls", altDown(), g_drag.resizing, farEnough, snap ? L"snap" : L"no snap");
    if (snap) {
        // Let the app finish its own move before placing it.
        static RECT target;
        target = selectionRect(g_drag.selection);
        PostMessageW(g_main, WM_APP_SNAP, reinterpret_cast<WPARAM>(g_drag.window), reinterpret_cast<LPARAM>(&target));
    }
    hideOverlay();
    g_drag.active = false;
}

void changeLayoutFromKey(DWORD key) {
    POINT cursor;
    GetCursorPos(&cursor);
    Display display = displayFor(MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST));
    Layout layout = loadLayout(display.device);
    switch (key) {
    case 'A': layout.rows = clampCount(layout.rows + 1); break;
    case 'Z': layout.rows = clampCount(layout.rows - 1); break;
    case 'C': layout.columns = clampCount(layout.columns + 1); break;
    case 'X': layout.columns = clampCount(layout.columns - 1); break;
    default: return;
    }
    saveLayout(display.device, layout);
    g_drag.spanActive = false;  // re-latch inside the new grid
    g_drag.selectionValid = false;
    announceLayout(display, layout);
    updateDrag();
}

void winEvent(HWINEVENTHOOK, DWORD event, HWND window, LONG object, LONG, DWORD, DWORD) {
    if (event == EVENT_SYSTEM_FOREGROUND) {
        if (window && !isShellWindow(window) && window != g_overlay && window != g_banner) {
            g_lastForeground = window;
        }
        return;
    }
    if (object != OBJID_WINDOW) {
        return;
    }
    if (event == EVENT_SYSTEM_MOVESIZESTART) {
        beginDrag(window);
    } else if (event == EVENT_SYSTEM_MOVESIZEEND) {
        endDrag();
    }
}

void sendMaskKey() {
    // An Alt press and release with nothing in between opens the app's menu
    // bar. A neutral key between them stops that, as AutoHotkey's MenuMaskKey.
    INPUT inputs[2]{};
    for (INPUT &input : inputs) {
        input.type = INPUT_KEYBOARD;
        input.ki.wVk = 0xE8;  // unassigned
        input.ki.dwExtraInfo = kInjectedTag;
    }
    inputs[1].ki.dwFlags = KEYEVENTF_KEYUP;
    SendInput(2, inputs, sizeof(INPUT));
}

LRESULT CALLBACK keyboardHook(int code, WPARAM wParam, LPARAM lParam) {
    if (code != HC_ACTION) {
        return CallNextHookEx(nullptr, code, wParam, lParam);
    }
    const auto *info = reinterpret_cast<KBDLLHOOKSTRUCT *>(lParam);
    if (info->dwExtraInfo == kInjectedTag) {
        return CallNextHookEx(nullptr, code, wParam, lParam);
    }
    const bool down = wParam == WM_KEYDOWN || wParam == WM_SYSKEYDOWN;
    const DWORD key = info->vkCode;

    if (!down && g_swallowedKeyUps.erase(key)) {
        return 1;
    }
    if (g_drag.active && !g_drag.resizing && (key == 'A' || key == 'Z' || key == 'C' || key == 'X') && altDown()) {
        if (down) {
            g_swallowedKeyUps.insert(key);
            if (!(info->flags & LLKHF_UP)) {
                PostMessageW(g_main, WM_APP_LAYOUT_KEY, key, 0);
            }
        }
        return 1;  // never reaches the app or the move loop
    }
    if (!down && (key == VK_LMENU || key == VK_RMENU || key == VK_MENU) && (g_drag.active || g_altUsedInDrag)) {
        g_altUsedInDrag = g_drag.active;
        sendMaskKey();
    }
    return CallNextHookEx(nullptr, code, wParam, lParam);
}

// ---------------------------------------------------------------- tray

bool lightTaskbar() {
    DWORD value = 0;
    DWORD size = sizeof(value);
    RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                 L"SystemUsesLightTheme", RRF_RT_REG_DWORD, nullptr, &value, &size);
    return value != 0;
}

// "UW" over "<rows>:<columns>" for the active display, like the macOS menu bar.
HICON makeIcon(const std::wstring &bottom) {
    const int size = 32;
    BITMAPINFO info{};
    info.bmiHeader.biSize = sizeof(info.bmiHeader);
    info.bmiHeader.biWidth = size;
    info.bmiHeader.biHeight = -size;
    info.bmiHeader.biPlanes = 1;
    info.bmiHeader.biBitCount = 32;
    void *bits = nullptr;
    HDC screen = GetDC(nullptr);
    HBITMAP color = CreateDIBSection(screen, &info, DIB_RGB_COLORS, &bits, nullptr, 0);
    HDC dc = CreateCompatibleDC(screen);
    HGDIOBJ oldBitmap = SelectObject(dc, color);
    memset(bits, 0, size * size * 4);

    SetBkMode(dc, TRANSPARENT);
    SetTextColor(dc, RGB(255, 255, 255));
    HFONT font = CreateFontW(-15, 0, 0, 0, FW_BOLD, FALSE, FALSE, FALSE, DEFAULT_CHARSET, 0, 0, ANTIALIASED_QUALITY, 0,
                             L"Segoe UI");
    HGDIOBJ oldFont = SelectObject(dc, font);
    RECT top{0, -1, size, 16};
    RECT lower{-4, 15, size + 4, size};
    DrawTextW(dc, L"UW", -1, &top, DT_CENTER | DT_SINGLELINE | DT_NOCLIP);
    DrawTextW(dc, bottom.c_str(), -1, &lower, DT_CENTER | DT_SINGLELINE | DT_NOCLIP);
    SelectObject(dc, oldFont);
    DeleteObject(font);
    GdiFlush();

    // GDI leaves alpha at zero: turn coverage into alpha, in the taskbar's ink.
    const BYTE ink = lightTaskbar() ? 0 : 255;
    auto *pixels = static_cast<BYTE *>(bits);
    for (int i = 0; i < size * size; ++i) {
        BYTE *p = pixels + i * 4;
        const BYTE coverage = std::max({p[0], p[1], p[2]});
        const BYTE value = static_cast<BYTE>(ink * coverage / 255);  // premultiplied
        p[0] = p[1] = p[2] = value;
        p[3] = coverage;
    }
    SelectObject(dc, oldBitmap);
    DeleteDC(dc);
    ReleaseDC(nullptr, screen);

    HBITMAP mask = CreateBitmap(size, size, 1, 1, nullptr);
    ICONINFO iconInfo{TRUE, 0, 0, mask, color};
    HICON icon = CreateIconIndirect(&iconInfo);
    DeleteObject(mask);
    DeleteObject(color);
    return icon;
}

void refreshTray(bool force = false) {
    Display display = displayFor(activeMonitor());
    Layout layout = loadLayout(display.device);
    std::wstring bottom = std::to_wstring(layout.rows) + L":" + std::to_wstring(layout.columns);
    if (!force && bottom == g_iconText) {
        return;
    }
    g_iconText = bottom;
    HICON icon = makeIcon(bottom);
    g_tray.hIcon = icon;
    swprintf(g_tray.szTip, 128, L"Ultra-W Tiling \u2014 %ls: %ls \u00d7 %ls", display.name.c_str(),
             plural(layout.columns, L"column").c_str(), plural(layout.rows, L"row").c_str());
    Shell_NotifyIconW(NIM_MODIFY, &g_tray);
    if (g_trayIcon) {
        DestroyIcon(g_trayIcon);
    }
    g_trayIcon = icon;
}

void addTray() {
    g_tray.cbSize = sizeof(g_tray);
    g_tray.hWnd = g_main;
    g_tray.uID = 1;
    g_tray.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
    g_tray.uCallbackMessage = WM_TRAY;
    g_tray.hIcon = g_trayIcon = makeIcon(L"\u2026");
    wcscpy(g_tray.szTip, L"Ultra-W Tiling");
    Shell_NotifyIconW(NIM_ADD, &g_tray);
    g_iconText.clear();
    refreshTray(true);
}

HMENU countMenu(UINT base, int displayIndex, int current, const wchar_t *word) {
    HMENU menu = CreatePopupMenu();
    for (int count = 1; count <= kMaxCount; ++count) {
        std::wstring label = plural(count, word);
        AppendMenuW(menu, MF_STRING | (count == current ? MF_CHECKED : 0), base + displayIndex * 100 + count,
                    label.c_str());
    }
    return menu;
}

void appendDisplayMenus(HMENU menu, int index, const Display &display) {
    Layout layout = loadLayout(display.device);
    AppendMenuW(menu, MF_POPUP, reinterpret_cast<UINT_PTR>(countMenu(kMenuColumnsBase, index, layout.columns, L"column")),
                (L"Columns: " + std::to_wstring(layout.columns)).c_str());
    AppendMenuW(menu, MF_POPUP, reinterpret_cast<UINT_PTR>(countMenu(kMenuRowsBase, index, layout.rows, L"row")),
                (L"Rows: " + std::to_wstring(layout.rows)).c_str());
}

void showTrayMenu() {
    std::vector<Display> displays = allDisplays();
    HMONITOR active = activeMonitor();
    HMENU menu = CreatePopupMenu();
    if (displays.size() == 1) {
        AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, displays[0].name.c_str());
        appendDisplayMenus(menu, 0, displays[0]);
    } else {
        // One submenu per display; the active one is marked and listed first.
        std::stable_sort(displays.begin(), displays.end(),
                         [&](const Display &a, const Display &) { return a.monitor == active; });
        for (size_t i = 0; i < displays.size(); ++i) {
            Layout layout = loadLayout(displays[i].device);
            HMENU sub = CreatePopupMenu();
            appendDisplayMenus(sub, static_cast<int>(i), displays[i]);
            std::wstring label = displays[i].name + (displays[i].monitor == active ? L" (active)" : L"") + L": " +
                                 std::to_wstring(layout.rows) + L":" + std::to_wstring(layout.columns);
            AppendMenuW(menu, MF_POPUP, reinterpret_cast<UINT_PTR>(sub), label.c_str());
        }
    }
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING | (startsAtSignIn() ? MF_CHECKED : 0), kMenuStartup, L"Start at sign-in");
    AppendMenuW(menu, MF_STRING, kMenuQuit, L"Quit Ultra-W Tiling");

    POINT cursor;
    GetCursorPos(&cursor);
    SetForegroundWindow(g_main);
    const UINT choice = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY, cursor.x, cursor.y, 0,
                                       g_main, nullptr);
    DestroyMenu(menu);
    PostMessageW(g_main, WM_NULL, 0, 0);

    if (choice == kMenuQuit) {
        DestroyWindow(g_main);
    } else if (choice == kMenuStartup) {
        setStartsAtSignIn(!startsAtSignIn());
    } else if (choice > kMenuColumnsBase) {
        const bool rows = choice > kMenuRowsBase;
        const UINT offset = choice - (rows ? kMenuRowsBase : kMenuColumnsBase);
        const size_t index = offset / 100;
        const int count = static_cast<int>(offset % 100);
        if (index < displays.size()) {
            Layout layout = loadLayout(displays[index].device);
            (rows ? layout.rows : layout.columns) = clampCount(count);
            saveLayout(displays[index].device, layout);
            announceLayout(displays[index], layout);
            refreshTray(true);
        }
    }
}

// ---------------------------------------------------------------- main window

LRESULT CALLBACK mainProc(HWND window, UINT message, WPARAM wParam, LPARAM lParam) {
    static UINT taskbarCreated = RegisterWindowMessageW(L"TaskbarCreated");
    if (message == taskbarCreated) {
        addTray();  // Explorer restarted
        return 0;
    }
    switch (message) {
    case WM_TIMER:
        if (wParam == kTimerDrag) {
            updateDrag();
        } else if (wParam == kTimerIcon) {
            refreshTray();
        } else if (wParam == kTimerSnapCheck) {
            checkSnap();
        } else if (wParam == kTimerBanner) {
            KillTimer(window, kTimerBanner);
            ShowWindow(g_banner, SW_HIDE);
        }
        return 0;
    case WM_APP_LAYOUT_KEY:
        changeLayoutFromKey(static_cast<DWORD>(wParam));
        refreshTray(true);
        return 0;
    case WM_APP_SNAP:
        moveWindowTo(reinterpret_cast<HWND>(wParam), *reinterpret_cast<RECT *>(lParam));
        return 0;
    case WM_HOTKEY: {
        const int count = static_cast<int>(wParam);
        Display display = displayFor(activeMonitor());
        Layout layout = loadLayout(display.device);
        layout.columns = clampCount(count);
        saveLayout(display.device, layout);
        announceLayout(display, layout);
        refreshTray(true);
        return 0;
    }
    case WM_TRAY:
        if (lParam == WM_LBUTTONUP || lParam == WM_RBUTTONUP) {
            showTrayMenu();
        }
        return 0;
    case WM_DISPLAYCHANGE:
    case WM_SETTINGCHANGE:
        refreshTray(true);
        return 0;
    case WM_DESTROY:
        Shell_NotifyIconW(NIM_DELETE, &g_tray);
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(window, message, wParam, lParam);
}

void registerClass(const wchar_t *name, WNDPROC proc) {
    WNDCLASSW cls{};
    cls.lpfnWndProc = proc;
    cls.hInstance = g_instance;
    cls.lpszClassName = name;
    cls.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    RegisterClassW(&cls);
}

}  // namespace

int WINAPI WinMain(HINSTANCE instance, HINSTANCE, LPSTR, int) {
    g_instance = instance;
    int argc = 0;
    wchar_t **argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (argc > 1 && wcscmp(argv[1], L"--exit") == 0) {
        if (HWND running = FindWindowW(kMainClass, nullptr)) {
            PostMessageW(running, WM_CLOSE, 0, 0);
        }
        return 0;
    }

    HANDLE single = CreateMutexW(nullptr, TRUE, L"Local\\UltraWTilingSingleInstance");
    if (GetLastError() == ERROR_ALREADY_EXISTS) {
        return 0;
    }
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    openLog();
    log(L"Ultra-W Tiling started");

    registerClass(kMainClass, mainProc);
    registerClass(kOverlayClass, overlayProc);
    registerClass(kBannerClass, bannerProc);
    g_main = CreateWindowExW(0, kMainClass, L"Ultra-W Tiling", 0, 0, 0, 0, 0, nullptr, nullptr, instance, nullptr);

    const DWORD toolStyle = WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_LAYERED | WS_EX_TRANSPARENT;
    g_overlay = CreateWindowExW(toolStyle, kOverlayClass, L"", WS_POPUP, 0, 0, 0, 0, nullptr, nullptr, instance, nullptr);
    SetLayeredWindowAttributes(g_overlay, kOverlayKey, 120, LWA_COLORKEY | LWA_ALPHA);
    g_banner = CreateWindowExW(toolStyle, kBannerClass, L"", WS_POPUP, 0, 0, 0, 0, nullptr, nullptr, instance, nullptr);
    SetLayeredWindowAttributes(g_banner, 0, 235, LWA_ALPHA);

    g_keyboardHook = SetWindowsHookExW(WH_KEYBOARD_LL, keyboardHook, instance, 0);
    g_moveHook = SetWinEventHook(EVENT_SYSTEM_MOVESIZESTART, EVENT_SYSTEM_MOVESIZEEND, nullptr, winEvent, 0, 0,
                                 WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS);
    g_foregroundHook = SetWinEventHook(EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_FOREGROUND, nullptr, winEvent, 0, 0,
                                       WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS);
    HWND foreground = GetForegroundWindow();
    if (!isShellWindow(foreground)) {
        g_lastForeground = foreground;
    }
    for (int digit = 1; digit <= 8; ++digit) {
        if (!RegisterHotKey(g_main, digit, MOD_CONTROL | MOD_ALT | MOD_NOREPEAT, '0' + digit)) {
            log(L"Ctrl+Alt+%d is taken by another app", digit);
        }
    }
    addTray();
    SetTimer(g_main, kTimerIcon, 1000, nullptr);
    log(L"hooks: keyboard=%p move=%p", g_keyboardHook, g_moveHook);

    MSG message;
    while (GetMessageW(&message, nullptr, 0, 0) > 0) {
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }

    UnhookWindowsHookEx(g_keyboardHook);
    UnhookWinEvent(g_moveHook);
    UnhookWinEvent(g_foregroundHook);
    ReleaseMutex(single);
    log(L"Ultra-W Tiling stopped");
    return 0;
}
