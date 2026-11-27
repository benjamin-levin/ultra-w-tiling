/*
    SPDX-FileCopyrightText: 2026 Powerhouse
    SPDX-License-Identifier: GPL-2.0-or-later

    Panel widget for Ultrawide Zones: shows "UW" over <rows>:<columns> of the
    active display and lets you pick both, like the macOS menu-bar app. All
    state lives in the Ultrawide Zones D-Bus service, reached through busctl.
*/

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.plasmoid

PlasmoidItem {
    id: root

    readonly property string busCall: "busctl --user call org.powerhouse.UltrawideZones /org/powerhouse/UltrawideZones org.powerhouse.UltrawideZones "
    readonly property var counts: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]

    property bool available: false
    property string activeOutput: ""
    // [{ name, columns, rows }] for every display the KWin script reported.
    property var layouts: []
    // The display the popup edits. It starts on the active display when the
    // popup opens; clicking the panel can move KWin's active display, so it
    // is not followed while the popup is open.
    property string selectedOutput: ""

    readonly property var activeLayout: layoutFor(activeOutput)
    readonly property var selectedLayout: layoutFor(selectedOutput)

    function layoutFor(name) {
        for (const layout of layouts) {
            if (layout.name === name) {
                return layout;
            }
        }
        return null;
    }

    function plural(count, word) {
        return count === 1 ? "1 " + word : count + " " + word + "s";
    }

    function describe(layout) {
        return layout.name + ": " + plural(layout.columns, "column") + " × " + plural(layout.rows, "row");
    }

    function poll() {
        executable.run(busCall + "GetLayouts");
    }

    function setCount(method, value) {
        executable.run(busCall + method + " si " + selectedOutput + " " + value);
    }

    // busctl prints: s "DP-1|DP-1:8:3;DP-2:3:6"
    function parseLayouts(stdout) {
        const match = /^s "(.*)"/.exec(stdout || "");
        available = match !== null;
        if (!match) {
            return;
        }
        const parts = match[1].split("|");
        activeOutput = parts[0];
        const parsed = [];
        for (const entry of (parts[1] || "").split(";")) {
            const fields = entry.split(":");
            if (fields.length === 3) {
                parsed.push({ name: fields[0], columns: parseInt(fields[1]), rows: parseInt(fields[2]) });
            }
        }
        layouts = parsed;
        if (!expanded || !layoutFor(selectedOutput)) {
            selectedOutput = activeOutput;
        }
    }

    onExpandedChanged: {
        if (expanded) {
            selectedOutput = activeOutput;
        }
    }

    toolTipMainText: "Ultrawide Zones"
    toolTipSubText: activeLayout ? describe(activeLayout) : "Ultrawide Zones service is not running"

    P5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []

        function run(command) {
            connectSource(command);
        }

        onNewData: (source, data) => {
            disconnectSource(source);
            if (source.endsWith("GetLayouts")) {
                root.parseLayouts(data["stdout"]);
            } else {
                root.poll();
            }
        }
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.poll()
    }

    compactRepresentation: MouseArea {
        Layout.minimumWidth: label.implicitWidth
        Layout.minimumHeight: label.implicitHeight
        onClicked: root.expanded = !root.expanded

        ColumnLayout {
            id: label
            anchors.centerIn: parent
            spacing: 0

            PlasmaComponents.Label {
                Layout.alignment: Qt.AlignHCenter
                text: "UW"
                font.bold: true
            }
            PlasmaComponents.Label {
                Layout.alignment: Qt.AlignHCenter
                text: root.activeLayout ? root.activeLayout.rows + ":" + root.activeLayout.columns : "!"
                font.bold: true
            }
        }
    }

    fullRepresentation: ColumnLayout {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 16
        spacing: Kirigami.Units.smallSpacing

        Kirigami.Heading {
            level: 4
            text: root.available ? "Ultrawide Zones" : "Ultrawide Zones service is not running"
        }

        GridLayout {
            columns: 2
            enabled: root.selectedLayout !== null

            PlasmaComponents.Label {
                text: "Display"
            }
            PlasmaComponents.ComboBox {
                Layout.fillWidth: true
                model: root.layouts.map(layout => layout.name === root.activeOutput ? layout.name + " (active)" : layout.name)
                currentIndex: root.layouts.findIndex(layout => layout.name === root.selectedOutput)
                onActivated: index => root.selectedOutput = root.layouts[index].name
            }

            PlasmaComponents.Label {
                text: "Columns"
            }
            PlasmaComponents.ComboBox {
                Layout.fillWidth: true
                model: root.counts.map(count => root.plural(count, "column"))
                currentIndex: root.selectedLayout ? root.selectedLayout.columns - 1 : -1
                onActivated: index => root.setCount("SetOutputColumns", index + 1)
            }

            PlasmaComponents.Label {
                text: "Rows"
            }
            PlasmaComponents.ComboBox {
                Layout.fillWidth: true
                model: root.counts.map(count => root.plural(count, "row"))
                currentIndex: root.selectedLayout ? root.selectedLayout.rows - 1 : -1
                onActivated: index => root.setCount("SetOutputRows", index + 1)
            }
        }

        PlasmaComponents.Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            opacity: 0.7
            text: "While Alt-dragging a window, A/Z change rows and C/X change columns on the display under the pointer."
        }
    }
}
