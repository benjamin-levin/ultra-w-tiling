/*
    SPDX-FileCopyrightText: 2026 Powerhouse
    SPDX-License-Identifier: GPL-2.0-or-later

    Ultrawide Zones
    KWin script for shortcut-driven horizontal segment layouts.
*/

var DEFAULT_COUNT = 3;
var defaultCount = DEFAULT_COUNT;
var countsByOutput = {};
var appliedOutputs = {};
var modesLoaded = false;
var zonesByWindow = {};
var moveStates = {};
var shiftArmedUntil = 0;
var spanArmedUntil = 0;
var DRAG_ARM_MS = 750;

function activeWindow() {
    return workspace.activeWindow || workspace.activeClient;
}

function windowKey(window) {
    if (!window) {
        return "";
    }
    if (window.internalId !== undefined) {
        return String(window.internalId);
    }
    if (window.windowId !== undefined) {
        return String(window.windowId);
    }
    return String(window.caption);
}

function usableArea(window) {
    return workspace.clientArea(KWin.MaximizeArea, window);
}

function clamp(value, min, max) {
    return Math.max(min, Math.min(max, value));
}

function isValidMode(count) {
    return count >= 1 && count <= 12;
}

function outputId(output) {
    return output ? String(output.name) : "";
}

function outputCount(output) {
    // Alt+C/X during a drag changes the tiles inside KWin, so the live tile
    // count wins over the count this script last applied.
    var root = output ? workspace.rootTile(output, workspace.currentDesktop) : null;
    if (root && appliedOutputs[outputId(output)] && isValidMode(root.tiles.length)) {
        return root.tiles.length;
    }

    var count = countsByOutput[outputId(output)];
    return isValidMode(count) ? count : defaultCount;
}

function windowOutput(window) {
    if (window && window.output) {
        return window.output;
    }
    return workspace.activeScreen;
}

function windowCount(window) {
    return outputCount(windowOutput(window));
}

function remember(window, start, span) {
    zonesByWindow[windowKey(window)] = {
        count: windowCount(window),
        start: start,
        span: span
    };
}

function cursorPoint() {
    return {
        x: workspace.cursorPos.x,
        y: workspace.cursorPos.y
    };
}

function remembered(window) {
    var state = zonesByWindow[windowKey(window)];
    if (!state || state.count !== windowCount(window)) {
        return null;
    }
    return state;
}

function frameFor(area, start, span, count) {
    var frame = area;
    var left = Math.round(area.x + area.width * start / count);
    var right = Math.round(area.x + area.width * (start + span) / count);
    frame.x = left;
    frame.y = area.y;
    frame.width = right - left;
    frame.height = area.height;
    return frame;
}

function frameForWindow(window, start, span) {
    return frameFor(usableArea(window), start, span, windowCount(window));
}

function outputForPoint(window, point) {
    var output = workspace.screenAt(point);
    if (!output && window && window.output) {
        output = window.output;
    }
    return output;
}

function outputAreaForPoint(window, point) {
    var output = outputForPoint(window, point);
    if (!output) {
        return usableArea(window);
    }

    return workspace.clientArea(KWin.MaximizeArea, output, workspace.currentDesktop);
}

function rect(x, y, width, height) {
    return {
        x: x,
        y: y,
        width: width,
        height: height
    };
}

function applyZoneToWindow(window, start, span) {
    if (!window || window.specialWindow || window.fullScreen) {
        return;
    }

    var count = windowCount(window);
    start = clamp(start, 0, count - 1);
    span = clamp(span, 1, count - start);

    window.setMaximize(false, false);
    detachFromTile(window);
    window.frameGeometry = frameForWindow(window, start, span);
    remember(window, start, span);
}

function applyZone(start, span) {
    applyZoneToWindow(activeWindow(), start, span);
}

function shouldPreserve(window) {
    return window && !window.specialWindow && !window.fullScreen;
}

