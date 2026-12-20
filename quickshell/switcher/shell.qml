import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Hyprland

ShellRoot {
    id: root

    readonly property string statePath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/hypr-switcher.state"
    readonly property color accent: "#e5484d"
    readonly property color accentSoft: "#33e5484d"

    property bool shown: false
    property bool animatingOut: false
    property var items: []
    property string orderKey: ""
    property string selectedAddr: ""
    property var appIndex: ({})
    property var pendingOrder: []

    // ---------- app icon lookup ----------

    function normKey(value) {
        return value ? String(value).toLowerCase().trim() : "";
    }

    function normAddr(value) {
        let s = String(value || "").toLowerCase().trim();
        if (s.startsWith("0x")) s = s.slice(2);
        return s;
    }

    function rebuildAppIndex() {
        let index = {};
        let entries = (DesktopEntries.applications && DesktopEntries.applications.values)
            ? DesktopEntries.applications.values : [];

        for (let i = 0; i < entries.length; i++) {
            let e = entries[i];
            if (!e || e.noDisplay) continue;
            let id = normKey(e.id).replace(/\.desktop$/, "");
            if (!id) continue;

            let keys = [id];
            let tail = id.substring(id.lastIndexOf(".") + 1);
            if (tail && tail !== id) keys.push(tail);
            if (e.startupClass) keys.push(normKey(e.startupClass));
            if (e.name) keys.push(normKey(e.name));
            if (e.command && e.command.length > 0) {
                let cmd = normKey(e.command[0]);
                keys.push(cmd.substring(cmd.lastIndexOf("/") + 1));
            }

            for (let k = 0; k < keys.length; k++) {
                let key = keys[k];
                if (key && index[key] === undefined) index[key] = e;
            }
        }

        root.appIndex = index;
    }

    function lookupEntry(rawApp) {
        let key = normKey(rawApp);
        if (!key) return null;

        let candidates = [key, key.replace(/\s+/g, "-"), key.replace(/\s+/g, ""), key.replace(/-/g, " ")];
        let tail = key.substring(key.lastIndexOf(".") + 1);
        if (tail && tail !== key) candidates.push(tail);

        for (let i = 0; i < candidates.length; i++) {
            let hit = root.appIndex[candidates[i]];
            if (hit) return hit;
        }

        if (typeof DesktopEntries.heuristicLookup === "function") {
            let found = DesktopEntries.heuristicLookup(String(rawApp));
            if (found) return found;
        }
        return null;
    }

    function iconSourceFor(rawApp) {
        let entry = root.lookupEntry(rawApp);
        let icon = (entry && entry.icon) ? String(entry.icon) : normKey(rawApp).replace(/\s+/g, "-");
        if (!icon) icon = "application-x-executable";

        if (icon.startsWith("file://") || icon.startsWith("image://") || icon.startsWith("http://") || icon.startsWith("https://")) return icon;
        if (icon.startsWith("/")) return "file://" + icon;
        return "image://icon/" + icon.replace(/\.(png|svg|xpm|ico)$/i, "");
    }

    // ---------- window list ----------

    function makeItems(order) {
        let toplevels = (Hyprland.toplevels && Hyprland.toplevels.values) ? Hyprland.toplevels.values : [];
        let byAddr = {};
        for (let i = 0; i < toplevels.length; i++) {
            let t = toplevels[i];
            if (t && t.address) byAddr[root.normAddr(t.address)] = t;
        }

        let out = [];
        for (let j = 0; j < order.length; j++) {
            let addr = root.normAddr(order[j]);
            let t = byAddr[addr];
            if (!t) continue;

            let ipc = t.lastIpcObject || {};
            let rawApp = (t.wayland && t.wayland.appId)
                ? t.wayland.appId
                : (ipc["class"] || ipc["initialClass"] || "");
            let wsObj = t.workspace || ipc.workspace || null;
            let wsId = (wsObj && wsObj.id !== undefined) ? wsObj.id : -1;
            let wsName = (wsObj && wsObj.name) ? String(wsObj.name) : (wsId >= 0 ? String(wsId) : "");
            let wsLabel = wsName.replace(/^special:/, "");
            let title = t.title || ipc.title || rawApp || "Untitled window";

            out.push({
                address: t.address,
                title: title,
                appId: rawApp,
                icon: root.iconSourceFor(rawApp),
                workspace: wsLabel,
                wayland: t.wayland
            });
        }
        return out;
    }

    function applyState(raw) {
        let lines = String(raw || "").trim().split("\n");
        if (lines.length === 0) return;

        if (lines[0] === "hide") {
            root.hide();
            return;
        }
        if (lines[0] !== "show" || !lines[1]) return;

        let parts = lines[1].split("|");
        let order = parts[0] ? parts[0].split(",").filter(s => s.length > 0) : [];
        let selected = parts[1] || "";
        if (order.length === 0) {
            root.hide();
            return;
        }

        if (Object.keys(root.appIndex).length === 0) root.rebuildAppIndex();

        root.pendingOrder = order;
        let key = order.join(",").toLowerCase();
        if (!root.shown || key !== root.orderKey) {
            root.orderKey = key;
            root.items = root.makeItems(order);
        }

        root.selectedAddr = selected;
        root.animatingOut = false;
        hideTimer.stop();
        root.shown = true;

        // On a fresh launch Hyprland's toplevel list may still be loading.
        if (root.items.length === 0) retryTimer.restart();
    }

    function hide() {
        if (!root.shown) return;
        root.shown = false;
        root.animatingOut = true;
        hideTimer.restart();
    }

    Component.onCompleted: root.rebuildAppIndex()

    Timer {
        id: hideTimer
        interval: 170
        repeat: false
        onTriggered: {
            root.animatingOut = false;
            root.items = [];
            root.orderKey = "";
            root.pendingOrder = [];
        }
    }

    // On a fresh launch Hyprland's toplevel list may still be loading.
    Timer {
        id: retryTimer
        interval: 80
        repeat: true
        onTriggered: {
            if (!root.shown) { stop(); return; }
            if (root.items.length === 0 && root.pendingOrder.length > 0) {
                let built = root.makeItems(root.pendingOrder);
                if (built.length > 0) {
                    root.items = built;
                    stop();
                }
            } else {
                stop();
            }
        }
    }

    FileView {
        id: stateFile
        path: root.statePath
        watchChanges: true
        preload: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let txt = typeof text === "function" ? text() : text;
            root.applyState(txt);
        }
    }

    // ---------- geometry ----------

    readonly property int tileW: 208
    readonly property int tileH: 172
    readonly property int tileGap: 8
    readonly property int panelPad: 18
    readonly property int count: items.length
    readonly property int screenW: (focusedScreen && focusedScreen.width > 0) ? focusedScreen.width : 1920
    readonly property int maxCols: Math.max(3, Math.min(7, Math.floor((screenW - 80 - panelPad * 2 + tileGap) / (tileW + tileGap))))
    readonly property int rows: count === 0 ? 1 : Math.ceil(count / maxCols)
    readonly property int cols: count === 0 ? 1 : Math.ceil(count / rows)
    readonly property real contentW: cols * tileW + Math.max(0, cols - 1) * tileGap
    readonly property real contentH: rows * tileH + Math.max(0, rows - 1) * tileGap
    readonly property real panelW: contentW + panelPad * 2
    readonly property real panelH: contentH + panelPad * 2

    readonly property var focusedScreen: {
        let fm = (typeof Hyprland !== "undefined" && Hyprland.focusedMonitor) ? Hyprland.focusedMonitor : null;
        if (fm && fm.name) {
            let match = Quickshell.screens.find(s => s.name === fm.name);
            if (match) return match;
        }
        return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
    }

    // ---------- overlay ----------

    PanelWindow {
        id: win
        visible: root.shown || root.animatingOut
        screen: root.focusedScreen

        WlrLayershell.namespace: "hypr-switcher"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        focusable: false
        color: "transparent"

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        // Purely visual: all input stays with the compositor / focused window.
        mask: Region {}

        Rectangle {
            anchors.fill: parent
            color: "#000000"
            opacity: root.shown ? 0.30 : 0.0
            Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
        }

        // soft shadow
        Rectangle {
            anchors.centerIn: panel
            width: panel.width + 20
            height: panel.height + 20
            radius: 30
            color: "#55000000"
            opacity: root.shown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
        }

        Rectangle {
            id: panel
            anchors.centerIn: parent
            width: root.panelW
            height: root.panelH
            radius: 22
            color: "#f2140f12"
            border.width: 1
            border.color: "#3dffffff"
            opacity: root.shown ? 1 : 0
            scale: root.shown ? 1.0 : 0.965
            Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

            Item {
                id: grid
                x: root.panelPad
                y: root.panelPad
                width: root.contentW
                height: root.contentH

                Repeater {
                    model: root.items

                    delegate: Item {
                        id: tile
                        required property var modelData
                        required property int index

                        readonly property bool selected: root.normAddr(root.selectedAddr) === root.normAddr(modelData.address)
                        readonly property int row: Math.floor(index / root.cols)
                        readonly property int col: index % root.cols
                        readonly property int itemsInRow: Math.min(root.cols, root.items.length - row * root.cols)
                        property bool iconFailed: false

                        width: root.tileW
                        height: root.tileH
                        x: (root.contentW - (itemsInRow * root.tileW + Math.max(0, itemsInRow - 1) * root.tileGap)) / 2
                           + col * (root.tileW + root.tileGap)
                        y: row * (root.tileH + root.tileGap)
                        z: selected ? 2 : 1
                        scale: selected ? 1.035 : 1.0
                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                        Rectangle {
                            anchors.fill: parent
                            radius: 14
                            color: tile.selected ? root.accentSoft : "#00000000"
                            border.width: 2
                            border.color: tile.selected ? root.accent : "#00000000"
                            Behavior on color { ColorAnimation { duration: 110 } }
                            Behavior on border.color { ColorAnimation { duration: 110 } }
                        }

                        ClippingRectangle {
                            id: thumb
                            x: 7
                            y: 7
                            width: tile.width - 14
                            height: 109
                            radius: 9
                            color: "#1c1518"
                            border.width: 1
                            border.color: "#26ffffff"

                            // Placeholder while the window capture arrives (or if it fails).
                            Text {
                                anchors.centerIn: parent
                                visible: capture.status !== Image.Ready
                                text: (tile.modelData.appId || "?").trim().charAt(0).toUpperCase()
                                color: "#6b5558"
                                font.family: "JetBrains Mono"
                                font.pixelSize: 34
                                font.bold: true
                            }

                            ScreencopyView {
                                id: capture
                                anchors.fill: parent
                                captureSource: tile.modelData.wayland
                                live: false
                            }
                        }

                        // app icon badge
                        Rectangle {
                            width: 32
                            height: 32
                            radius: 9
                            x: thumb.x + thumb.width - width - 7
                            y: thumb.y + thumb.height - height - 7
                            color: "#f5140f12"
                            border.width: 1
                            border.color: "#45ffffff"
                            z: 3

                            Text {
                                anchors.centerIn: parent
                                visible: badgeIcon.status !== Image.Ready
                                text: (tile.modelData.appId || "?").trim().charAt(0).toUpperCase()
                                color: "#f5e9e9"
                                font.family: "JetBrains Mono"
                                font.pixelSize: 15
                                font.bold: true
                            }

                            Image {
                                id: badgeIcon
                                anchors.centerIn: parent
                                width: 21
                                height: 21
                                source: tile.iconFailed ? "image://icon/application-x-executable" : tile.modelData.icon
                                fillMode: Image.PreserveAspectFit
                                sourceSize: Qt.size(21, 21)
                                smooth: true
                                onStatusChanged: {
                                    if (status === Image.Error && !tile.iconFailed) tile.iconFailed = true;
                                }
                            }
                        }

                        Text {
                            x: 6
                            y: thumb.y + thumb.height + 9
                            width: tile.width - 12
                            height: 18
                            text: tile.modelData.title
                            color: tile.selected ? "#fff4f4" : "#d9c9c9"
                            font.family: "JetBrains Mono"
                            font.pixelSize: 12
                            font.weight: tile.selected ? Font.DemiBold : Font.Medium
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }

                        Text {
                            x: 6
                            y: thumb.y + thumb.height + 28
                            width: tile.width - 12
                            visible: tile.modelData.workspace !== ""
                            text: "Workspace " + tile.modelData.workspace
                            color: tile.selected ? "#f0a3a6" : "#9d8b8b"
                            font.family: "JetBrains Mono"
                            font.pixelSize: 10
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                }
            }
        }
    }
}
