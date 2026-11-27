/*
    SPDX-FileCopyrightText: 2026 Powerhouse
    SPDX-License-Identifier: GPL-2.0-or-later

    Loaded on demand by scripts/kwin-session.sh save. Records every normal
    window's placement and hands the list to the Ultrawide Zones service,
    since a KWin script can only reach the outside through D-Bus.
*/

function rectOf(geometry) {
    return {
        x: geometry.x,
        y: geometry.y,
        width: geometry.width,
        height: geometry.height
    };
}

function desktopIds(window) {
    var ids = [];
    var desktops = window.desktops || [];

    for (var i = 0; i < desktops.length; i++) {
        ids.push(String(desktops[i].id));
    }
    return ids;
}

function snapshot() {
    // stackingOrder runs bottom to top, so the index doubles as the raise order.
    var windows = workspace.stackingOrder;
    var result = [];

    for (var i = 0; i < windows.length; i++) {
        var window = windows[i];
        // pid -1 marks KWin's own internal windows, such as the move outline.
        if (!window.normalWindow || window.specialWindow || window.skipTaskbar || window.pid <= 0) {
            continue;
        }

        result.push({
            pid: window.pid,
            resourceClass: String(window.resourceClass),
            resourceName: String(window.resourceName),
            desktopFile: String(window.desktopFileName || ""),
            caption: String(window.caption),
            frame: rectOf(window.frameGeometry),
            output: window.output ? String(window.output.name) : "",
            desktops: desktopIds(window),
            onAllDesktops: window.onAllDesktops,
            minimized: window.minimized,
            maximizeMode: window.maximizeMode,
            fullScreen: window.fullScreen,
            keepAbove: window.keepAbove,
            keepBelow: window.keepBelow,
            active: window === workspace.activeWindow,
            stack: i
        });
    }
    return result;
}

var saved = snapshot();
callDBus(
    "org.powerhouse.UltrawideZones",
    "/org/powerhouse/UltrawideZones",
    "org.powerhouse.UltrawideZones",
    "SaveWindowSnapshot",
    JSON.stringify({ saved: Date.now(), windows: saved }),
    function(ok) {
        print("Ultrawide Zones session: saved " + saved.length + " windows: " + ok);
    }
);
