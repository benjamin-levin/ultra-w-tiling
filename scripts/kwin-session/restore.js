/*
    SPDX-FileCopyrightText: 2026 Powerhouse
    SPDX-License-Identifier: GPL-2.0-or-later

    Loaded on demand by scripts/kwin-session.sh restore, which prepends
    `var SESSION = {...};` with the saved window list. Every window that
    exists now or appears within RESTORE_MS is matched to a saved one and put
    back on its desktop, geometry and state.
*/

var RESTORE_MS = 120000;
// Apps often resize themselves right after mapping; apply again after these delays.
var REAPPLY_MS = [400, 1500, 4000];
// Raise and focus in saved order once everything is back, or after this long.
var RAISE_MS = 30000;

var pending = SESSION.windows.slice();
var restored = [];
var timers = [];
var deadline = Date.now() + RESTORE_MS;
var raised = false;

function eligible(window) {
    return window && window.normalWindow && !window.specialWindow && !window.skipTaskbar && window.pid > 0;
}

// Survivors keep their pid, so pid matches come first. Relaunched apps have a
// new pid and fall back to class + caption, then class alone in stacking order.
function takeMatch(window) {
    var cls = String(window.resourceClass);
    var caption = String(window.caption);
    var tests = [
        function(s) { return s.pid === window.pid && s.resourceClass === cls && s.caption === caption; },
        function(s) { return s.pid === window.pid && s.resourceClass === cls; },
        function(s) { return s.resourceClass === cls && s.caption === caption; },
        function(s) { return s.resourceClass === cls; }
    ];

    for (var t = 0; t < tests.length; t++) {
        for (var i = 0; i < pending.length; i++) {
            if (tests[t](pending[i])) {
                return pending.splice(i, 1)[0];
            }
        }
    }
    return null;
}

function desktopsById(ids) {
    var all = workspace.desktops;
    var result = [];

    for (var i = 0; i < all.length; i++) {
        if (ids.indexOf(String(all[i].id)) !== -1) {
            result.push(all[i]);
        }
    }
    return result;
}

function frameFor(window, saved) {
    // Built from a real KWin rect so the assignment converts back to RectF.
    var frame = workspace.clientArea(KWin.MaximizeArea, window);
    frame.x = saved.frame.x;
    frame.y = saved.frame.y;
    frame.width = saved.frame.width;
    frame.height = saved.frame.height;
    return frame;
}

function applyGeometry(window, saved) {
    if (window.deleted) {
        return;
    }
    if (saved.maximizeMode) {
        window.setMaximize((saved.maximizeMode & 1) !== 0, (saved.maximizeMode & 2) !== 0);
    } else if (!saved.fullScreen) {
        window.frameGeometry = frameFor(window, saved);
    }
}

function apply(window, saved) {
    if (saved.onAllDesktops) {
        window.onAllDesktops = true;
    } else {
        var desktops = desktopsById(saved.desktops);
        if (desktops.length > 0) {
            window.desktops = desktops;
        }
    }

    if (window.fullScreen && !saved.fullScreen) {
        window.fullScreen = false;
    }
    window.setMaximize(false, false);
    // Unmaximized size first, so un-maximizing later returns to it.
    window.frameGeometry = frameFor(window, saved);
    applyGeometry(window, saved);
    if (saved.fullScreen) {
        window.fullScreen = true;
    }
    window.keepAbove = saved.keepAbove;
    window.keepBelow = saved.keepBelow;
    if (saved.minimized) {
        window.minimized = true;
    }

    for (var i = 0; i < REAPPLY_MS.length; i++) {
        schedule(REAPPLY_MS[i], function() {
            applyGeometry(window, saved);
        });
    }
}

function schedule(ms, callback) {
    var timer = new QTimer();
    timer.singleShot = true;
    timer.interval = ms;
    timer.timeout.connect(callback);
    timer.start();
    timers.push(timer);
}

function restoreWindow(window) {
    if (raised && pending.length === 0) {
        return;
    }
    if (Date.now() > deadline || !eligible(window)) {
        return;
    }
    var saved = takeMatch(window);
    if (!saved) {
        return;
    }
    apply(window, saved);
    restored.push({ window: window, saved: saved });
    if (pending.length === 0) {
        raiseInOrder();
    }
}

function raiseInOrder() {
    if (raised) {
        return;
    }
    raised = true;
    restored.sort(function(a, b) { return a.saved.stack - b.saved.stack; });

    var active = null;
    for (var i = 0; i < restored.length; i++) {
        var entry = restored[i];
        if (entry.window.deleted || entry.saved.minimized) {
            continue;
        }
        workspace.raiseWindow(entry.window);
        if (entry.saved.active) {
            active = entry.window;
        }
    }
    if (active) {
        workspace.activeWindow = active;
    }
    print("Ultrawide Zones session: restored " + restored.length + " windows, " + pending.length + " not found");
}

var existing = workspace.stackingOrder;
for (var w = 0; w < existing.length; w++) {
    restoreWindow(existing[w]);
}
workspace.windowAdded.connect(restoreWindow);
schedule(RAISE_MS, raiseInOrder);