function copyFrameGeometry(window) {
    var source = window.frameGeometry;
    var copy = workspace.clientArea(KWin.MaximizeArea, window);
    copy.x = source.x;
    copy.y = source.y;
    copy.width = source.width;
    copy.height = source.height;
    return copy;
}

function detachFromTile(window) {
    if (!window || window.tile === undefined) {
        return;
    }

    try {
        window.tile = null;
    } catch (error) {
        print("Ultrawide Zones: could not detach active window from tile: " + error);
    }
}

function tiledWindows(output) {
    var result = [];
    var seen = {};
    var windows = workspace.windowList ? workspace.windowList() : workspace.stackingOrder;

    for (var i = 0; i < windows.length; i++) {
        var window = windows[i];
        if (!shouldPreserve(window) || window.tile === undefined || !window.tile) {
            continue;
        }
        if (output && window.output !== output) {
            continue;
        }

        var key = windowKey(window);
        if (seen[key]) {
            continue;
        }

        seen[key] = true;
        result.push({
            window: window,
            geometry: copyFrameGeometry(window)
        });
    }

    return result;
}

function detachWindows(savedWindows) {
    for (var i = 0; i < savedWindows.length; i++) {
        detachFromTile(savedWindows[i].window);
    }
}

function restoreWindows(savedWindows) {
    for (var i = 0; i < savedWindows.length; i++) {
        restoreGeometry(savedWindows[i].window, savedWindows[i].geometry);
    }
}

function setLiveMode(output, count) {
    if (!output) {
        return;
    }

    var savedWindows = tiledWindows(output);

    detachWindows(savedWindows);
    countsByOutput[outputId(output)] = count;
    appliedOutputs[outputId(output)] = true;
    forgetZonesOnOutput(output);
    rebuildLiveTiles(output, count);
    restoreWindows(savedWindows);
}

function forgetZonesOnOutput(output) {
    var windows = workspace.windowList ? workspace.windowList() : workspace.stackingOrder;

    for (var i = 0; i < windows.length; i++) {
        if (windows[i].output === output) {
            delete zonesByWindow[windowKey(windows[i])];
        }
    }
}

function clearRootTile(root) {
    var guard = 0;
    while (root.tiles.length > 0 && guard < 20) {
        root.tiles[root.tiles.length - 1].remove();
        guard++;
    }
}

function moveRightEdge(root, index, x) {
    var geometry = root.tiles[index].relativeGeometry;
    root.tiles[index].relativeGeometry = rect(geometry.x, 0, x - geometry.x, 1);
}

// Moving one tile's right edge resizes only it and its right neighbour, and
// KWin silently refuses a move that would squeeze either below the minimum
// width. Move left-going edges left to right, then right-going edges right to
// left: every tile then stays at least as wide as its final 1/count width.
function normalizeRootTile(root, count) {
    var n = root.tiles.length;
    var epsilon = 0.0001;
    var i;

    for (i = 0; i < n - 1; i++) {
        var leftTarget = (i + 1) / count;
        var leftEdge = root.tiles[i].relativeGeometry;
        if (leftTarget < leftEdge.x + leftEdge.width - epsilon) {
            moveRightEdge(root, i, leftTarget);
        }
    }

    for (i = n - 2; i >= 0; i--) {
        var rightTarget = (i + 1) / count;
        var rightEdge = root.tiles[i].relativeGeometry;
        if (rightTarget > rightEdge.x + rightEdge.width + epsilon) {
            moveRightEdge(root, i, rightTarget);
        }
    }
}

function tilesAreEven(root) {
    var n = root.tiles.length;
    for (var i = 0; i < n; i++) {
        if (Math.abs(root.tiles[i].relativeGeometry.width - 1 / n) > 0.002) {
            return false;
        }
    }
    return true;
}

