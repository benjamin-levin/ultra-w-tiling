// SPDX-FileCopyrightText: 2026 Powerhouse
// SPDX-License-Identifier: GPL-2.0-or-later
//
// A plain resizable app window with a menu bar for the end-to-end test:
//   uwz-testwin.exe "Title" WIDTH HEIGHT [unaware]
// It records every character it receives in its title bar suffix, so the test
// can check that grid keys (A/Z/C/X) never reach the app during a drag, and
// adds "{menu}" each time its menu bar is activated (as by an Alt tap).
// It is per-monitor DPI aware and resizes itself on a DPI change like a real
// app, unless "unaware" is given (Windows then scales it as a bitmap).

#ifndef UNICODE
#define UNICODE
#endif
#define WIN32_LEAN_AND_MEAN
#undef WINVER
#undef _WIN32_WINNT
#define WINVER 0x0A00
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <shellapi.h>

#include <cwchar>
#include <string>

namespace {

std::wstring g_title;
std::wstring g_typed;
int g_menuCount;

void updateTitle(HWND window) {
    std::wstring title = g_title;
    if (!g_typed.empty()) {
        title += L" [" + g_typed + L"]";
    }
    for (int i = 0; i < g_menuCount; ++i) {
        title += L" {menu}";
    }
    SetWindowTextW(window, title.c_str());
}

LRESULT CALLBACK proc(HWND window, UINT message, WPARAM wParam, LPARAM lParam) {
    switch (message) {
    case WM_CHAR:
        if (wParam >= 32) {
            g_typed.push_back(static_cast<wchar_t>(wParam));
            updateTitle(window);
        }
        return 0;
    case WM_ENTERMENULOOP:
        ++g_menuCount;
        updateTitle(window);
        break;
    case WM_DPICHANGED: {
        const RECT *suggested = reinterpret_cast<RECT *>(lParam);
        SetWindowPos(window, nullptr, suggested->left, suggested->top, suggested->right - suggested->left,
                     suggested->bottom - suggested->top, SWP_NOZORDER | SWP_NOACTIVATE);
        return 0;
    }
    case WM_PAINT: {
        PAINTSTRUCT paint;
        HDC dc = BeginPaint(window, &paint);
        RECT client;
        GetClientRect(window, &client);
        HBRUSH fill = CreateSolidBrush(RGB(40, 60, 90));
        FillRect(dc, &client, fill);
        DeleteObject(fill);
        EndPaint(window, &paint);
        return 0;
    }
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(window, message, wParam, lParam);
}

}  // namespace

int WINAPI WinMain(HINSTANCE instance, HINSTANCE, LPSTR, int) {
    int argc = 0;
    wchar_t **argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (!(argc > 4 && wcscmp(argv[4], L"unaware") == 0)) {
        SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    }
    g_title = argc > 1 ? argv[1] : L"UWZ test window";
    const int width = argc > 2 ? _wtoi(argv[2]) : 600;
    const int height = argc > 3 ? _wtoi(argv[3]) : 400;

    WNDCLASSW cls{};
    cls.lpfnWndProc = proc;
    cls.hInstance = instance;
    cls.lpszClassName = L"UwzTestWindow";
    cls.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    RegisterClassW(&cls);
    HMENU file = CreatePopupMenu();
    AppendMenuW(file, MF_STRING, 1, L"&New");
    HMENU bar = CreateMenu();
    AppendMenuW(bar, MF_POPUP, reinterpret_cast<UINT_PTR>(file), L"&File");
    HWND window = CreateWindowExW(0, cls.lpszClassName, g_title.c_str(), WS_OVERLAPPEDWINDOW, 200, 150, width, height,
                                  nullptr, bar, instance, nullptr);
    // A parent started hidden passes SW_HIDE down; use an explicit show state.
    ShowWindow(window, SW_SHOWNORMAL);
    ShowWindow(window, SW_SHOWNORMAL);
    SetForegroundWindow(window);

    MSG message;
    while (GetMessageW(&message, nullptr, 0, 0) > 0) {
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }
    return 0;
}
