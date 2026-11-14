import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Mpris

// Previous caelestia-style lock UI (kept for reference; shell.qml loads Lock.qml).
// One monitor's lock UI: blurred desktop behind a card grid
// (weather / fetch / media | clock / avatar / password | gauges / notifications).
Item {
    id: ui
    required property var shell
    property string screenName: ""

    signal closeRequested

    // Design is laid out at 1920x1080 and scaled to the surface.
    readonly property real s: Math.min(width / 1920, height / 1080)

    readonly property color fg: "#e6e6e6"
    readonly property color dim: "#9a9a9a"
    readonly property color faint: "#5e5e5e"
    readonly property color tile: "#262626"
    readonly property string sans: "Rubik"
    readonly property string mono: "JetBrainsMono Nerd Font"
    readonly property string icons: "FiraCode Nerd Font Propo"

    focus: true
    Component.onCompleted: forceActiveFocus()

    Keys.onPressed: event => {
        if (shell.unlocking) return;
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            shell.submit();
        } else if (event.key === Qt.Key_Backspace) {
            shell.buffer = (event.modifiers & Qt.ControlModifier) ? "" : shell.buffer.slice(0, -1);
        } else if (event.key === Qt.Key_Escape) {
            if (shell.testMode && shell.buffer === "") ui.closeRequested();
            shell.buffer = "";
        } else if (event.text.length > 0 && event.text.charCodeAt(0) >= 0x20) {
            shell.buffer += event.text;
            if (shell.authState === "fail") shell.authState = "";
        }
        event.accepted = true;
    }

    // Keys only reach the item with active focus. After a resume the output
    // (and with it this surface) can be recreated and Hyprland may hand
    // keyboard focus back late, so retake it whenever the surface goes active,
    // and on any click as a fallback.
    Connections {
        target: ui.Window.window
        function onActiveChanged() {
            console.info("lock: surface", ui.screenName, "active =", ui.Window.active);
            if (ui.Window.active) ui.forceActiveFocus();
        }
    }
    onActiveFocusChanged: console.info("lock: ui", ui.screenName, "activeFocus =", activeFocus)

    MouseArea {
        anchors.fill: parent
        onPressed: mouse => { ui.forceActiveFocus(); mouse.accepted = false; }
    }

    // ---- background: grim shot of this output taken by lock.sh ----
    Image {
        id: shot
        anchors.fill: parent
        source: "file://" + Quickshell.env("XDG_RUNTIME_DIR") + "/qslock-" + ui.screenName + ".png"
        fillMode: Image.PreserveAspectCrop
        cache: false
        visible: false
    }
    MultiEffect {
        anchors.fill: parent
        source: shot
        visible: shot.status === Image.Ready
        blurEnabled: true
        blur: 1
        blurMax: 64
        saturation: -1
        autoPaddingEnabled: false
    }
    Rectangle {
        anchors.fill: parent
        color: shot.status === Image.Ready ? "#73000000" : "#101010"
    }

    // ---- main panel ----
    Rectangle {
        id: panel
        width: 1600 * ui.s
        height: 880 * ui.s
        anchors.centerIn: parent
        radius: 28 * ui.s
        color: "#141414"
        border.width: 1
        border.color: "#12ffffff"

        opacity: 0
        scale: 0.96
        Component.onCompleted: { opacity = 1; scale = 1; }
        states: State {
            when: ui.shell.unlocking
            PropertyChanges { panel.opacity: 0; panel.scale: 1.03 }
        }
        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }

        RowLayout {
            anchors.fill: parent
            anchors.margins: 18 * ui.s
            spacing: 18 * ui.s

            // =============== left column ===============
            ColumnLayout {
                Layout.preferredWidth: 470 * ui.s
                Layout.fillWidth: false
                Layout.fillHeight: true
                spacing: 18 * ui.s

                // ---- weather ----
                Card {
                    id: weatherCard
                    s: ui.s
                    Layout.fillWidth: true
                    Layout.preferredHeight: 190 * ui.s

                    readonly property var w: ui.shell.weather

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.topMargin: 18 * ui.s
                        text: "Weather"
                        color: ui.fg
                        font.family: ui.sans
                        font.pixelSize: 30 * ui.s
                        font.weight: Font.DemiBold
                    }
                    RowLayout {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 26 * ui.s
                        spacing: 22 * ui.s

                        Text {
                            text: weatherCard.w ? ui.weatherIcon(weatherCard.w.code, weatherCard.w.isDay) : "\u{F0590}"
                            color: ui.fg
                            font.family: ui.icons
                            font.pixelSize: 64 * ui.s
                        }
                        ColumnLayout {
                            spacing: 2 * ui.s
                            Text {
                                text: weatherCard.w ? ui.weatherText(weatherCard.w.code) : "No data"
                                color: ui.fg
                                font.family: ui.sans
                                font.pixelSize: 24 * ui.s
                                font.weight: Font.Medium
                            }
                            Text {
                                readonly property var w: weatherCard.w
                                text: w ? `Feels like ${Math.round(w.feels)}${w.unit}` + (ui.shell.weatherPlace ? ` · ${ui.shell.weatherPlace}` : "") : "open calweather once"
                                color: ui.dim
                                font.family: ui.sans
                                font.pixelSize: 15 * ui.s
                            }
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            readonly property var w: weatherCard.w
                            text: w ? `${Math.round(w.temp)}°` : ""
                            color: ui.fg
                            font.family: ui.sans
                            font.pixelSize: 54 * ui.s
                            font.weight: Font.Light
                        }
                    }
                }

                // ---- fetch ----
                Card {
                    s: ui.s
                    Layout.fillWidth: true
                    Layout.preferredHeight: 330 * ui.s

                    RowLayout {
                        id: fetchHead
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: 22 * ui.s
                        spacing: 14 * ui.s
                        Rectangle {
                            implicitWidth: 34 * ui.s
                            implicitHeight: 34 * ui.s
                            radius: 9 * ui.s
                            color: "#d0d0d0"
                            Text {
                                anchors.centerIn: parent
                                text: ">"
                                color: "#1a1a1a"
                                font.family: ui.mono
                                font.pixelSize: 18 * ui.s
                                font.bold: true
                            }
                        }
                        Text {
                            text: "archfetch.sh"
                            color: ui.fg
                            font.family: ui.mono
                            font.pixelSize: 17 * ui.s
                        }
                    }

                    RowLayout {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: fetchHead.bottom
                        anchors.leftMargin: 30 * ui.s
                        anchors.rightMargin: 22 * ui.s
                        anchors.topMargin: 26 * ui.s
                        spacing: 34 * ui.s

                        Text {
                            text: "\u{F08C7}"
                            color: ui.fg
                            font.family: ui.icons
                            font.pixelSize: 108 * ui.s
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 12 * ui.s
                            rowSpacing: 10 * ui.s
                            Repeater {
                                model: [
                                    ["OS", "Arch Linux"],
                                    ["WM", "Hyprland"],
                                    ["USER", Quickshell.env("USER")],
                                    ["UP", ui.fmtUptime(ui.shell.uptime)]
                                ]
                                delegate: Text {
                                    required property var modelData
                                    required property int index
                                    Layout.row: Math.floor(index)
                                    Layout.column: 0
                                    text: modelData[0]
                                    color: ui.fg
                                    font.family: ui.mono
                                    font.pixelSize: 17 * ui.s
                                }
                            }
                            Repeater {
                                model: [
                                    "Arch Linux",
                                    "Hyprland",
                                    Quickshell.env("USER"),
                                    ui.fmtUptime(ui.shell.uptime)
                                ]
                                delegate: Text {
                                    required property var modelData
                                    required property int index
                                    Layout.row: index
                                    Layout.column: 1
                                    Layout.fillWidth: true
                                    text: ": " + modelData
                                    elide: Text.ElideRight
                                    color: ui.dim
                                    font.family: ui.mono
                                    font.pixelSize: 17 * ui.s
                                }
                            }
                        }
                    }

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 30 * ui.s
                        spacing: 18 * ui.s
                        Repeater {
                            model: ["#2a2a2a"].concat(ui.shell.walColors)
                            delegate: Rectangle {
                                required property color modelData
                                width: 30 * ui.s
                                height: 30 * ui.s
                                radius: width / 2
                                color: modelData
                            }
                        }
                    }
                }

                // ---- media ----
                Card {
                    id: media
                    s: ui.s
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    readonly property var player: {
                        const ps = Mpris.players.values;
                        return ps.find(p => p.isPlaying) ?? ps[0] ?? null;
                    }

                    Image {
                        id: art
                        anchors.fill: parent
                        source: media.player?.trackArtUrl ?? ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        visible: false
                    }
                    Rectangle {
                        id: artMask
                        anchors.fill: parent
                        radius: media.radius
                        layer.enabled: true
                        visible: false
                    }
                    MultiEffect {
                        id: artBlur
                        anchors.fill: parent
                        source: art
                        visible: false
                        blurEnabled: true
                        blur: 0.4
                        blurMax: 32
                        brightness: -0.4
                        autoPaddingEnabled: false
                        layer.enabled: true
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: artBlur
                        visible: art.status === Image.Ready
                        maskEnabled: true
                        maskSource: artMask
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: 18 * ui.s
                        text: media.player ? "Now playing" : "Nothing playing"
                        color: ui.dim
                        font.family: ui.mono
                        font.pixelSize: 14 * ui.s
                    }
                    Column {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -24 * ui.s
                        width: parent.width - 48 * ui.s
                        spacing: 6 * ui.s
                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: media.player?.trackArtist || (media.player ? "Unknown artist" : "")
                            color: ui.fg
                            font.family: ui.mono
                            font.pixelSize: 22 * ui.s
                            font.bold: true
                        }
                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: media.player?.trackTitle ?? ""
                            color: ui.fg
                            font.family: ui.mono
                            font.pixelSize: 17 * ui.s
                        }
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 18 * ui.s
                        spacing: 16 * ui.s
                        visible: media.player !== null
                        Repeater {
                            model: [
                                { glyph: "\u{F04AE}", act: () => media.player.previous(), big: false },
                                { glyph: media.player?.isPlaying ? "\u{F03E4}" : "\u{F040A}", act: () => media.player.togglePlaying(), big: true },
                                { glyph: "\u{F04AD}", act: () => media.player.next(), big: false }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                width: (modelData.big ? 54 : 44) * ui.s
                                height: width
                                radius: width / 2
                                anchors.verticalCenter: parent.verticalCenter
                                color: btn.containsMouse ? "#40ffffff" : "#26ffffff"
                                Text {
                                    anchors.centerIn: parent
                                    text: parent.modelData.glyph
                                    color: ui.fg
                                    font.family: ui.icons
                                    font.pixelSize: (parent.modelData.big ? 26 : 20) * ui.s
                                }
                                MouseArea {
                                    id: btn
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: parent.modelData.act()
                                }
                            }
                        }
                    }
                }
            }

            // =============== center column ===============
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: 60 * ui.s
                    spacing: 10 * ui.s

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 10 * ui.s
                        Text {
                            id: hhmm
                            text: Qt.formatDateTime(ui.shell.now, "hh:mm AP").split(" ")[0]
                            color: "#b5b5b5"
                            font.family: ui.sans
                            font.pixelSize: 104 * ui.s
                            font.weight: Font.Bold
                        }
                        Text {
                            anchors.baseline: hhmm.baseline
                            text: Qt.formatDateTime(ui.shell.now, "AP")
                            color: ui.fg
                            font.family: ui.sans
                            font.pixelSize: 50 * ui.s
                            font.weight: Font.Bold
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Qt.formatDateTime(ui.shell.now, "dddd, d MMMM yyyy")
                        color: ui.fg
                        font.family: ui.mono
                        font.pixelSize: 28 * ui.s
                        font.bold: true
                    }
                }

                // avatar (~/.face if present, masked to a circle)
                Rectangle {
                    id: avatar
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 30 * ui.s
                    width: 220 * ui.s
                    height: width
                    radius: width / 2
                    color: ui.tile

                    Image {
                        id: face
                        anchors.fill: parent
                        source: "file://" + ui.shell.home + "/.face"
                        fillMode: Image.PreserveAspectCrop
                        visible: false
                    }
                    Rectangle {
                        id: faceMask
                        anchors.fill: parent
                        radius: width / 2
                        layer.enabled: true
                        visible: false
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: face
                        visible: face.status === Image.Ready
                        maskEnabled: true
                        maskSource: faceMask
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: face.status !== Image.Ready
                        text: "\u{F0013}"
                        color: "#bdbdbd"
                        font.family: ui.icons
                        font.pixelSize: 120 * ui.s
                    }
                }

                // password pill
                Rectangle {
                    id: pill
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: avatar.bottom
                    anchors.topMargin: 56 * ui.s
                    width: 440 * ui.s
                    height: 52 * ui.s
                    radius: height / 2
                    color: ui.shell.authState === "fail" ? "#3a2222" : ui.tile
                    border.width: 1
                    border.color: ui.shell.buffer.length > 0 ? "#30ffffff" : "#10ffffff"
                    Behavior on color { ColorAnimation { duration: 200 } }

                    property real shakeX: 0
                    transform: Translate { x: pill.shakeX }
                    SequentialAnimation {
                        id: shake
                        loops: 1
                        NumberAnimation { target: pill; property: "shakeX"; to: 12 * ui.s; duration: 50 }
                        NumberAnimation { target: pill; property: "shakeX"; to: -12 * ui.s; duration: 80 }
                        NumberAnimation { target: pill; property: "shakeX"; to: 8 * ui.s; duration: 70 }
                        NumberAnimation { target: pill; property: "shakeX"; to: -4 * ui.s; duration: 60 }
                        NumberAnimation { target: pill; property: "shakeX"; to: 0; duration: 50 }
                    }
                    Connections {
                        target: ui.shell
                        function onAuthStateChanged() {
                            if (ui.shell.authState === "fail") shake.restart();
                        }
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 20 * ui.s
                        anchors.verticalCenter: parent.verticalCenter
                        text: "\u{F033E}"
                        color: ui.dim
                        font.family: ui.icons
                        font.pixelSize: 20 * ui.s
                    }

                    // placeholder / status
                    Text {
                        anchors.centerIn: parent
                        visible: ui.shell.buffer.length === 0
                        text: ui.shell.authState === "busy" ? "Checking…"
                            : ui.shell.authState === "fail" ? "Incorrect password"
                            : "Enter your password"
                        color: ui.shell.authState === "fail" ? "#e08a8a" : ui.faint
                        font.family: ui.sans
                        font.pixelSize: 16 * ui.s
                    }

                    // typed characters, shared across monitors via shell.buffer
                    Row {
                        anchors.centerIn: parent
                        spacing: 8 * ui.s
                        Repeater {
                            model: Math.min(ui.shell.buffer.length, 24)
                            delegate: Rectangle {
                                width: 10 * ui.s
                                height: width
                                radius: width / 2
                                color: ui.fg
                                scale: 0
                                Component.onCompleted: scale = 1
                                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                            }
                        }
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.rightMargin: 8 * ui.s
                        anchors.verticalCenter: parent.verticalCenter
                        width: 38 * ui.s
                        height: width
                        radius: width / 2
                        color: go.containsMouse ? "#38ffffff" : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: "\u{F0054}"
                            color: ui.fg
                            font.family: ui.icons
                            font.pixelSize: 20 * ui.s
                        }
                        MouseArea {
                            id: go
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: ui.shell.submit()
                        }
                    }
                }
            }

            // =============== right column ===============
            ColumnLayout {
                Layout.preferredWidth: 470 * ui.s
                Layout.fillWidth: false
                Layout.fillHeight: true
                spacing: 18 * ui.s

                // ---- gauges ----
                Card {
                    s: ui.s
                    Layout.fillWidth: true
                    Layout.preferredHeight: 440 * ui.s

                    GridLayout {
                        anchors.fill: parent
                        anchors.margins: 16 * ui.s
                        columns: 2
                        rowSpacing: 16 * ui.s
                        columnSpacing: 16 * ui.s

                        Gauge {
                            s: ui.s; Layout.fillWidth: true; Layout.fillHeight: true
                            icon: "\u{F061A}"; value: ui.shell.cpu
                            label: Math.round(ui.shell.cpu * 100) + "%"
                        }
                        Gauge {
                            s: ui.s; Layout.fillWidth: true; Layout.fillHeight: true
                            icon: "\u{F050F}"; value: ui.shell.temp / 100
                            label: Math.round(ui.shell.temp) + "°C"
                        }
                        Gauge {
                            s: ui.s; Layout.fillWidth: true; Layout.fillHeight: true
                            icon: "\u{F035B}"; value: ui.shell.ram
                            label: Math.round(ui.shell.ram * 100) + "%"
                        }
                        Gauge {
                            s: ui.s; Layout.fillWidth: true; Layout.fillHeight: true
                            icon: "\u{F02CA}"; value: ui.shell.disk
                            label: Math.round(ui.shell.disk * 100) + "%"
                        }
                    }
                }

                // ---- notifications ----
                Card {
                    s: ui.s
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    // Group consecutive history by app, newest first (max 3 groups x 3 lines).
                    readonly property var groups: {
                        const out = [];
                        for (const n of ui.shell.notifs) {
                            let g = out.find(x => x.app === n.app);
                            if (!g) {
                                if (out.length === 3) continue;
                                g = { app: n.app, icon: n.icon, time: n.time, items: [] };
                                out.push(g);
                            }
                            if (g.items.length < 3) g.items.push(n);
                        }
                        return out;
                    }

                    Text {
                        id: notifHead
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: 18 * ui.s
                        text: ui.shell.notifs.length === 0 ? "No notifications"
                            : ui.shell.notifs.length + " notification" + (ui.shell.notifs.length === 1 ? "" : "s")
                        color: ui.dim
                        font.family: ui.mono
                        font.pixelSize: 15 * ui.s
                    }

                    Column {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: notifHead.bottom
                        anchors.margins: 14 * ui.s
                        spacing: 10 * ui.s

                        Repeater {
                            model: parent.parent.groups
                            delegate: Rectangle {
                                id: grp
                                required property var modelData
                                width: parent.width
                                height: grpCol.implicitHeight + 24 * ui.s
                                radius: 14 * ui.s
                                color: ui.tile

                                // app icon
                                Rectangle {
                                    id: appIcon
                                    x: 14 * ui.s
                                    y: 14 * ui.s
                                    width: 34 * ui.s
                                    height: width
                                    radius: width / 2
                                    color: "#333333"
                                    IconImage {
                                        id: iconImg
                                        anchors.centerIn: parent
                                        implicitSize: 24 * ui.s
                                        source: ui.iconFor(grp.modelData.icon, grp.modelData.app)
                                        visible: status === Image.Ready
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        visible: !iconImg.visible
                                        text: grp.modelData.app.charAt(0).toUpperCase()
                                        color: ui.fg
                                        font.family: ui.sans
                                        font.pixelSize: 16 * ui.s
                                        font.bold: true
                                    }
                                }

                                Column {
                                    id: grpCol
                                    anchors.left: appIcon.right
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.leftMargin: 12 * ui.s
                                    anchors.rightMargin: 14 * ui.s
                                    anchors.topMargin: 12 * ui.s
                                    spacing: 3 * ui.s

                                    Item {
                                        width: parent.width
                                        height: appName.implicitHeight
                                        Text {
                                            id: appName
                                            text: grp.modelData.app
                                            color: ui.dim
                                            font.family: ui.sans
                                            font.pixelSize: 13 * ui.s
                                        }
                                        Text {
                                            anchors.right: parent.right
                                            text: ui.ago(grp.modelData.time)
                                            color: ui.faint
                                            font.family: ui.sans
                                            font.pixelSize: 13 * ui.s
                                        }
                                    }
                                    Repeater {
                                        model: grp.modelData.items
                                        delegate: Text {
                                            required property var modelData
                                            width: grpCol.width
                                            elide: Text.ElideRight
                                            textFormat: Text.StyledText
                                            text: `<font color="${ui.fg}">${ui.esc(modelData.summary)}</font>`
                                                + (modelData.body ? ` <font color="${ui.dim}">${ui.esc(modelData.body.split("\n")[0])}</font>` : "")
                                            font.family: ui.sans
                                            font.pixelSize: 15 * ui.s
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- helpers ----
    function fmtUptime(sec) {
        const d = Math.floor(sec / 86400), h = Math.floor(sec % 86400 / 3600), m = Math.floor(sec % 3600 / 60);
        const parts = [];
        if (d) parts.push(d + (d === 1 ? " day" : " days"));
        if (h) parts.push(h + (h === 1 ? " hour" : " hours"));
        if (m || parts.length === 0) parts.push(m + (m === 1 ? " min" : " mins"));
        return parts.join(", ");
    }

    function ago(t) {
        const dt = Math.max(0, Math.floor(shell.now.getTime() / 1000) - t);
        if (dt < 60) return "now";
        if (dt < 3600) return Math.floor(dt / 60) + "m";
        if (dt < 86400) return Math.floor(dt / 3600) + "h";
        return Math.floor(dt / 86400) + "d";
    }

    function esc(s) {
        return String(s ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }

    function iconFor(icon, app) {
        if (icon && icon.startsWith("/")) return "file://" + icon;
        if (icon && icon.startsWith("file://")) return icon;
        return Quickshell.iconPath(icon || app.toLowerCase(), true);
    }

    // Same Open-Meteo mapping as calweather.
    function weatherIcon(code, isDay) {
        if (code === 0) return isDay ? "\u{F0599}" : "\u{F0594}";
        if (code <= 2) return isDay ? "\u{F0595}" : "\u{F0F31}";
        if (code === 3) return "\u{F0590}";
        if (code === 45 || code === 48) return "\u{F0591}";
        if (code >= 51 && code <= 67) return code >= 63 ? "\u{F0596}" : "\u{F0597}";
        if (code >= 71 && code <= 77) return "\u{F0598}";
        if (code >= 80 && code <= 82) return "\u{F0596}";
        if (code === 85 || code === 86) return "\u{F067F}";
        if (code >= 95) return "\u{F0593}";
        return "\u{F0590}";
    }

    function weatherText(code) {
        if (code === 0) return "Clear";
        if (code === 1) return "Mostly clear";
        if (code === 2) return "Partly cloudy";
        if (code === 3) return "Overcast";
        if (code === 45 || code === 48) return "Fog";
        if (code >= 51 && code <= 57) return "Drizzle";
        if (code >= 61 && code <= 67) return "Rain";
        if (code >= 71 && code <= 77) return "Snow";
        if (code >= 80 && code <= 82) return "Showers";
        if (code === 85 || code === 86) return "Snow showers";
        if (code >= 95) return "Thunderstorm";
        return "—";
    }
}