// Columns are always meant to be equal. Anything that leaves them uneven (an
// older KWin build, KWin's tile editor, a reload of saved tiles) is repaired
// here and logged, so the cause can be traced.
function keepColumnsEven() {
    var screens = workspace.screens;
    var desktops = workspace.desktops || [];

    for (var i = 0; i < screens.length; i++) {
        for (var d = 0; d < desktops.length; d++) {
            var root = workspace.rootTile(screens[i], desktops[d]);
            if (!root || root.tiles.length < 2 || tilesAreEven(root)) {
                continue;
            }
            normalizeRootTile(root, root.tiles.length);
            print("Ultrawide Zones: evened " + root.tiles.length + " uneven columns on " +
                  outputId(screens[i]) + " desktop " + String(desktops[d].id).substring(0, 8) +
                  (tilesAreEven(root) ? "" : " (still uneven)"));
        }
    }
}

function widestTile(root) {
    var widest = root.tiles[0];

    for (var i = 1; i < root.tiles.length; i++) {
        if (root.tiles[i].relativeGeometry.width > widest.relativeGeometry.width) {
            widest = root.tiles[i];
        }
    }
    return widest;
}

function rebuildRootTile(root, count) {
    clearRootTile(root);
    root.padding = 0;
    root.layoutDirection = 1;
    root.split(1);

    if (count === 1) {
        // Removing the second of two root children leaves the first one
        // stretched over the whole output; an unsplit root has no leaf tile.
        root.tiles[root.tiles.length - 1].remove();
        root.tiles[0].relativeGeometry = rect(0, 0, 1, 1);
        return;
    }

    // Splitting a root child horizontally adds a sibling to the root. Split
    // the widest tile each time so no tile drops below the patched KWin's 5%
    // minimum width (12 columns dip to 6.25% mid-build), or resizes fail.
    var guard = 0;
    while (root.tiles.length < count && guard < 20) {
        widestTile(root).split(1);
        guard++;
    }

    normalizeRootTile(root, count);
}

// KWin keeps a separate tile layout per virtual desktop, so rebuild every
// desktop's layout on the output, not only the current one.
function rebuildLiveTiles(output, count) {
    var desktops = workspace.desktops || [];

    for (var i = 0; i < desktops.length; i++) {
        var root = workspace.rootTile(output, desktops[i]);
        if (root) {
            rebuildRootTile(root, count);
        }
    }

    if (desktops.length === 0) {
        var manager = workspace.tilingForScreen(output);
        if (manager && manager.rootTile) {
            rebuildRootTile(manager.rootTile, count);
        }
    }
}

function restoreGeometry(window, geometry) {
    if (!window || !geometry) {
        return;
    }

    try {
        window.frameGeometry = geometry;
    } catch (error) {
        print("Ultrawide Zones: could not restore active window geometry: " + error);
    }
}

function zoneForPoint(area, point, count) {
    var relativeX = clamp(point.x - area.x, 0, area.width - 1);
    return clamp(Math.floor(relativeX / (area.width / count)), 0, count - 1);
}

function isShiftArmed() {
    return Date.now() <= shiftArmedUntil;
}

function isSpanArmed() {
    return Date.now() <= spanArmedUntil;
}

function selectionForMove(window, state) {
    var area = outputAreaForPoint(window, state.last);
    var count = outputCount(outputForPoint(window, state.last));
    var end = zoneForPoint(area, state.last, count);
    var start = state.span ? zoneForPoint(area, state.start, count) : end;
    var first = Math.min(start, end);
    var last = Math.max(start, end);
    var span = last - first + 1;

    return {
        area: area,
        start: first,
        span: span,
        frame: frameFor(area, first, span, count)
    };
}

function showSelectionOutline(window, state) {
    // KWin already draws a native outline whenever physical Alt is held
    // during a move. Drawing a second outline here causes competing previews.
    return;
}

function armShiftDrag() {
    shiftArmedUntil = Date.now() + DRAG_ARM_MS;

    for (var key in moveStates) {
        if (moveStates.hasOwnProperty(key)) {
            moveStates[key].shift = true;
            moveStates[key].last = cursorPoint();
            showSelectionOutline(moveStates[key].window, moveStates[key]);
        }
    }
}

