import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.sdk
import "PrivacyHelpers.js" as Priv

PluginMain {
    id: root

    property var entries: []
    property int micCount: 0
    property int cameraCount: 0
    property int screenCount: 0
    property int activeCount: 0
    property bool hasActive: false

    property bool defaultMicMuted: false
    property bool hasDefaultMic: false
    property string defaultMicName: ""

    property bool cameraMuted: false
    property bool hasCameraDevice: false
    property string cameraName: ""
    property string cameraStatusText: ""
    property string errorText: ""

    property string _entriesSig: ""
    property var _seenKeys: ({})
    property var _nodeMap: ({})
    property var _cameraNodeNames: []
    property var _savedCameraLinks: []
    property var _v4l2Cameras: []
    property var _directCameraApps: []
    property bool _startupSettled: false
    property bool _pluginLoaded: false
    property bool _cameraActionBusy: false
    property bool _cameraMuteDesired: false
    property bool _cameraWatchHealthy: false
    property int _cameraWatchRetries: 0
    readonly property bool cameraMutePending: root._cameraMuteDesired && !root.cameraMuted

    // wpctl mute state cache for virtual sources (Audio/Source/Virtual) whose PwNode has no `.audio`
    property bool _wpctlDefaultMicMuted: false
    property bool _wpctlDefaultMicValid: false
    property string _wpctlLastDefaultId: ""
    property var _wpctlNodeMuted: ({})
    property var _wpctlNodePending: ({})

    readonly property bool canExec: !!(plugin && plugin.permissions && plugin.permissions.has("exec"))
    readonly property var linkGroups: (Pipewire && Pipewire.linkGroups && Pipewire.linkGroups.values) ? [...Pipewire.linkGroups.values] : []
    readonly property var allNodes: (Pipewire && Pipewire.nodes && Pipewire.nodes.values) ? [...Pipewire.nodes.values] : []
    readonly property bool hasVirtualMic: {
        if (root.defaultMicNode && !root.defaultMicNode.audio) return true;
        var groups = root.linkGroups;
        for (var i = 0; i < groups.length; i++) {
            var g = groups[i];
            if (g && g.source && g.target && g.state === PwLinkState.Active
                && Priv.isMicrophoneSource(g.source) && Priv.isAudioCaptureStream(g.target)
                && !g.source.audio) {
                return true;
            }
        }
        return false;
    }

    // IMPORTANT: do NOT require `.audio` here — `.audio` only binds AFTER PwObjectTracker tracks the node,
    // and virtual sources (Audio/Source/Virtual) may never expose `.audio` at all.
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

    // Track ALL PipeWire nodes + defaultAudioSource + linkGroups so `.audio` and `.properties` stay live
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

    // Event-driven inotify watcher for direct /dev/video* access (strictly gated by `exec` permission)
    Timer {
        id: cameraWatchRestartTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (root._pluginLoaded && root.canExec && !cameraWatcher.running) {
                cameraWatcher.running = true;
            }
        }
    }

    Process {
        id: cameraWatcher
        running: root._pluginLoaded && root.canExec && !!plugin && !!plugin.path
        command: ["python3", (plugin && plugin.path ? plugin.path : "") + "/camera_watch.py"]
        stdout: SplitParser {
            onRead: function (line) {
                var trimmed = String(line || "").trim();
                if (trimmed === "") return;
                try {
                    var payload = JSON.parse(trimmed);
                    root._cameraWatchHealthy = true;
                    root._cameraWatchRetries = 0;
                    root._v4l2Cameras = Array.isArray(payload.cameras) ? payload.cameras : [];
                    root._directCameraApps = Array.isArray(payload.apps) ? payload.apps : [];
                    if (root._directCameraApps.length > 0) {
                        if (root.cameraMuted || root._cameraMuteDesired) {
                            root.cameraMuted = false;
                            root.cameraStatusText = root._directCamReason(root._directCameraApps[0].appName);
                        }
                    } else {
                        if (root.cameraStatusText !== "" && root.canExec) {
                            root.cameraStatusText = "";
                        }
                        // Resume camera mute automatically once a brief direct /dev/video* open (e.g. device listing) closes
                        if (root._cameraMuteDesired && !root.cameraMuted && root.canExec) {
                            root._blockCameraLinks(true);
                        }
                    }
                    root.scheduleRebuild();
                } catch (e) {}
            }
        }
        onExited: function (exitCode, exitStatus) {
            root._cameraWatchHealthy = false;
            if (!root._pluginLoaded || !root.canExec) return;
            if (root.cameraMuted) {
                root.cameraMuted = false;
                root.cameraStatusText = root._t("err_cam_watch_stopped", "Direct camera monitor stopped");
                root.scheduleRebuild();
            }
            if (root._cameraWatchRetries < 5) {
                root._cameraWatchRetries++;
                cameraWatchRestartTimer.restart();
            }
        }
        onRunningChanged: {
            if (!running) {
                root._cameraWatchHealthy = false;
                root._v4l2Cameras = [];
                root._directCameraApps = [];
                if (!root.canExec && (root.cameraMuted || root._cameraMuteDesired)) {
                    root._cameraMuteDesired = false;
                    root.cameraMuted = false;
                    root.cameraStatusText = root._t("err_cam_no_exec", "Enable exec permission to mute camera");
                } else if (root._pluginLoaded && root.canExec && root.cameraMuted) {
                    root.cameraMuted = false;
                    root.cameraStatusText = root._t("err_cam_watch_stopped", "Direct camera monitor stopped");
                }
                root.scheduleRebuild();
            }
        }
    }

    // Event-driven pactl subscribe watcher for external mute changes on virtual microphones without PwNode.audio
    Timer {
        id: wpctlSyncTimer
        interval: 80
        repeat: false
        onTriggered: root._syncVirtualMicStates()
    }

    Process {
        id: pactlWatcher
        running: root._pluginLoaded && root.canExec && root.hasVirtualMic
        command: ["pactl", "subscribe"]
        stdout: SplitParser {
            onRead: function (line) {
                if (/Event\s+'(change|new|remove)'\s+on\s+(source|source-output|server)/i.test(String(line || ""))) {
                    wpctlSyncTimer.restart();
                }
            }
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

    function _t(key, fallback) {
        return plugin ? plugin.t(key, fallback) : fallback;
    }

    function _directCamReason(appName) {
        return root._t("err_cam_direct", "Can't block {app}: opens /dev/video directly")
            .replace("{app}", String(appName || "App"));
    }

    function scheduleRebuild() {
        if (!rebuildTimer.running) rebuildTimer.start();
    }

    function refresh() {
        rebuildTimer.stop();
        root._syncVirtualMicStates();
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
        function onDefaultAudioSourceChanged() {
            root._wpctlDefaultMicValid = false;
            root._wpctlLastDefaultId = "";
            root.scheduleRebuild();
        }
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

    // --- wpctl state readback for virtual audio sources (Audio/Source/Virtual) without PwNode.audio ---
    function _syncWpctlDefaultMic() {
        if (!root.canExec) return;
        plugin.exec(["wpctl", "get-volume", "@DEFAULT_AUDIO_SOURCE@"], function (code, stdout, stderr) {
            if (code !== 0 || !stdout) return;
            root._wpctlDefaultMicMuted = /\[MUTED\]/i.test(stdout);
            root._wpctlDefaultMicValid = true;
            root.scheduleRebuild();
        });
    }

    function _syncWpctlNode(nodeId) {
        var key = String(nodeId || "");
        if (!root.canExec || !/^\d+$/.test(key)) return;
        if (root._wpctlNodePending[key]) return;
        var pend = Object.assign({}, root._wpctlNodePending);
        pend[key] = true;
        root._wpctlNodePending = pend;
        plugin.exec(["wpctl", "get-volume", key], function (code, stdout, stderr) {
            var p2 = Object.assign({}, root._wpctlNodePending);
            delete p2[key];
            root._wpctlNodePending = p2;
            if (code !== 0 || !stdout) return;
            var map = Object.assign({}, root._wpctlNodeMuted);
            map[key] = /\[MUTED\]/i.test(stdout);
            root._wpctlNodeMuted = map;
            root.scheduleRebuild();
        });
    }

    function _syncVirtualMicStates() {
        var mic = root.defaultMicNode;
        if (mic && !mic.audio) {
            root._syncWpctlDefaultMic();
        }
        var groups = root.linkGroups;
        for (var i = 0; i < groups.length; i++) {
            var g = groups[i];
            if (!g || !g.source || !g.target || g.state !== PwLinkState.Active) continue;
            if (Priv.isMicrophoneSource(g.source) && Priv.isAudioCaptureStream(g.target) && !g.source.audio && g.source.id !== undefined) {
                root._syncWpctlNode(String(g.source.id));
            }
        }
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
        // Virtual microphone (Audio/Source/Virtual) or unbound node: toggle via wpctl and read state back
        if (root.canExec) {
            plugin.exec(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"], function (code, stdout, stderr) {
                if (code === 0) {
                    root._syncWpctlDefaultMic();
                    if (mic && mic.id !== undefined) {
                        root._syncWpctlNode(String(mic.id));
                    }
                }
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
        if (root.canExec && /^\d+$/.test(key)) {
            plugin.exec(["wpctl", "set-mute", key, "toggle"], function (code) {
                if (code === 0) {
                    root._syncWpctlNode(key);
                }
            });
            return true;
        }
        return false;
    }

    // --- Camera Mute (strictly verifies exec permission, direct /dev/video* usage, and pw-link removal) ---
    function toggleCameraMute() {
        if (root._cameraActionBusy) return false;
        if (!root.hasCameraDevice && !root.cameraMuted && !root._cameraMuteDesired) return false;

        if (root.cameraMuted || root._cameraMuteDesired) {
            root._cameraMuteDesired = false;
            root.cameraMuted = false;
            root.cameraStatusText = "";
            root._restoreCameraLinks(false);
            root.scheduleRebuild();
            return true;
        }

        if (!root.canExec) {
            root._cameraMuteDesired = false;
            root.cameraMuted = false;
            root.cameraStatusText = root._t("err_cam_no_exec", "Enable exec permission to mute camera");
            root.scheduleRebuild();
            return false;
        }

        if (!root._cameraWatchHealthy) {
            root._cameraMuteDesired = false;
            root.cameraMuted = false;
            root.cameraStatusText = root._t("err_cam_watch_stopped", "Direct camera monitor stopped");
            if (!cameraWatcher.running) cameraWatchRestartTimer.restart();
            root.scheduleRebuild();
            return false;
        }

        if (root._directCameraApps.length > 0) {
            root._cameraMuteDesired = false;
            root.cameraMuted = false;
            root.cameraStatusText = root._directCamReason(root._directCameraApps[0].appName);
            root.scheduleRebuild();
            return false;
        }

        root.cameraStatusText = "";
        root._blockCameraLinks(true);
        return true;
    }

    function _blockCameraLinks(fromUserToggle) {
        if (!root.canExec) {
            root._cameraMuteDesired = false;
            root.cameraMuted = false;
            root.cameraStatusText = root._t("err_cam_no_exec", "Enable exec permission to mute camera");
            root.scheduleRebuild();
            return;
        }
        if (root._directCameraApps.length > 0) {
            root.cameraMuted = false;
            root.cameraStatusText = root._directCamReason(root._directCameraApps[0].appName);
            root.scheduleRebuild();
            return;
        }
        if (root._cameraActionBusy) return;
        root._cameraActionBusy = true;

        plugin.exec(["pw-link", "-l", "-I"], function (code, stdout, stderr) {
            if (code !== 0) {
                root._cameraActionBusy = false;
                root._cameraMuteDesired = false;
                root.cameraMuted = false;
                root.cameraStatusText = root._t("err_cam_pwlink", "Cannot mute camera: pw-link failed");
                root.scheduleRebuild();
                return;
            }
            var links = Priv.parsePwLinks(stdout || "", root._cameraNodeNames);
            if (links.length === 0) {
                root._cameraActionBusy = false;
                if (fromUserToggle) {
                    // No PipeWire camera link active right now; arm blocking only if no direct /dev/video* user exists
                    if (root._directCameraApps.length > 0) {
                        root.cameraMuted = false;
                        root.cameraStatusText = root._directCamReason(root._directCameraApps[0].appName);
                    } else {
                        root._cameraMuteDesired = true;
                        root.cameraMuted = true;
                        root.cameraStatusText = "";
                    }
                } else if (root.cameraCount > 0) {
                    root._cameraMuteDesired = false;
                    root.cameraMuted = false;
                    root.cameraStatusText = root._t("err_cam_still_active", "Camera stream could not be disconnected");
                }
                root.scheduleRebuild();
                return;
            }

            var saved = root._savedCameraLinks.slice();
            var pending = links.length;
            var failed = 0;

            for (var i = 0; i < links.length; i++) {
                var lk = links[i];
                var exists = false;
                for (var s = 0; s < saved.length; s++) {
                    if (saved[s].srcPort === lk.srcPort && saved[s].dstPort === lk.dstPort) { exists = true; break; }
                }
                if (!exists) saved.push({ srcPort: lk.srcPort, dstPort: lk.dstPort });

                plugin.exec(["pw-link", "-d", lk.linkId], function (dCode) {
                    if (dCode !== 0) failed++;
                    pending--;
                    if (pending > 0) return;

                    if (failed > 0) {
                        root._cameraActionBusy = false;
                        root._cameraMuteDesired = false;
                        root.cameraMuted = false;
                        root.cameraStatusText = root._t("err_cam_cut_failed", "Failed to disconnect camera link");
                        root.scheduleRebuild();
                        return;
                    }

                    // Verify links are genuinely gone before marking cameraMuted = true
                    plugin.exec(["pw-link", "-l", "-I"], function (vCode, vOut) {
                        root._cameraActionBusy = false;
                        if (vCode !== 0) {
                            root._cameraMuteDesired = false;
                            root.cameraMuted = false;
                            root.cameraStatusText = root._t("err_cam_pwlink", "Cannot mute camera: pw-link failed");
                            root.scheduleRebuild();
                            return;
                        }
                        var remaining = Priv.parsePwLinks(vOut || "", root._cameraNodeNames);
                        if (root._directCameraApps.length > 0) {
                            root.cameraMuted = false;
                            root.cameraStatusText = root._directCamReason(root._directCameraApps[0].appName);
                        } else if (remaining.length > 0) {
                            root._cameraMuteDesired = false;
                            root.cameraMuted = false;
                            root.cameraStatusText = root._t("err_cam_still_active", "Camera stream could not be disconnected");
                        } else {
                            root._savedCameraLinks = saved;
                            root._cameraMuteDesired = true;
                            root.cameraMuted = true;
                            root.cameraStatusText = "";
                        }
                        root.scheduleRebuild();
                    });
                });
            }
        });
    }

    function _restoreCameraLinks(detached) {
        if (!root.canExec) {
            root._savedCameraLinks = [];
            return;
        }
        var saved = root._savedCameraLinks.slice();
        root._savedCameraLinks = [];
        for (var i = 0; i < saved.length; i++) {
            var argv = ["pw-link", saved[i].srcPort, saved[i].dstPort];
            if (detached) Quickshell.execDetached(argv);
            else plugin.exec(argv, null);
        }
    }

    function _notifyNewCaptures(list) {
        if (!plugin || !plugin.setting("notifyOnCapture", false)) {
            var nextOnly = {};
            for (var x = 0; x < list.length; x++) {
                if (list[x].active) nextOnly[list[x].key] = true;
            }
            root._seenKeys = nextOnly;
            return;
        }
        var activeKeys = {};
        for (var i = 0; i < list.length; i++) {
            var it = list[i];
            if (!it.active) continue;
            activeKeys[it.key] = true;
            if (root._startupSettled && !root._seenKeys[it.key] && !it.muted) {
                var kindLbl = it.kind === "mic"
                    ? root._t("kind_mic", "Microphone")
                    : (it.kind === "camera" ? root._t("kind_camera", "Camera") : root._t("kind_screen", "Screen share"));
                var title = root._t("notif_title", "Privacy alert");
                var body = root._t("notif_body", "{app} is using {kind}")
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
        root.defaultMicName = mic ? String(mic.description || mic.nickname || mic.name || "") : "";

        if (mic && mic.audio) {
            root.defaultMicMuted = !!mic.audio.muted;
        } else if (mic) {
            var micIdStr = mic.id !== undefined ? String(mic.id) : "";
            if (micIdStr !== "" && root._wpctlLastDefaultId !== micIdStr) {
                root._wpctlLastDefaultId = micIdStr;
                root._syncWpctlDefaultMic();
            }
            root.defaultMicMuted = root._wpctlDefaultMicValid ? root._wpctlDefaultMicMuted : false;
        } else {
            root.defaultMicMuted = false;
        }

        // Detect available camera devices (PipeWire Video/Source cameras + /dev/video* from camera_watch.py)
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
        root.hasCameraDevice = camNames.length > 0 || root._v4l2Cameras.length > 0;
        root.cameraName = firstCamName !== "" ? firstCamName : (root._v4l2Cameras.length > 0 ? root._v4l2Cameras[0] : "");

        var pipewireReady = !!(Pipewire && Pipewire.ready) || root.allNodes.length > 0;
        if (root._startupSettled && !pipewireReady) {
            root.errorText = root._t("err_pipewire", "Audio and video service is unavailable");
        } else {
            root.errorText = "";
        }

        var watchMic = plugin ? !!plugin.setting("monitorMic", true) : true;
        var watchCam = plugin ? !!plugin.setting("monitorCamera", true) : true;
        var watchScr = plugin ? !!plugin.setting("monitorScreen", true) : true;
        var hideMuted = plugin ? !!plugin.setting("hideMutedStreams", false) : false;

        var seen = {};
        var activeMicNodeIds = {};
        var micLinkStats = {}; // nodeId -> { node, hasUnmutedSource, streamMuted }
        var nodesById = {};
        var out = [];
        var mc = 0;
        var cc = 0;
        var sc = 0;
        var sawLiveCameraLink = false;

        // 1) Active PipeWire linkGroups (check camera blocking REGARDLESS of monitorCamera setting!)
        var groups = root.linkGroups;
        for (var i = 0; i < groups.length; i++) {
            var g = groups[i];
            if (!g || !g.source || !g.target) continue;
            if (g.state !== PwLinkState.Active) continue;

            // Always detect active PipeWire camera links for blocking, even if monitorCamera is OFF
            var isCamLink = Priv.isCameraSource(g.source) && !Priv.isIgnoredApp(g.target);
            if (isCamLink) {
                sawLiveCameraLink = true;
            }

            if (watchMic && Priv.isMicrophoneSource(g.source) && Priv.isAudioCaptureStream(g.target)) {
                var tNode = g.target;
                var mId = tNode.id !== undefined ? String(tNode.id) : ("mic_" + i);
                var srcMuted = false;
                if (g.source.audio) {
                    srcMuted = !!g.source.audio.muted;
                } else if (g.source.id !== undefined) {
                    var sKey = String(g.source.id);
                    if (root._wpctlNodeMuted[sKey] !== undefined) {
                        srcMuted = !!root._wpctlNodeMuted[sKey];
                    } else {
                        root._syncWpctlNode(sKey);
                        if (root.defaultMicNode && g.source === root.defaultMicNode && root._wpctlDefaultMicValid) {
                            srcMuted = root._wpctlDefaultMicMuted;
                        }
                    }
                }
                var stMuted = tNode.audio ? !!tNode.audio.muted : (root._wpctlNodeMuted[mId] === true);
                if (!micLinkStats[mId]) {
                    micLinkStats[mId] = { node: tNode, hasUnmutedSource: !srcMuted, streamMuted: stMuted };
                } else {
                    if (!srcMuted) micLinkStats[mId].hasUnmutedSource = true;
                }
                activeMicNodeIds[mId] = true;
                continue;
            }

            var kind = "";
            if (watchCam && isCamLink) {
                kind = "camera";
            } else if (watchScr && Priv.isScreenSource(g.source) && !Priv.isIgnoredApp(g.target)) {
                kind = "screen";
            }
            if (kind === "") continue;

            var targetNode = g.target;
            var info = Priv.extractAppInfo(targetNode);
            var nodeId = targetNode.id !== undefined ? String(targetNode.id) : (info.appName + "_" + i);
            var dedupKey = kind + ":" + nodeId;
            if (seen[dedupKey]) continue;
            seen[dedupKey] = true;

            if (kind === "camera") cc++;
            else if (kind === "screen") sc++;

            out.push({
                key: dedupKey,
                kind: kind,
                nodeId: nodeId,
                appName: info.appName,
                binary: info.binary,
                pid: info.pid,
                active: true,
                directV4l2: false,
                streamMuted: false,
                muted: false,
                canMute: false
            });
        }

        // Materialize active microphone streams using the ACTUAL linked source's mute state
        for (var micKey in micLinkStats) {
            var stat = micLinkStats[micKey];
            var mNode = stat.node;
            var mInfo = Priv.extractAppInfo(mNode);
            var effMicMuted = stat.streamMuted || !stat.hasUnmutedSource;
            if (hideMuted && effMicMuted) continue;

            var dKey = "mic:" + micKey;
            seen[dKey] = true;
            nodesById[micKey] = mNode;
            mc++;

            out.push({
                key: dKey,
                kind: "mic",
                nodeId: micKey,
                appName: mInfo.appName,
                binary: mInfo.binary,
                pid: mInfo.pid,
                active: true,
                directV4l2: false,
                streamMuted: stat.streamMuted,
                muted: effMicMuted,
                canMute: true
            });
        }

        // 2) Direct /dev/video* camera users (browsers / apps bypassing PipeWire)
        if (watchCam && root._directCameraApps.length > 0) {
            for (var v = 0; v < root._directCameraApps.length; v++) {
                var va = root._directCameraApps[v];
                var vPid = String(va.pid || "");
                var alreadyListed = false;
                if (vPid !== "") {
                    for (var eIdx = 0; eIdx < out.length; eIdx++) {
                        if (out[eIdx].kind === "camera" && out[eIdx].pid === vPid) {
                            out[eIdx].directV4l2 = true;
                            alreadyListed = true;
                            break;
                        }
                    }
                }
                if (alreadyListed) continue;
                var vKey = "camera:v4l2:" + (vPid !== "" ? vPid : va.appName) + ":" + String(va.device || "");
                if (seen[vKey]) continue;
                seen[vKey] = true;
                cc++;

                out.push({
                    key: vKey,
                    kind: "camera",
                    nodeId: vKey,
                    appName: String(va.appName || va.binary || "Camera app"),
                    binary: String(va.binary || ""),
                    pid: vPid,
                    active: true,
                    directV4l2: true,
                    streamMuted: false,
                    muted: false,
                    canMute: false
                });
            }
        }

        // If camera mute is armed and a new PipeWire camera link appeared, cut it REGARDLESS of monitorCamera
        if ((root.cameraMuted || root._cameraMuteDesired) && root._directCameraApps.length > 0) {
            root.cameraMuted = false;
            root.cameraStatusText = root._directCamReason(root._directCameraApps[0].appName);
        } else if (root._cameraMuteDesired && sawLiveCameraLink) {
            root._blockCameraLinks(false);
        }

        // 3) List open-but-unlinked/idle microphone streams so users can pre-mute/unmute apps,
        //    WITHOUT counting them in micCount / activeCount or lighting up the bar!
        if (watchMic) {
            for (var n = 0; n < root.allNodes.length; n++) {
                var nd = root.allNodes[n];
                if (!nd || !Priv.isAudioCaptureStream(nd)) continue;
                var nId = nd.id !== undefined ? String(nd.id) : "";
                if (nId === "" || activeMicNodeIds[nId]) continue;
                var dedupMic = "mic:" + nId;
                if (seen[dedupMic]) continue;

                var sMuted = nd.audio ? !!nd.audio.muted : (root._wpctlNodeMuted[nId] === true);
                if (hideMuted && sMuted) continue;

                var aInfo = Priv.extractAppInfo(nd);
                seen[dedupMic] = true;
                nodesById[nId] = nd;

                out.push({
                    key: dedupMic,
                    kind: "mic",
                    nodeId: nId,
                    appName: aInfo.appName,
                    binary: aInfo.binary,
                    pid: aInfo.pid,
                    active: false,
                    directV4l2: false,
                    streamMuted: sMuted,
                    muted: sMuted,
                    canMute: true
                });
            }
        }

        out.sort(function (a, b) {
            if (a.active !== b.active) return a.active ? -1 : 1;
            var ko = Priv.kindOrder(a.kind) - Priv.kindOrder(b.kind);
            if (ko !== 0) return ko;
            return a.appName.localeCompare(b.appName);
        });

        root._nodeMap = nodesById;
        root.micCount = mc;
        root.cameraCount = cc;
        root.screenCount = sc;
        root.activeCount = mc + cc + sc;
        root.hasActive = root.activeCount > 0;

        var sig = JSON.stringify(out);
        if (sig !== root._entriesSig) {
            root._entriesSig = sig;
            root.entries = out;
        }
        root._notifyNewCaptures(out);
    }

    onLoaded: {
        root._pluginLoaded = true;
        if (plugin) {
            plugin.log.info("Privacy controls plugin loaded");
        }
        startupTimer.start();
        rebuild();
        _syncVirtualMicStates();
    }

    onUnloading: {
        if ((root.cameraMuted || root._cameraMuteDesired) && root._savedCameraLinks.length > 0) {
            root._restoreCameraLinks(true);
        }
        root._cameraMuteDesired = false;
        root.cameraMuted = false;
        root._pluginLoaded = false;
        rebuildTimer.stop();
        startupTimer.stop();
        wpctlSyncTimer.stop();
        cameraWatchRestartTimer.stop();
        if (plugin) plugin.log.info("Privacy controls plugin unloaded");
    }
}
