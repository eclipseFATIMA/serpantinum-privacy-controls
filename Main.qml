import QtQuick
import Quickshell.Services.Pipewire
import qs.sdk
import "PrivacyHelpers.js" as Priv

PluginMain {
    id: root

    property var entries: []
    property int micCount: 0
    property int cameraCount: 0
    property int screenCount: 0
    property bool hasActive: false

    property bool defaultMicMuted: false
    property bool hasDefaultMic: false
    property string defaultMicName: ""

    property bool cameraMuted: false
    property bool hasCameraDevice: false
    property string cameraName: ""
    property string errorText: ""

    property string _entriesSig: ""
    property var _seenKeys: ({})
    property var _nodeMap: ({})
    property var _cameraNodeNames: []
    property var _savedCameraLinks: []
    property bool _startupSettled: false

    readonly property var linkGroups: (Pipewire && Pipewire.linkGroups && Pipewire.linkGroups.values) ? [...Pipewire.linkGroups.values] : []
    readonly property var allNodes: (Pipewire && Pipewire.nodes && Pipewire.nodes.values) ? [...Pipewire.nodes.values] : []

    // IMPORTANT: do NOT require `.audio` here — `.audio` only binds AFTER PwObjectTracker tracks the node!
    readonly property var defaultMicNode: {
        if (Pipewire && Pipewire.defaultAudioSource) {
            return Pipewire.defaultAudioSource;
        }
        for (var i = 0; i < root.allNodes.length; i++) {
            var n = root.allNodes[i];
            if (n && !n.isStream && !n.isSink && Priv.isMicrophoneSource(n)) {
                return n;
            }
        }
        return null;
    }

    // Track ALL PipeWire nodes + defaultAudioSource + linkGroups so `.audio` and `.properties` are always live
    PwObjectTracker {
        objects: {
            var list = root.allNodes.slice();
            if (Pipewire && Pipewire.defaultAudioSource && list.indexOf(Pipewire.defaultAudioSource) < 0) {
                list.push(Pipewire.defaultAudioSource);
            }
            var groups = root.linkGroups;
            for (var i = 0; i < groups.length; i++) {
                var g = groups[i];
                if (!g) continue;
                list.push(g);
                if (g.source && list.indexOf(g.source) < 0) list.push(g.source);
                if (g.target && list.indexOf(g.target) < 0) list.push(g.target);
            }
            return list;
        }
    }

    Timer {
        id: rebuildTimer
        interval: 50
        repeat: false
        onTriggered: root.rebuild()
    }

    Timer {
        id: startupTimer
        interval: 2000
        repeat: false
        onTriggered: {
            root._startupSettled = true;
            root.rebuild();
        }
    }

    function scheduleRebuild() {
        if (!rebuildTimer.running) rebuildTimer.start();
    }

    function refresh() {
        rebuildTimer.stop();
        root.rebuild();
    }

    Connections {
        target: Pipewire ? Pipewire.linkGroups : null
        ignoreUnknownSignals: true
        function onValuesChanged() { root.scheduleRebuild(); }
    }

    Connections {
        target: Pipewire ? Pipewire.nodes : null
        ignoreUnknownSignals: true
        function onValuesChanged() { root.scheduleRebuild(); }
    }

    Connections {
        target: Pipewire || null
        ignoreUnknownSignals: true
        function onDefaultAudioSourceChanged() { root.scheduleRebuild(); }
    }

    Connections {
        target: root.defaultMicNode || null
        ignoreUnknownSignals: true
        function onAudioChanged() { root.scheduleRebuild(); }
        function onReadyChanged() { root.scheduleRebuild(); }
    }

    Connections {
        target: root.defaultMicNode && root.defaultMicNode.audio ? root.defaultMicNode.audio : null
        ignoreUnknownSignals: true
        function onMutedChanged() { root.scheduleRebuild(); }
    }

    Repeater {
        model: Pipewire ? Pipewire.linkGroups : null
        delegate: Item {
            required property var modelData
            Connections {
                target: modelData
                ignoreUnknownSignals: true
                function onStateChanged() { root.scheduleRebuild(); }
                function onSourceChanged() { root.scheduleRebuild(); }
                function onTargetChanged() { root.scheduleRebuild(); }
            }
            Component.onCompleted: root.scheduleRebuild()
            Component.onDestruction: root.scheduleRebuild()
        }
    }

    Repeater {
        model: Pipewire ? Pipewire.nodes : null
        delegate: Item {
            required property var modelData
            Connections {
                target: modelData
                ignoreUnknownSignals: true
                function onPropertiesChanged() { root.scheduleRebuild(); }
                function onAudioChanged() { root.scheduleRebuild(); }
            }
            Connections {
                target: modelData && modelData.audio ? modelData.audio : null
                ignoreUnknownSignals: true
                function onMutedChanged() { root.scheduleRebuild(); }
            }
            Component.onCompleted: root.scheduleRebuild()
            Component.onDestruction: root.scheduleRebuild()
        }
    }

    Connections {
        target: plugin || null
        ignoreUnknownSignals: true
        function onSettingsDataChanged() { root.scheduleRebuild(); }
    }

    // --- 1-click Global Microphone Mute ---
    function toggleDefaultMicMute() {
        var mic = root.defaultMicNode;
        if (mic && mic.audio) {
            var nextMuted = !mic.audio.muted;
            mic.audio.muted = nextMuted;
            root.defaultMicMuted = nextMuted;
            root.scheduleRebuild();
            return true;
        }
        // Fallback via wpctl if PwNode.audio isn't bound yet
        if (plugin && plugin.permissions && plugin.permissions.has("exec")) {
            plugin.exec(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"], function () {
                root.scheduleRebuild();
            });
            return true;
        }
        return false;
    }

    // --- Per-App Microphone Mute (2 clicks: open popup -> click app mic) ---
    function toggleEntryMute(nodeId) {
        var key = String(nodeId);
        var node = root._nodeMap[key];
        if (node && node.audio) {
            node.audio.muted = !node.audio.muted;
            root.scheduleRebuild();
            return true;
        }
        if (plugin && plugin.permissions && plugin.permissions.has("exec") && /^\d+$/.test(key)) {
            plugin.exec(["wpctl", "set-mute", key, "toggle"], function () {
                root.scheduleRebuild();
            });
            return true;
        }
        return false;
    }

    // --- Camera Mute (disconnects active PipeWire camera links & crosses out camera icon) ---
    function toggleCameraMute() {
        root.cameraMuted = !root.cameraMuted;
        if (plugin) plugin.setSetting("_cameraMuted", root.cameraMuted);
        if (root.cameraMuted) {
            root._blockCameraLinks();
        } else {
            root._restoreCameraLinks();
        }
        root.scheduleRebuild();
        return true;
    }

    function _blockCameraLinks() {
        if (!plugin || !plugin.permissions || !plugin.permissions.has("exec")) return;
        plugin.exec(["pw-link", "-l", "-I"], function (code, stdout, stderr) {
            if (code !== 0 || !stdout) return;
            var links = Priv.parsePwLinks(stdout, root._cameraNodeNames);
            if (links.length === 0) return;
            var saved = root._savedCameraLinks.slice();
            for (var i = 0; i < links.length; i++) {
                var lk = links[i];
                var exists = false;
                for (var s = 0; s < saved.length; s++) {
                    if (saved[s].srcPort === lk.srcPort && saved[s].dstPort === lk.dstPort) { exists = true; break; }
                }
                if (!exists) saved.push({ srcPort: lk.srcPort, dstPort: lk.dstPort });
                plugin.exec(["pw-link", "-d", lk.linkId], null);
            }
            root._savedCameraLinks = saved;
        });
    }

    function _restoreCameraLinks() {
        if (!plugin || !plugin.permissions || !plugin.permissions.has("exec")) {
            root._savedCameraLinks = [];
            return;
        }
        var saved = root._savedCameraLinks.slice();
        root._savedCameraLinks = [];
        for (var i = 0; i < saved.length; i++) {
            plugin.exec(["pw-link", saved[i].srcPort, saved[i].dstPort], null);
        }
    }

    function _notifyNewCaptures(list) {
        if (!plugin || !plugin.setting("notifyOnCapture", false)) {
            var nextOnly = {};
            for (var x = 0; x < list.length; x++) nextOnly[list[x].key] = true;
            root._seenKeys = nextOnly;
            return;
        }
        var activeKeys = {};
        for (var i = 0; i < list.length; i++) {
            var it = list[i];
            activeKeys[it.key] = true;
            if (root._startupSettled && !root._seenKeys[it.key] && !it.muted && it.active) {
                var kindLbl = it.kind === "mic"
                    ? plugin.t("kind_mic", "Microphone")
                    : (it.kind === "camera" ? plugin.t("kind_camera", "Camera") : plugin.t("kind_screen", "Screen share"));
                var title = plugin.t("notif_title", "Privacy alert");
                var body = plugin.t("notif_body", "{app} is using {kind}")
                    .replace("{app}", it.appName)
                    .replace("{kind}", kindLbl.toLowerCase());
                plugin.notify(title, body, { icon: it.kind === "mic" ? "audio-input-microphone" : (it.kind === "camera" ? "camera-web" : "video-display") });
            }
        }
        root._seenKeys = activeKeys;
    }

    function rebuild() {
        var mic = root.defaultMicNode;
        root.hasDefaultMic = !!mic;
        root.defaultMicMuted = (mic && mic.audio) ? !!mic.audio.muted : false;
        root.defaultMicName = mic ? String(mic.description || mic.nickname || mic.name || "") : "";

        // Detect available PipeWire camera sources
        var camNames = [];
        var firstCamName = "";
        for (var c = 0; c < root.allNodes.length; c++) {
            var cn = root.allNodes[c];
            if (cn && Priv.isCameraSource(cn)) {
                if (cn.name) camNames.push(String(cn.name));
                if (firstCamName === "") firstCamName = String(cn.description || cn.nickname || cn.name || "");
            }
        }
        root._cameraNodeNames = camNames;
        root.hasCameraDevice = camNames.length > 0;
        root.cameraName = firstCamName;

        var pipewireReady = !!(Pipewire && Pipewire.ready) || root.allNodes.length > 0;
        if (root._startupSettled && !pipewireReady) {
            root.errorText = plugin ? plugin.t("err_pipewire", "Audio and video service is unavailable") : "Audio and video service is unavailable";
        } else {
            root.errorText = "";
        }

        var watchMic = plugin ? !!plugin.setting("monitorMic", true) : true;
        var watchCam = plugin ? !!plugin.setting("monitorCamera", true) : true;
        var watchScr = plugin ? !!plugin.setting("monitorScreen", true) : true;
        var hideMuted = plugin ? !!plugin.setting("hideMutedStreams", false) : false;

        var seen = {};
        var activeMicNodeIds = {};
        var nodesById = {};
        var out = [];
        var mc = 0;
        var cc = 0;
        var sc = 0;
        var sawLiveCameraLink = false;

        // 1) Active PipeWire linkGroups (mic, camera, screencast)
        var groups = root.linkGroups;
        for (var i = 0; i < groups.length; i++) {
            var g = groups[i];
            if (!g || !g.source || !g.target) continue;
            if (g.state !== PwLinkState.Active) continue;

            var kind = "";
            if (watchMic && Priv.isMicrophoneSource(g.source) && Priv.isAudioCaptureStream(g.target)) {
                kind = "mic";
            } else if (watchCam && Priv.isCameraSource(g.source) && !Priv.isIgnoredApp(g.target)) {
                kind = "camera";
                sawLiveCameraLink = true;
            } else if (watchScr && Priv.isScreenSource(g.source) && !Priv.isIgnoredApp(g.target)) {
                kind = "screen";
            }
            if (kind === "") continue;

            var targetNode = g.target;
            var info = Priv.extractAppInfo(targetNode);
            var nodeId = targetNode.id !== undefined ? String(targetNode.id) : (info.appName + "_" + i);
            var canMute = kind === "mic";
            var streamMuted = (kind === "mic" && targetNode.audio) ? !!targetNode.audio.muted : false;
            var muted = kind === "mic" ? (streamMuted || root.defaultMicMuted) : (kind === "camera" && root.cameraMuted);

            if (kind === "mic") activeMicNodeIds[nodeId] = true;
            if (kind === "mic" && hideMuted && muted) continue;

            var dedupKey = kind + ":" + nodeId;
            if (seen[dedupKey]) continue;
            seen[dedupKey] = true;

            if (canMute) nodesById[nodeId] = targetNode;

            if (kind === "mic") mc++;
            else if (kind === "camera") cc++;
            else if (kind === "screen") sc++;

            out.push({
                key: dedupKey,
                kind: kind,
                nodeId: nodeId,
                appName: info.appName,
                binary: info.binary,
                pid: info.pid,
                active: true,
                streamMuted: streamMuted,
                muted: muted,
                canMute: canMute
            });
        }

        // If camera mute is toggled ON and a new PipeWire camera link just connected, cut it automatically
        if (root.cameraMuted && sawLiveCameraLink) {
            root._blockCameraLinks();
        }

        // 2) Also include open-but-muted/idle app microphone streams so users can mute/unmute specific apps in 2 clicks
        if (watchMic) {
            for (var n = 0; n < root.allNodes.length; n++) {
                var nd = root.allNodes[n];
                if (!nd || !Priv.isAudioCaptureStream(nd)) continue;
                var nId = nd.id !== undefined ? String(nd.id) : "";
                if (nId === "" || activeMicNodeIds[nId]) continue;
                var dedupMic = "mic:" + nId;
                if (seen[dedupMic]) continue;

                var sMuted = nd.audio ? !!nd.audio.muted : false;
                var effMuted = sMuted || root.defaultMicMuted;
                if (hideMuted && effMuted) continue;

                var aInfo = Priv.extractAppInfo(nd);
                seen[dedupMic] = true;
                nodesById[nId] = nd;
                mc++;

                out.push({
                    key: dedupMic,
                    kind: "mic",
                    nodeId: nId,
                    appName: aInfo.appName,
                    binary: aInfo.binary,
                    pid: aInfo.pid,
                    active: false,
                    streamMuted: sMuted,
                    muted: effMuted,
                    canMute: true
                });
            }
        }

        out.sort(function (a, b) {
            var ko = Priv.kindOrder(a.kind) - Priv.kindOrder(b.kind);
            if (ko !== 0) return ko;
            return a.appName.localeCompare(b.appName);
        });

        root._nodeMap = nodesById;
        root.micCount = mc;
        root.cameraCount = cc;
        root.screenCount = sc;
        root.hasActive = out.length > 0;

        var sig = JSON.stringify(out);
        if (sig !== root._entriesSig) {
            root._entriesSig = sig;
            root.entries = out;
        }
        root._notifyNewCaptures(out);
    }

    onLoaded: {
        if (plugin) {
            root.cameraMuted = !!plugin.setting("_cameraMuted", false);
            plugin.log.info("Privacy indicator plugin loaded");
        }
        startupTimer.start();
        rebuild();
    }

    onUnloading: {
        rebuildTimer.stop();
        startupTimer.stop();
        if (plugin) plugin.log.info("Privacy indicator plugin unloaded");
    }
}