function armSpanDrag() {
    shiftArmedUntil = Date.now() + DRAG_ARM_MS;
    spanArmedUntil = Date.now() + DRAG_ARM_MS;
    print("Ultrawide Zones: span drag armed");

    for (var key in moveStates) {
        if (moveStates.hasOwnProperty(key)) {
            moveStates[key].shift = true;
            if (!moveStates[key].span) {
                moveStates[key].span = true;
                moveStates[key].start = cursorPoint();
            }
            moveStates[key].last = cursorPoint();
            showSelectionOutline(moveStates[key].window, moveStates[key]);
        }
    }
}

function releaseDrag() {
    shiftArmedUntil = 0;
    spanArmedUntil = 0;

    if (Object.keys(moveStates).length === 0) {
        workspace.hideOutline();
    }
}

function maybeArmMoveState(state) {
    if (!state.shift && isShiftArmed()) {
        state.shift = true;
        state.start = cursorPoint();
        state.last = state.start;
    }

    if (!state.span && isSpanArmed()) {
        state.shift = true;
        state.span = true;
        state.start = cursorPoint();
        state.last = state.start;
    }
}

function beginMove(window) {
    if (!shouldPreserve(window)) {
        return;
    }

    var key = windowKey(window);
    var point = cursorPoint();
    moveStates[key] = {
        window: window,
        start: point,
        last: point,
        shift: isShiftArmed(),
        span: isSpanArmed()
    };
}

function stepMove(window) {
    var state = moveStates[windowKey(window)];
    if (!state) {
        return;
    }

    maybeArmMoveState(state);
    state.last = cursorPoint();
    showSelectionOutline(window, state);
}

function finishMove(window) {
    var key = windowKey(window);
    var state = moveStates[key];
    if (!state) {
        return;
    }

    delete moveStates[key];
    if (!state.shift) {
        return;
    }

    state.last = cursorPoint();
    var selection = selectionForMove(window, state);
    window.setMaximize(false, false);
    detachFromTile(window);
    window.frameGeometry = selection.frame;
    remember(window, selection.start, selection.span);
    workspace.hideOutline();
}

function connectWindowSignals(window) {
    return;
}

function connectExistingWindows() {
    var windows = workspace.windowList ? workspace.windowList() : workspace.stackingOrder;

    for (var i = 0; i < windows.length; i++) {
        connectWindowSignals(windows[i]);
    }
}

function inferZone(window) {
    var state = remembered(window);
    if (state) {
        return state;
    }

    var area = usableArea(window);
    var geometry = window.frameGeometry;
    var count = windowCount(window);
    var unit = area.width / count;
    var start = Math.round((geometry.x - area.x) / unit);
    var end = Math.round((geometry.x + geometry.width - area.x) / unit);

    start = clamp(start, 0, count - 1);
    end = clamp(end, start + 1, count);

    return {
        count: count,
        start: start,
        span: end - start
    };
}

function moveBy(delta) {
    var window = activeWindow();
    if (!window || window.specialWindow || window.fullScreen) {
        return;
    }

    var state = inferZone(window);
    applyZone(clamp(state.start + delta, 0, windowCount(window) - state.span), state.span);
}

function growRight() {
    var window = activeWindow();
    if (!window || window.specialWindow || window.fullScreen) {
        return;
    }

    var state = inferZone(window);
    applyZone(state.start, clamp(state.span + 1, 1, windowCount(window) - state.start));
}

function shrinkRight() {
    var window = activeWindow();
    if (!window || window.specialWindow || window.fullScreen) {
        return;
    }

    var state = inferZone(window);
    applyZone(state.start, clamp(state.span - 1, 1, windowCount(window) - state.start));
}

function growLeft() {
    var window = activeWindow();
    if (!window || window.specialWindow || window.fullScreen) {
        return;
    }

    var state = inferZone(window);
    if (state.start === 0) {
        return;
    }
    applyZone(state.start - 1, state.span + 1);
}

