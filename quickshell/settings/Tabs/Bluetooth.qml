import "../"
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io

// Blueman-style device manager: known devices are always listed, search is a
// timed discovery, actions apply to the selected row (toolbar, double-click,
// or right-click menu). Pairing prompts come from blueman-applet's agent.
Item {
    id: page

    readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
    readonly property bool powered: adapter ? adapter.state === BluetoothAdapterState.Enabled : false
    readonly property bool scanning: adapter ? adapter.discovering : false
    readonly property bool blocked: adapter ? adapter.state === BluetoothAdapterState.Blocked : false
    readonly property int searchDuration: 60000
    readonly property string adapterStatusLabel: {
        if (!adapter)
            return "UNAVAILABLE";

        if (adapter.state === BluetoothAdapterState.Enabling)
            return "STARTING";

        if (adapter.state === BluetoothAdapterState.Disabling)
            return "TURNING OFF";

        if (blocked)
            return "BLOCKED";

        return powered ? "ON" : "OFF";
    }
    property string statusText: ""
    property real marginLeft: 0
    property real marginRight: 55
    property real marginTop: 0
    property real marginBottom: 0
    property int revision: 0
    property var sortedDevices: []
    property string orderKey: ""
    property string selectedAddr: ""
    property string renamingAddr: ""
    property string confirmRemoveAddr: ""
    property bool renamingAdapter: false
    property bool showUnnamed: false
    property double searchEnds: 0
    property double now: Date.now()
    // address -> { action, deadline }
    property var pending: ({})
    // "AA_BB_.." -> { card, active, profiles: [{ name, desc }] }
    property var cardProfiles: ({})
    property var menuDevice: null
    readonly property var selectedDevice: {
        page.revision;
        for (var i = 0; i < page.sortedDevices.length; i++) {
            if (page.sortedDevices[i].address === page.selectedAddr)
                return page.sortedDevices[i];

        }
        return null;
    }

    function icon(cp) {
        return String.fromCodePoint(cp);
    }

    function devName(d) {
        return d ? (d.name || d.deviceName || d.address || "device") : "";
    }

    function isUnnamed(d) {
        var n = d.name || d.deviceName || "";
        return n === "" || /^([0-9A-F]{2}[-:]){5}[0-9A-F]{2}$/i.test(n);
    }

    function isConnected(d) {
        return d && (d.connected || d.state === BluetoothDeviceState.Connected);
    }

    function deviceIcon(d) {
        var ic = d ? (d.icon || "") : "";
        if (ic.indexOf("headset") >= 0 || ic.indexOf("headphone") >= 0)
            return icon(0xF02CB);

        if (ic.indexOf("audio") >= 0)
            return icon(0xF04C3);

        if (ic.indexOf("gaming") >= 0)
            return icon(0xF0296);

        if (ic.indexOf("mouse") >= 0)
            return icon(0xF037D);

        if (ic.indexOf("keyboard") >= 0)
            return icon(0xF030C);

        if (ic.indexOf("phone") >= 0)
            return icon(0xF011C);

        if (ic.indexOf("computer") >= 0)
            return icon(0xF0322);

        if (ic.indexOf("video") >= 0)
            return icon(0xF0379);

        return icon(0xF00AF);
    }

    function deviceType(d) {
        var ic = d ? (d.icon || "") : "";
        var map = {
            "audio-headset": "Headset",
            "audio-headphones": "Headphones",
            "audio-card": "Audio device",
            "input-gaming": "Game controller",
            "input-mouse": "Mouse",
            "input-keyboard": "Keyboard",
            "input-tablet": "Tablet",
            "phone": "Phone",
            "computer": "Computer",
            "video-display": "Display",
            "camera-video": "Camera",
            "printer": "Printer"
        };
        return map[ic] || "Device";
    }

    function canSendFile(d) {
        var ic = d ? (d.icon || "") : "";
        return ic.indexOf("phone") >= 0 || ic.indexOf("computer") >= 0;
    }

    function setStatus(text) {
        page.statusText = text;
        if (text !== "")
            statusTimer.restart();
        else
            statusTimer.stop();
    }

    function resort() {
        var src = page.adapter && page.powered ? page.adapter.devices.values : [];
        var arr = [];
        for (var i = 0; i < src.length; i++) {
            var d = src[i];
            if (!d)
                continue;

            if (!page.showUnnamed && !d.paired && page.isUnnamed(d))
                continue;

            arr.push(d);
        }
        // connected, then paired, then discovered; alphabetical within each
        arr.sort(function(a, b) {
            var ra = page.isConnected(a) ? 0 : a.paired ? 1 : 2;
            var rb = page.isConnected(b) ? 0 : b.paired ? 1 : 2;
            if (ra !== rb)
                return ra - rb;

            return page.devName(a).toLowerCase().localeCompare(page.devName(b).toLowerCase());
        });
        var key = arr.map(function(d) {
            return d.address;
        }).join(",");
        if (key !== page.orderKey) {
            page.orderKey = key;
            page.sortedDevices = arr;
        }
        page.revision++;
    }

    // ── pending action bookkeeping ───────────────────────────────────
    function pendingFor(d) {
        page.revision;
        return d && page.pending[d.address] ? page.pending[d.address].action : "";
    }

    function setPending(d, action, ms) {
        var copy = Object.assign({}, page.pending);
        copy[d.address] = {
            "action": action,
            "deadline": Date.now() + ms
        };
        page.pending = copy;
    }

    function clearPending(d) {
        if (!page.pending[d.address])
            return ;

        var copy = Object.assign({}, page.pending);
        delete copy[d.address];
        page.pending = copy;
    }

    function findDevice(addr) {
        var src = page.adapter ? page.adapter.devices.values : [];
        for (var i = 0; i < src.length; i++) {
            if (src[i] && src[i].address === addr)
                return src[i];

        }
        return null;
    }

    function settle() {
        var t = Date.now();
        for (var addr in page.pending) {
            var p = page.pending[addr];
            var d = page.findDevice(addr);
            if (!d) {
                if (p.action === "forget")
                    page.setStatus("Device removed.");

                var copy = Object.assign({}, page.pending);
                delete copy[addr];
                page.pending = copy;
                continue;
            }
            var name = page.devName(d);
            if (p.action === "connect" && page.isConnected(d)) {
                page.clearPending(d);
                page.setStatus("Connected to " + name);
            } else if (p.action === "disconnect" && !d.connected && d.state === BluetoothDeviceState.Disconnected) {
                page.clearPending(d);
                page.setStatus("Disconnected from " + name);
            } else if (p.action === "pair" && d.paired) {
                d.trusted = true;
                page.setStatus("Paired with " + name);
                page.beginConnect(d);
            } else if (p.action === "forget" && !d.connected && d.state === BluetoothDeviceState.Disconnected) {
                page.clearPending(d);
                d.forget();
                page.setStatus("Removed " + name);
            } else if (t > p.deadline) {
                page.clearPending(d);
                if (p.action === "pair") {
                    d.cancelPair();
                    page.setStatus("Pairing failed or timed out for " + name + ".");
                } else if (p.action === "connect") {
                    page.setStatus("Connection failed or timed out for " + name + ".");
                } else if (p.action === "disconnect") {
                    page.setStatus("Could not disconnect " + name + ".");
                } else {
                    page.setStatus("Could not disconnect " + name + "; device was not removed.");
                }
            }
        }
    }

    // ── actions ──────────────────────────────────────────────────────
    function busy(d) {
        if (page.pendingFor(d) !== "" || d.pairing || d.state === BluetoothDeviceState.Connecting || d.state === BluetoothDeviceState.Disconnecting) {
            page.setStatus("Please wait for " + page.devName(d) + " to finish.");
            return true;
        }
        return false;
    }

    function beginPair(d) {
        if (!d || d.paired || page.busy(d))
            return ;

        if (d.blocked) {
            page.setStatus(page.devName(d) + " is blocked. Unblock it first.");
            return ;
        }
        page.stopSearch();
        page.setPending(d, "pair", 30000);
        page.setStatus("Pairing with " + page.devName(d) + "... confirm on the device if asked.");
        d.pair();
    }

    function beginConnect(d) {
        if (!d)
            return ;

        if (d.blocked) {
            page.setStatus(page.devName(d) + " is blocked. Unblock it first.");
            return ;
        }
        page.setPending(d, "connect", 18000);
        page.setStatus("Connecting to " + page.devName(d) + "...");
        d.connect();
    }

    function beginDisconnect(d) {
        if (!d || page.busy(d))
            return ;

        page.setPending(d, "disconnect", 10000);
        page.setStatus("Disconnecting from " + page.devName(d) + "...");
        d.disconnect();
    }

    // double-click / main toolbar button, like Blueman's connect toggle
    function primaryAction(d) {
        if (!d)
            return ;

        if (page.isConnected(d)) {
            page.beginDisconnect(d);
            return ;
        }
        if (page.busy(d))
            return ;

        if (!d.paired) {
            page.beginPair(d);
            return ;
        }
        page.beginConnect(d);
    }

    function toggleTrust(d) {
        if (!d)
            return ;

        d.trusted = !d.trusted;
        page.setStatus(page.devName(d) + (d.trusted ? " trusted" : " untrusted"));
    }

    function toggleBlock(d) {
        if (!d)
            return ;

        d.blocked = !d.blocked;
        page.setStatus(page.devName(d) + (d.blocked ? " blocked" : " unblocked"));
    }

    function startRename(d) {
        if (!d)
            return ;

        page.selectedAddr = d.address;
        page.renamingAddr = d.address;
    }

    function commitRename(d, text) {
        page.renamingAddr = "";
        var n = text.trim();
        if (!d || n === "" || n === page.devName(d))
            return ;

        d.name = n;
        page.setStatus("Renamed to " + n);
        page.resort();
    }

    // first call arms, second call (within 4 s) removes, like Blueman's confirm dialog
    function requestRemove(d) {
        if (!d)
            return ;

        if (page.confirmRemoveAddr !== d.address) {
            page.confirmRemoveAddr = d.address;
            confirmTimer.restart();
            page.setStatus("Click remove again to forget " + page.devName(d) + ".");
            return ;
        }
        page.confirmRemoveAddr = "";
        confirmTimer.stop();
        if (page.selectedAddr === d.address)
            page.selectedAddr = "";

        if (page.isConnected(d) || d.state !== BluetoothDeviceState.Disconnected) {
            page.setPending(d, "forget", 10000);
            page.setStatus("Disconnecting before removing " + page.devName(d) + "...");
            d.disconnect();
            return ;
        }
        d.forget();
        page.setStatus("Removed " + page.devName(d));
    }

    function sendFile(d) {
        if (!d)
            return ;

        Quickshell.execDetached(["blueman-sendto", "--device=" + d.address]);
    }

    function setProfile(d, profile) {
        var info = page.cardProfiles[d.address.replace(/:/g, "_")];
        if (!info)
            return ;

        Quickshell.execDetached(["pactl", "set-card-profile", info.card, profile.name]);
        page.setStatus(page.devName(d) + ": " + profile.desc);
        cardRefresh.restart();
    }

    function startSearch() {
        if (!page.powered)
            return ;

        page.searchEnds = Date.now() + page.searchDuration;
        page.adapter.discovering = true;
        page.setStatus("Searching for devices...");
    }

    function stopSearch() {
        page.searchEnds = 0;
        if (page.adapter && page.adapter.discovering)
            page.adapter.discovering = false;

    }

    function togglePower() {
        if (!page.adapter) {
            page.setStatus("Bluetooth service or adapter unavailable.");
            return ;
        }
        if (page.blocked) {
            page.setStatus("Unblocking Bluetooth...");
            Quickshell.execDetached(["rfkill", "unblock", "bluetooth"]);
            unblockPower.restart();
            return ;
        }
        if (page.adapter.state === BluetoothAdapterState.Enabling || page.adapter.state === BluetoothAdapterState.Disabling)
            return ;

        if (page.powered)
            page.stopSearch();

        page.adapter.enabled = !page.powered;
    }

    // Hidden → always visible → visible for 3 minutes → hidden
    function cycleVisibility() {
        if (!page.powered)
            return ;

        if (!page.adapter.discoverable) {
            page.adapter.discoverableTimeout = 0;
            page.adapter.discoverable = true;
            page.setStatus("Adapter always visible");
        } else if (page.adapter.discoverableTimeout === 0) {
            page.adapter.discoverable = false;
            page.adapter.discoverableTimeout = 180;
            page.adapter.discoverable = true;
            page.setStatus("Adapter visible for 3 minutes");
        } else {
            page.adapter.discoverable = false;
            page.setStatus("Adapter hidden");
        }
    }

    function visibilityLabel() {
        if (!page.adapter || !page.adapter.discoverable)
            return "HIDDEN";

        return page.adapter.discoverableTimeout === 0 ? "ALWAYS VISIBLE" : "VISIBLE " + Math.round(page.adapter.discoverableTimeout / 60) + " MIN";
    }

    function openMenu(d, x, y) {
        page.menuDevice = d;
        page.selectedAddr = d.address;
        pCards.running = true;
        menu.visible = true;
        menu.x = Math.max(0, Math.min(x, page.width - menu.width - 4));
        menu.y = Math.max(0, Math.min(y, page.height - menu.implicitHeight - 4));
    }

    function menuItems(d) {
        page.revision;
        if (!d)
            return [];

        var items = [];
        var conn = page.isConnected(d);
        items.push({
            "id": "connect",
            "label": conn ? "Disconnect" : (d.paired ? "Connect" : "Pair and connect"),
            "glyph": conn ? 0xF0338 : 0xF0337,
            "enabled": !d.blocked
        });
        if (!d.paired)
            items.push({
            "id": "pair",
            "label": "Pair",
            "glyph": 0xF0306,
            "enabled": !d.blocked
        });

        items.push({
            "id": "trust",
            "label": d.trusted ? "Untrust" : "Trust",
            "glyph": 0xF04CE,
            "enabled": true
        });
        items.push({
            "id": "block",
            "label": d.blocked ? "Unblock" : "Block",
            "glyph": 0xF0739,
            "enabled": true
        });
        items.push({
            "id": "rename",
            "label": "Rename...",
            "glyph": 0xF03EB,
            "enabled": true
        });
        if (page.canSendFile(d))
            items.push({
            "id": "send",
            "label": "Send a file...",
            "glyph": 0xF048A,
            "enabled": conn || d.paired
        });

        var info = conn ? page.cardProfiles[d.address.replace(/:/g, "_")] : null;
        if (info && info.profiles.length > 0) {
            items.push({
                "id": "header",
                "label": "AUDIO PROFILE"
            });
            for (var i = 0; i < info.profiles.length; i++) items.push({
                "id": "profile",
                "label": info.profiles[i].desc,
                "profile": info.profiles[i],
                "checked": info.profiles[i].name === info.active,
                "enabled": true
            })
        }
        items.push({
            "id": "header",
            "label": ""
        });
        items.push({
            "id": "remove",
            "label": page.confirmRemoveAddr === d.address ? "Click again to remove" : "Remove...",
            "glyph": 0xF01B4,
            "enabled": true,
            "danger": true
        });
        return items;
    }

    function runMenuItem(item) {
        var d = page.menuDevice;
        if (!d || !item.enabled)
            return ;

        if (item.id === "remove") {
            page.requestRemove(d);
            // first click only arms; keep the menu open for the confirm click
            if (page.confirmRemoveAddr === d.address)
                return ;

        }
        menu.visible = false;
        if (item.id === "connect")
            page.primaryAction(d);
        else if (item.id === "pair")
            page.beginPair(d);
        else if (item.id === "trust")
            page.toggleTrust(d);
        else if (item.id === "block")
            page.toggleBlock(d);
        else if (item.id === "rename")
            page.startRename(d);
        else if (item.id === "send")
            page.sendFile(d);
        else if (item.id === "profile")
            page.setProfile(d, item.profile);
    }

    onVisibleChanged: {
        if (!page.visible) {
            page.stopSearch();
            menu.visible = false;
        }
    }
    onPoweredChanged: {
        page.resort();
        if (!page.powered)
            page.searchEnds = 0;

        page.setStatus(page.powered ? "Bluetooth on" : "Bluetooth off");
    }
    onShowUnnamedChanged: page.resort()
    Component.onCompleted: {
        page.resort();
        pCards.running = true;
    }
    Component.onDestruction: page.stopSearch()

    Connections {
        function onValuesChanged() {
            page.resort();
        }

        target: page.adapter ? page.adapter.devices : null
        ignoreUnknownSignals: true
    }

    Timer {
        id: statusTimer

        interval: 5000
        onTriggered: page.statusText = ""
    }

    Timer {
        id: confirmTimer

        interval: 4000
        onTriggered: page.confirmRemoveAddr = ""
    }

    Timer {
        id: unblockPower

        interval: 800
        onTriggered: {
            if (page.adapter && !page.blocked)
                page.adapter.enabled = true;

        }
    }

    Timer {
        id: cardRefresh

        interval: 1200
        onTriggered: pCards.running = true
    }

    Timer {
        interval: 1000
        repeat: true
        running: page.adapter !== null
        onTriggered: {
            page.now = Date.now();
            page.settle();
            page.resort();
            if (page.searchEnds > 0 && page.now >= page.searchEnds) {
                page.stopSearch();
                page.setStatus("Search finished");
            }
        }
    }

    Process {
        id: pCards

        command: ["pactl", "-f", "json", "list", "cards"]

        stdout: StdioCollector {
            onStreamFinished: {
                var out = {};
                try {
                    var cards = JSON.parse(text);
                    for (var i = 0; i < cards.length; i++) {
                        var c = cards[i];
                        if (c.name.indexOf("bluez_card.") !== 0)
                            continue;

                        var profiles = [];
                        for (var key in c.profiles) {
                            var p = c.profiles[key];
                            if (key !== "off" && p.available !== false)
                                profiles.push({
                                "name": key,
                                "desc": (p.description || key).replace(/^High Fidelity Playback \(A2DP Sink, codec (.*)\)$/, "Hi-Fi playback  •  $1").replace(/^Headset Head Unit \(HSP\/HFP, codec (.*)\)$/, "Headset with mic  •  $1")
                            });

                        }
                        out[c.name.substring("bluez_card.".length)] = {
                            "card": c.name,
                            "active": c.active_profile,
                            "profiles": profiles
                        };
                    }
                } catch (e) {
                }
                page.cardProfiles = out;
                page.revision++;
            }
        }

    }

    component ToolBtn: Rectangle {
        id: tb

        property int glyph: 0
        property string label: ""
        property bool active: false
        property bool enabledBtn: true
        property bool danger: false

        signal clicked()

        implicitWidth: tbRow.implicitWidth + 20
        height: 30
        radius: Theme.radiusSm
        opacity: enabledBtn ? 1 : 0.35
        color: active ? Theme.alpha(Theme.accent, 0.12) : (tbMouse.containsMouse && enabledBtn ? Theme.bgHover : "transparent")
        border.width: 1
        border.color: active ? Theme.accent : (danger && enabledBtn && tbMouse.containsMouse ? Theme.danger : Theme.border)

        Row {
            id: tbRow

            anchors.centerIn: parent
            spacing: 6

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: tb.glyph ? String.fromCodePoint(tb.glyph) : ""
                color: tb.danger && tbMouse.containsMouse && tb.enabledBtn ? Theme.danger : (tb.active ? Theme.accent : Theme.textSoft)
                font.family: Theme.iconFont
                font.pixelSize: 13
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: tb.label
                color: tb.danger && tbMouse.containsMouse && tb.enabledBtn ? Theme.danger : (tb.active ? Theme.accent : Theme.textSoft)
                font.family: "Noto Sans"
                font.pixelSize: 9
                font.bold: true
                font.letterSpacing: 1
            }

        }

        MouseArea {
            id: tbMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: tb.enabledBtn ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: {
                if (tb.enabledBtn)
                    tb.clicked();

            }
        }

    }

    Column {
        id: main

        anchors.fill: parent
        anchors.leftMargin: page.marginLeft
        anchors.rightMargin: page.marginRight
        anchors.topMargin: page.marginTop
        anchors.bottomMargin: page.marginBottom
        spacing: 12

        Text {
            text: "BLUETOOTH"
            color: Theme.text
            font.family: "Noto Sans"
            font.pixelSize: 19
            font.letterSpacing: 3
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.border
        }

        // ── adapter card ─────────────────────────────────────────────
        Rectangle {
            id: adapterCard

            width: parent.width
            height: 56
            radius: Theme.radius
            color: Theme.bgCard
            border.width: 1
            border.color: page.powered ? Theme.borderAccent : Theme.border

            Text {
                id: adapterIcon

                x: 16
                anchors.verticalCenter: parent.verticalCenter
                text: page.icon(page.powered ? 0xF00AF : 0xF00B2)
                color: page.powered ? Theme.accent : Theme.textDim
                font.family: Theme.iconFont
                font.pixelSize: 20
            }

            Column {
                x: 50
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - powerSwitch.width - visBtn.width - 48
                spacing: 2

                Item {
                    width: parent.width
                    height: 17

                    Text {
                        visible: !page.renamingAdapter
                        width: Math.min(implicitWidth, parent.width)
                        text: page.adapter ? (page.adapter.name || page.adapter.adapterId) : "No adapter"
                        color: Theme.text
                        font.family: "Noto Sans"
                        font.pixelSize: 13
                        elide: Text.ElideRight

                        MouseArea {
                            anchors.fill: parent
                            enabled: page.adapter !== null
                            cursorShape: Qt.IBeamCursor
                            onClicked: {
                                adapterInput.text = page.adapter.name || "";
                                page.renamingAdapter = true;
                                adapterInput.forceActiveFocus();
                                adapterInput.selectAll();
                            }
                        }

                    }

                    TextInput {
                        id: adapterInput

                        visible: page.renamingAdapter
                        width: parent.width
                        color: Theme.text
                        selectionColor: Theme.alpha(Theme.accent, 0.3)
                        font.family: "Noto Sans"
                        font.pixelSize: 13
                        clip: true
                        onAccepted: {
                            var n = text.trim();
                            page.renamingAdapter = false;
                            if (n !== "" && page.adapter && n !== page.adapter.name) {
                                Quickshell.execDetached(["bluetoothctl", "system-alias", n]);
                                page.setStatus("Adapter renamed to " + n);
                            }
                        }
                        Keys.onEscapePressed: page.renamingAdapter = false
                        onActiveFocusChanged: {
                            if (!activeFocus)
                                page.renamingAdapter = false;

                        }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.bottom
                            height: 1
                            color: Theme.accent
                        }

                    }

                }

                Text {
                    text: page.adapter ? (page.adapter.adapterId + "  •  " + page.adapterStatusLabel + (page.adapter.pairable ? "  •  pairable" : "")) : "Waiting for Bluetooth service..."
                    color: Theme.textDim
                    font.family: "Noto Sans"
                    font.pixelSize: 9
                    font.letterSpacing: 0.5
                }

            }

            ToolBtn {
                id: visBtn

                anchors.right: powerSwitch.left
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                glyph: page.adapter && page.adapter.discoverable ? 0xF0208 : 0xF0209
                label: page.visibilityLabel()
                active: page.adapter ? page.adapter.discoverable : false
                enabledBtn: page.powered
                onClicked: page.cycleVisibility()
            }

            // power switch
            Rectangle {
                id: powerSwitch

                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                width: 44
                height: 24
                radius: 12
                color: page.powered ? Theme.accent : Theme.bgElev
                border.width: 1
                border.color: page.powered ? Theme.accent : Theme.borderStrong

                Rectangle {
                    width: 18
                    height: 18
                    radius: 9
                    anchors.verticalCenter: parent.verticalCenter
                    x: page.powered ? parent.width - width - 3 : 3
                    color: page.powered ? "#141418" : Theme.textDim

                    Behavior on x {
                        NumberAnimation {
                            duration: Theme.animFast
                            easing.type: Easing.OutCubic
                        }

                    }

                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: page.togglePower()
                }

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.animFast
                    }

                }

            }

        }

        // ── toolbar (acts on the selected device) ───────────────────
        Flow {
            width: parent.width
            spacing: 6
            visible: page.powered

            ToolBtn {
                glyph: 0xF0349
                label: page.scanning ? "STOP" : "SEARCH"
                active: page.scanning
                onClicked: page.scanning ? page.stopSearch() : page.startSearch()
            }

            ToolBtn {
                readonly property bool conn: page.isConnected(page.selectedDevice)

                glyph: conn ? 0xF0338 : 0xF0337
                label: conn ? "DISCONNECT" : "CONNECT"
                enabledBtn: page.selectedDevice !== null && !page.selectedDevice.blocked
                onClicked: page.primaryAction(page.selectedDevice)
            }

            ToolBtn {
                glyph: 0xF0306
                label: "PAIR"
                enabledBtn: page.selectedDevice !== null && !page.selectedDevice.paired && !page.selectedDevice.blocked
                onClicked: page.beginPair(page.selectedDevice)
            }

            ToolBtn {
                glyph: 0xF04CE
                label: page.selectedDevice && page.selectedDevice.trusted ? "UNTRUST" : "TRUST"
                active: page.selectedDevice !== null && page.selectedDevice.trusted
                enabledBtn: page.selectedDevice !== null
                onClicked: page.toggleTrust(page.selectedDevice)
            }

            ToolBtn {
                glyph: 0xF0739
                label: page.selectedDevice && page.selectedDevice.blocked ? "UNBLOCK" : "BLOCK"
                active: page.selectedDevice !== null && page.selectedDevice.blocked
                enabledBtn: page.selectedDevice !== null
                onClicked: page.toggleBlock(page.selectedDevice)
            }

            ToolBtn {
                glyph: 0xF03EB
                label: "RENAME"
                enabledBtn: page.selectedDevice !== null
                onClicked: page.startRename(page.selectedDevice)
            }

            ToolBtn {
                glyph: 0xF01B4
                label: page.selectedDevice && page.confirmRemoveAddr === page.selectedAddr ? "CONFIRM?" : "REMOVE"
                danger: true
                active: page.selectedDevice !== null && page.confirmRemoveAddr === page.selectedAddr
                enabledBtn: page.selectedDevice !== null
                onClicked: page.requestRemove(page.selectedDevice)
            }

        }

        // ── device list ──────────────────────────────────────────────
        Flickable {
            id: flick

            width: parent.width
            height: Math.max(0, parent.height - y - statusBar.height - main.spacing)
            clip: true
            contentWidth: width
            contentHeight: list.implicitHeight
            boundsBehavior: Flickable.StopAtBounds

            // click on empty space clears the selection
            MouseArea {
                width: flick.width
                height: Math.max(flick.height, list.implicitHeight)
                onClicked: {
                    page.selectedAddr = "";
                    page.renamingAddr = "";
                }
            }

            Column {
                id: list

                width: flick.width
                spacing: 6

                Item {
                    width: list.width
                    height: 150
                    visible: page.adapter !== null && !page.powered

                    Column {
                        anchors.centerIn: parent
                        spacing: 10

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: page.icon(0xF00B2)
                            color: Theme.textDim
                            font.family: Theme.iconFont
                            font.pixelSize: 26
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: page.blocked ? "BLUETOOTH IS BLOCKED" : "BLUETOOTH IS TURNED OFF"
                            color: Theme.textDim
                            font.family: "Noto Sans"
                            font.pixelSize: 11
                            font.letterSpacing: 1
                        }

                        ToolBtn {
                            anchors.horizontalCenter: parent.horizontalCenter
                            glyph: 0xF0425
                            label: page.blocked ? "UNBLOCK AND TURN ON" : "TURN BLUETOOTH ON"
                            onClicked: page.togglePower()
                        }

                    }

                }

                Item {
                    width: list.width
                    height: 112
                    visible: page.powered && page.sortedDevices.length === 0

                    Column {
                        anchors.centerIn: parent
                        spacing: 8

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: page.icon(0xF0349)
                            color: Theme.textDim
                            font.family: Theme.iconFont
                            font.pixelSize: 22
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: page.scanning ? "SEARCHING FOR DEVICES..." : "NO DEVICES"
                            color: Theme.textDim
                            font.family: "Noto Sans"
                            font.pixelSize: 11
                            font.letterSpacing: 1
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: page.scanning ? "Make your device discoverable." : "Press SEARCH to find nearby devices."
                            color: Theme.textFaint
                            font.family: "Noto Sans"
                            font.pixelSize: 9
                        }

                    }

                }

                Repeater {
                    id: repeater

                    model: page.sortedDevices

                    delegate: Rectangle {
                        id: card

                        required property BluetoothDevice modelData
                        readonly property bool isConnected: modelData.connected || modelData.state === BluetoothDeviceState.Connected
                        readonly property bool selected: page.selectedAddr === modelData.address
                        readonly property string pendingAction: page.pendingFor(modelData)
                        readonly property bool firstOfSection: {
                            var i = page.sortedDevices.indexOf(modelData);
                            if (i <= 0)
                                return true;

                            return page.sortedDevices[i - 1].paired !== modelData.paired;
                        }

                        width: list.width
                        height: 54 + (sectionLabel.visible ? 22 : 0)
                        color: "transparent"

                        Connections {
                            function onConnectedChanged() {
                                page.settle();
                                page.resort();
                            }

                            function onPairedChanged() {
                                page.settle();
                                page.resort();
                            }

                            function onStateChanged() {
                                page.settle();
                            }

                            target: card.modelData
                            ignoreUnknownSignals: true
                        }

                        Text {
                            id: sectionLabel

                            visible: card.firstOfSection
                            y: 4
                            x: 4
                            text: card.modelData.paired ? "MY DEVICES" : "NEARBY DEVICES"
                            color: Theme.textFaint
                            font.family: "Noto Sans"
                            font.pixelSize: 9
                            font.bold: true
                            font.letterSpacing: 1.5
                        }

                        Rectangle {
                            id: row

                            y: sectionLabel.visible ? 22 : 0
                            width: parent.width
                            height: 54
                            radius: Theme.radius
                            color: card.selected ? Theme.alpha(Theme.accent, 0.12) : rowMouse.containsMouse ? Theme.bgHover : card.isConnected ? Theme.alpha(Theme.accent, 0.05) : "transparent"
                            border.width: 1
                            border.color: card.selected ? Theme.accent : card.isConnected ? Theme.borderAccent : Theme.border
                            opacity: card.modelData.blocked ? 0.55 : 1

                            MouseArea {
                                id: rowMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: (mouse) => {
                                    if (page.renamingAddr !== card.modelData.address)
                                        page.renamingAddr = "";

                                    page.selectedAddr = card.modelData.address;
                                    if (mouse.button === Qt.RightButton) {
                                        var p = rowMouse.mapToItem(page, mouse.x, mouse.y);
                                        page.openMenu(card.modelData, p.x, p.y);
                                    }
                                }
                                onDoubleClicked: (mouse) => {
                                    if (mouse.button === Qt.LeftButton)
                                        page.primaryAction(card.modelData);

                                }
                            }

                            Text {
                                id: devIcon

                                x: 16
                                anchors.verticalCenter: parent.verticalCenter
                                width: 22
                                text: page.deviceIcon(card.modelData)
                                color: card.isConnected ? Theme.accent : Theme.textDim
                                font.family: Theme.iconFont
                                font.pixelSize: 18
                            }

                            Column {
                                x: 52
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(0, badges.x - x - 12)
                                spacing: 2

                                Item {
                                    width: parent.width
                                    height: 16

                                    Text {
                                        visible: page.renamingAddr !== card.modelData.address
                                        width: parent.width
                                        text: page.devName(card.modelData)
                                        elide: Text.ElideRight
                                        color: Theme.text
                                        font.family: "Noto Sans"
                                        font.pixelSize: 12
                                    }

                                    TextInput {
                                        id: renameInput

                                        visible: page.renamingAddr === card.modelData.address
                                        width: parent.width
                                        color: Theme.text
                                        selectionColor: Theme.alpha(Theme.accent, 0.3)
                                        font.family: "Noto Sans"
                                        font.pixelSize: 12
                                        clip: true
                                        onVisibleChanged: {
                                            if (visible) {
                                                text = page.devName(card.modelData);
                                                forceActiveFocus();
                                                selectAll();
                                            }
                                        }
                                        onAccepted: page.commitRename(card.modelData, text)
                                        Keys.onEscapePressed: page.renamingAddr = ""

                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.bottom
                                            height: 1
                                            color: Theme.accent
                                        }

                                    }

                                }

                                Text {
                                    width: parent.width
                                    text: {
                                        if (card.pendingAction === "pair" || card.modelData.pairing)
                                            return "Pairing...";

                                        if (card.pendingAction === "connect" || card.modelData.state === BluetoothDeviceState.Connecting)
                                            return "Connecting...";

                                        if (card.pendingAction === "disconnect" || card.pendingAction === "forget" || card.modelData.state === BluetoothDeviceState.Disconnecting)
                                            return "Disconnecting...";

                                        var parts = [page.deviceType(card.modelData), card.modelData.address];
                                        if (card.isConnected)
                                            parts.push("connected");

                                        return parts.join("  •  ");
                                    }
                                    color: card.pendingAction !== "" ? Theme.accent : card.isConnected ? Theme.accentSoft : Theme.textFaint
                                    font.family: "Noto Sans"
                                    font.pixelSize: 9
                                    elide: Text.ElideRight
                                }

                            }

                            // status indicators, like Blueman's right-hand icons
                            Row {
                                id: badges

                                anchors.right: parent.right
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 10

                                Text {
                                    visible: card.modelData.batteryAvailable
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: page.icon(0xF0079) + " " + Math.round(card.modelData.battery * 100) + "%"
                                    color: Theme.textSoft
                                    font.family: Theme.iconFont
                                    font.pixelSize: 11
                                }

                                Repeater {
                                    model: [{
                                        "on": card.isConnected,
                                        "glyph": 0xF0337,
                                        "tip": "Connected"
                                    }, {
                                        "on": card.modelData.paired,
                                        "glyph": 0xF0306,
                                        "tip": "Paired"
                                    }, {
                                        "on": card.modelData.trusted,
                                        "glyph": 0xF04CE,
                                        "tip": "Trusted"
                                    }, {
                                        "on": card.modelData.blocked,
                                        "glyph": 0xF0739,
                                        "tip": "Blocked"
                                    }]

                                    delegate: Text {
                                        required property var modelData

                                        visible: modelData.on
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: String.fromCodePoint(modelData.glyph)
                                        color: modelData.glyph === 0xF0739 ? Theme.danger : Theme.textDim
                                        font.family: Theme.iconFont
                                        font.pixelSize: 13

                                        ToolTip.visible: badgeMouse.containsMouse
                                        ToolTip.text: modelData.tip
                                        ToolTip.delay: 400

                                        MouseArea {
                                            id: badgeMouse

                                            anchors.fill: parent
                                            hoverEnabled: true
                                            acceptedButtons: Qt.NoButton
                                        }

                                    }

                                }

                            }

                        }

                    }

                }

            }

        }

        // ── status bar ───────────────────────────────────────────────
        Item {
            id: statusBar

            width: parent.width
            height: 26

            Rectangle {
                anchors.top: parent.top
                width: parent.width
                height: 1
                color: Theme.border
            }

            Rectangle {
                visible: page.scanning && page.searchEnds > 0
                anchors.top: parent.top
                height: 2
                width: parent.width * Math.max(0, Math.min(1, (page.searchEnds - page.now) / page.searchDuration))
                color: Theme.accent

                Behavior on width {
                    NumberAnimation {
                        duration: 1000
                    }

                }

            }

            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: 2
                width: parent.width - unnamedToggle.width - 12
                text: page.statusText !== "" ? page.statusText : page.scanning ? "Searching for devices..." : page.powered ? page.sortedDevices.length + " device" + (page.sortedDevices.length === 1 ? "" : "s") + "  •  double-click to connect, right-click for more" : ""
                color: page.statusText !== "" ? Theme.accent : Theme.textFaint
                font.family: "Noto Sans"
                font.pixelSize: 9
                elide: Text.ElideRight
            }

            Text {
                id: unnamedToggle

                visible: page.powered
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: 2
                text: (page.showUnnamed ? page.icon(0xF0132) : page.icon(0xF0131)) + "  SHOW UNNAMED"
                color: page.showUnnamed ? Theme.textSoft : Theme.textFaint
                font.family: Theme.iconFont
                font.pixelSize: 9

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: page.showUnnamed = !page.showUnnamed
                }

            }

        }

    }

    // ── right-click menu ────────────────────────────────────────────
    MouseArea {
        anchors.fill: parent
        visible: menu.visible
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: menu.visible = false
        z: 50
    }

    Rectangle {
        id: menu

        visible: false
        z: 51
        width: 280
        implicitHeight: menuCol.implicitHeight + 12
        height: implicitHeight
        radius: Theme.radiusSm
        color: Theme.glass
        border.width: 1
        border.color: Theme.borderStrong

        Column {
            id: menuCol

            x: 6
            y: 6
            width: parent.width - 12

            Repeater {
                model: menu.visible ? page.menuItems(page.menuDevice) : []

                delegate: Item {
                    id: mi

                    required property var modelData
                    readonly property bool isHeader: modelData.id === "header"

                    width: menuCol.width
                    height: isHeader ? (modelData.label === "" ? 9 : 24) : 28

                    Rectangle {
                        visible: mi.isHeader && mi.modelData.label === ""
                        anchors.centerIn: parent
                        width: parent.width - 8
                        height: 1
                        color: Theme.border
                    }

                    Text {
                        visible: mi.isHeader && mi.modelData.label !== ""
                        x: 10
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 4
                        text: mi.modelData.label
                        color: Theme.textFaint
                        font.family: "Noto Sans"
                        font.pixelSize: 8
                        font.bold: true
                        font.letterSpacing: 1.5
                    }

                    Rectangle {
                        visible: !mi.isHeader
                        anchors.fill: parent
                        radius: Theme.radiusXs
                        color: miMouse.containsMouse && mi.modelData.enabled ? Theme.bgHover : "transparent"
                        opacity: mi.modelData.enabled === false ? 0.4 : 1

                        Text {
                            x: 10
                            anchors.verticalCenter: parent.verticalCenter
                            width: 16
                            text: mi.modelData.id === "profile" ? (mi.modelData.checked ? page.icon(0xF012C) : "") : (mi.modelData.glyph ? String.fromCodePoint(mi.modelData.glyph) : "")
                            color: mi.modelData.danger ? Theme.danger : Theme.textSoft
                            font.family: Theme.iconFont
                            font.pixelSize: 12
                        }

                        Text {
                            x: 34
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x - 8
                            text: mi.modelData.label
                            elide: Text.ElideRight
                            color: mi.modelData.danger ? Theme.danger : Theme.text
                            font.family: "Noto Sans"
                            font.pixelSize: 11
                        }

                        MouseArea {
                            id: miMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: page.runMenuItem(mi.modelData)
                        }

                    }

                }

            }

        }

    }

}
