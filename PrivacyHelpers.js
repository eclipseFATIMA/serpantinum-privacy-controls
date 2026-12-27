.pragma library

function isIgnoredApp(node) {
    if (!node || !node.properties) return false;
    var p = node.properties;
    var appId = String(p["application.id"] || "").toLowerCase();
    var appName = String(p["application.name"] || "").toLowerCase();
    var bin = String(p["application.process.binary"] || "").toLowerCase();
    if (appId === "org.pulseaudio.pavucontrol" || bin === "pavucontrol") return true;
    if (appId.indexOf("serpantinum") !== -1 || appName.indexOf("serpantinum") !== -1) return true;
    if (p["node.group"] === "serpantinum-audio" || p["node.link-group"] === "serpantinum-audio") return true;
    return false;
}

function isMicrophoneSource(node) {
    if (!node || !node.properties) return false;
    var p = node.properties;
    var mc = String(p["media.class"] || "");
    if (!/^Audio\/(Source|Duplex)/.test(mc)) return false;
    if (p["device.class"] === "monitor") return false;
    if (node.name && String(node.name).indexOf(".monitor") !== -1) return false;
    return true;
}

function isAudioCaptureStream(node) {
    if (!node || !node.properties) return false;
    var p = node.properties;
    if (p["media.class"] !== "Stream/Input/Audio") return false;
    if (p["stream.capture.sink"] === "true" || p["stream.capture.sink"] === true) return false;
    if (p["stream.monitor"] === "true" || p["stream.monitor"] === true) return false;
    if (p["node.link-group"]) return false;
    if (isIgnoredApp(node)) return false;
    return true;
}

function isCameraSource(node) {
    if (!node || !node.properties) return false;
    var p = node.properties;
    if (p["media.class"] !== "Video/Source") return false;
    var role = String(p["media.role"] || "").toLowerCase();
    var nName = String(node.name || "").toLowerCase();
    var desc = String(node.description || "").toLowerCase();
    if (role === "camera") return true;
    if (nName.indexOf("v4l2_") === 0 || nName.indexOf("libcamera") === 0) return true;
    if (desc.indexOf("webcam") !== -1 || desc.indexOf("camera") !== -1) return true;
    return false;
}

function isScreenSource(node) {
    if (!node || !node.properties) return false;
    var p = node.properties;
    if (p["media.class"] !== "Video/Source") return false;
    if (isCameraSource(node)) return false;
    return true;
}

function extractAppInfo(node) {
    var p = (node && node.properties) ? node.properties : {};
    var binary = String(p["application.process.binary"] || "").replace(/^\.(.+)-wrapped_*$/, "$1").trim();
    var rawName = String(p["application.name"] || "").replace(/\s+input$/i, "").trim();
    var portalId = String(p["pipewire.access.portal.app_id"] || "").trim();
    var desc = node && node.description ? String(node.description).trim() : "";
    var nName = node && node.name ? String(node.name).trim() : "";
    var pid = p["application.process.id"] !== undefined ? String(p["application.process.id"]).trim() : "";

    var appName = rawName;
    if (appName === "" && portalId !== "") {
        var segs = portalId.split(".");
        appName = segs[segs.length - 1] || portalId;
    }
    if (appName === "" && binary !== "") appName = binary;
    if (appName === "" && desc !== "") appName = desc;
    if (appName === "" && nName !== "") appName = nName;
    if (appName === "") appName = "Unknown app";

    return {
        appName: appName,
        binary: binary,
        pid: pid
    };
}

function kindIcon(kind, muted) {
    if (kind === "mic") return muted ? "󰍭" : "󰍬";
    if (kind === "camera") return muted ? "󰗟" : "󰄀";
    if (kind === "screen") return "󰍹";
    return "󰒃";
}

function kindColor(theme, kind, muted) {
    if (!theme) {
        if (muted) return "#f38ba8";
        if (kind === "mic") return "#fab387";
        if (kind === "camera") return "#a6e3a1";
        return "#cba6f7";
    }
    if (muted) return theme.red;
    if (kind === "mic") return theme.peach;
    if (kind === "camera") return theme.green;
    if (kind === "screen") return theme.mauve;
    return theme.blue;
}

function kindOrder(kind) {
    if (kind === "mic") return 0;
    if (kind === "camera") return 1;
    if (kind === "screen") return 2;
    return 3;
}

function parsePwLinks(rawText, cameraNodeNames) {
    var links = [];
    if (typeof rawText !== "string" || rawText.trim() === "") return links;
    var lines = rawText.split(/\r?\n/);
    var currentSrc = "";
    var currentSrcIsCam = false;

    for (var i = 0; i < lines.length; i++) {
        var line = lines[i];
        var arrowOut = line.match(/^\s*(\d+)\s+\|->\s+\d+\s+(.+?)\s*$/);
        if (arrowOut) {
            if (currentSrcIsCam && currentSrc !== "") {
                links.push({
                    linkId: arrowOut[1],
                    srcPort: currentSrc,
                    dstPort: arrowOut[2]
                });
            }
            continue;
        }
        if (line.indexOf("|<-") !== -1) continue;

        var portHdr = line.match(/^\s*\d+\s+(.+?)\s*$/);
        if (portHdr) {
            currentSrc = portHdr[1];
            var nodePart = currentSrc.split(":")[0];
            currentSrcIsCam = false;
            if (cameraNodeNames && cameraNodeNames.indexOf(nodePart) !== -1) {
                currentSrcIsCam = true;
            } else if (/^(v4l2_|libcamera)/i.test(nodePart)) {
                currentSrcIsCam = true;
            }
        }
    }
    return links;
}

function shortText(str, maxLen) {
    var s = String(str || "").trim();
    var lim = Math.max(4, Number(maxLen) || 14);
    if (s.length <= lim) return s;
    return s.slice(0, lim - 1) + "…";
}