function shrinkLeft() {
    var window = activeWindow();
    if (!window || window.specialWindow || window.fullScreen) {
        return;
    }

    var state = inferZone(window);
    if (state.span <= 1) {
        return;
    }
    applyZone(state.start + 1, state.span - 1);
}

function centerSpan(span) {
    var count = windowCount(activeWindow());
    span = clamp(span, 1, count);
    applyZone(Math.floor((count - span) / 2), span);
}

function setMode(count) {
    var output = workspace.activeScreen;
    if (!output || !isValidMode(count)) {
        return;
    }

    var id = outputId(output);
    setLiveMode(output, count);
    callDBus(
        "org.powerhouse.UltrawideZones",
        "/org/powerhouse/UltrawideZones",
        "org.powerhouse.UltrawideZones",
        "SetOutputMode",
        id,
        count,
        function(ok) {
            print("Ultrawide Zones: " + id + " " + count + " columns service result: " + ok);
        }
    );
}

function applyOutputModes(onlyNew) {
    var screens = workspace.screens;

    for (var i = 0; i < screens.length; i++) {
        var id = outputId(screens[i]);
        if (onlyNew && appliedOutputs[id]) {
            continue;
        }
        setLiveMode(screens[i], outputCount(screens[i]));
        print("Ultrawide Zones: " + id + " has " + outputCount(screens[i]) + " columns");
    }
}

// The service returns "*=<default>;<output>=<count>;..." so one string call
// carries the global default and every saved per-output count.
function parseModes(text) {
    var parts = String(text).split(";");

    for (var i = 0; i < parts.length; i++) {
        var eq = parts[i].lastIndexOf("=");
        if (eq <= 0) {
            continue;
        }

        var id = parts[i].substring(0, eq);
        var count = parseInt(parts[i].substring(eq + 1), 10);
        if (!isValidMode(count)) {
            continue;
        }

        if (id === "*") {
            defaultCount = count;
        } else {
            countsByOutput[id] = count;
        }
    }
}

function loadModes() {
    callDBus(
        "org.powerhouse.UltrawideZones",
        "/org/powerhouse/UltrawideZones",
        "org.powerhouse.UltrawideZones",
        "GetOutputModes",
        function(text) {
            parseModes(text);
            modesLoaded = true;
            applyOutputModes(false);
        }
    );
}

function setOneOneThree() {
    setMode(5);
    var window = activeWindow();
    if (window && !window.specialWindow && !window.fullScreen) {
        applyZone(2, 3);
    }
}

registerShortcut("UltrawideZones1", "Ultrawide Zones: 1 Column", "Meta+Alt+1", function() {
    setMode(1);
});

registerShortcut("UltrawideZones2", "Ultrawide Zones: 2 Columns", "Meta+Alt+2", function() {
    setMode(2);
});

registerShortcut("UltrawideZones3", "Ultrawide Zones: 3 Columns", "Meta+Alt+3", function() {
    setMode(3);
});

registerShortcut("UltrawideZones4", "Ultrawide Zones: 4 Columns", "Meta+Alt+4", function() {
    setMode(4);
});

registerShortcut("UltrawideZones5", "Ultrawide Zones: 5 Columns", "Meta+Alt+5", function() {
    setMode(5);
});

registerShortcut("UltrawideZones6", "Ultrawide Zones: 6 Columns", "Meta+Alt+6", function() {
    setMode(6);
});

registerShortcut("UltrawideZones7", "Ultrawide Zones: 7 Columns", "Meta+Alt+7", function() {
    setMode(7);
});

registerShortcut("UltrawideZones8", "Ultrawide Zones: 8 Columns", "Meta+Alt+8", function() {
    setMode(8);
});

registerShortcut("UltrawideZonesShiftDrag", "Ultrawide Zones: Shift Drag", "none", function() {
    armShiftDrag();
});

registerShortcut("UltrawideZonesSpanDrag", "Ultrawide Zones: Span Drag", "none", function() {
    armSpanDrag();
});

registerShortcut("UltrawideZonesReleaseDrag", "Ultrawide Zones: Release Drag", "none", function() {
    releaseDrag();
});

registerShortcut("UltrawideZonesMoveLeft", "Ultrawide Zones: Move Left", "Meta+Alt+Shift+A", function() {
    moveBy(-1);
});

registerShortcut("UltrawideZonesMoveRight", "Ultrawide Zones: Move Right", "Meta+Alt+Shift+D", function() {
    moveBy(1);
});

registerShortcut("UltrawideZonesGrowRight", "Ultrawide Zones: Grow Right", "Meta+Alt+Shift+Right", function() {
    growRight();
});

registerShortcut("UltrawideZonesShrinkRight", "Ultrawide Zones: Shrink Right", "Meta+Alt+Ctrl+Right", function() {
    shrinkRight();
});

registerShortcut("UltrawideZonesGrowLeft", "Ultrawide Zones: Grow Left", "Meta+Alt+Shift+Left", function() {
    growLeft();
});

registerShortcut("UltrawideZonesShrinkLeft", "Ultrawide Zones: Shrink Left", "Meta+Alt+Ctrl+Left", function() {
    shrinkLeft();
});

registerShortcut("UltrawideZonesCenter", "Ultrawide Zones: Center Span", "Meta+Alt+C", function() {
    centerSpan(Math.min(3, windowCount(activeWindow())));
});

registerShortcut("UltrawideZonesOneOneThree", "Ultrawide Zones: 1:1:3", "Meta+Alt+M", function() {
    setOneOneThree();
});

// The Plasma panel widget acts on the active display, which only this script
// can see. activeScreen has no change signal, so poll it.
var reportedOutput = "";
var activeOutputTimer = new QTimer();

function reportActiveOutput() {
    var id = outputId(workspace.activeScreen);
    if (!id || id === reportedOutput) {
        return;
    }
    reportedOutput = id;
    callDBus(
        "org.powerhouse.UltrawideZones",
        "/org/powerhouse/UltrawideZones",
        "org.powerhouse.UltrawideZones",
        "SetActiveOutput",
        id
    );
}

function reportOutputs() {
    var names = [];
    var screens = workspace.screens;
    for (var i = 0; i < screens.length; i++) {
        names.push(outputId(screens[i]));
    }
    callDBus(
        "org.powerhouse.UltrawideZones",
        "/org/powerhouse/UltrawideZones",
        "org.powerhouse.UltrawideZones",
        "SetOutputs",
        names.join(";")
    );
}

// The service reconfigures KWin after the panel widget changes a column count;
// rebuild only the outputs whose saved count no longer matches their tiles.
function reloadChangedModes() {
    callDBus(
        "org.powerhouse.UltrawideZones",
        "/org/powerhouse/UltrawideZones",
        "org.powerhouse.UltrawideZones",
        "GetOutputModes",
        function(text) {
            parseModes(text);
            var screens = workspace.screens;
            for (var i = 0; i < screens.length; i++) {
                var id = outputId(screens[i]);
                var saved = isValidMode(countsByOutput[id]) ? countsByOutput[id] : defaultCount;
                if (saved !== outputCount(screens[i])) {
                    setLiveMode(screens[i], saved);
                    print("Ultrawide Zones: " + id + " now has " + saved + " columns");
                }
            }
        }
    );
}

workspace.windowAdded.connect(function(window) {
    connectWindowSignals(window);
});
options.configChanged.connect(function() {
    if (modesLoaded) {
        reloadChangedModes();
    }
});
activeOutputTimer.interval = 500;
activeOutputTimer.timeout.connect(reportActiveOutput);
activeOutputTimer.start();
var evenColumnsTimer = new QTimer();
evenColumnsTimer.interval = 3000;
evenColumnsTimer.timeout.connect(keepColumnsEven);
evenColumnsTimer.start();
workspace.windowActivated.connect(reportActiveOutput);
workspace.screensChanged.connect(function() {
    reportOutputs();
    if (modesLoaded) {
        applyOutputModes(true);
    }
});
connectExistingWindows();
loadModes();
reportOutputs();
