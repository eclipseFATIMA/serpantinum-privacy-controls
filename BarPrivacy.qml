import QtQuick
import qs.sdk
import "PrivacyHelpers.js" as Priv

BarFace {
    id: root

    readonly property var mainObj: plugin ? plugin.main : null
    readonly property var themeObj: plugin ? plugin.theme : null
    readonly property bool showMicMute: plugin ? !!plugin.setting("showMicMuteInBar", true) : true
    readonly property bool showCamMute: plugin ? !!plugin.setting("showCameraMuteInBar", true) : true
    readonly property bool isLabeled: root.variant === "labeled"

    readonly property var activeEntries: root.isPreview
        ? [
            { key: "mic:1", kind: "mic", nodeId: "1", appName: "Discord", binary: "Discord", pid: "4210", active: true, streamMuted: false, muted: false, canMute: true },
            { key: "camera:2", kind: "camera", nodeId: "2", appName: "OBS Studio", binary: "obs", pid: "5104", active: true, streamMuted: false, muted: false, canMute: false }
        ]
        : (mainObj ? mainObj.entries : [])

    readonly property int micCount: root.isPreview ? 1 : (mainObj ? mainObj.micCount : 0)
    readonly property int cameraCount: root.isPreview ? 1 : (mainObj ? mainObj.cameraCount : 0)
    readonly property int screenCount: root.isPreview ? 0 : (mainObj ? mainObj.screenCount : 0)
    readonly property bool hasActive: root.isPreview ? true : (mainObj ? mainObj.hasActive : false)
    readonly property bool micMuted: root.isPreview ? false : (mainObj ? mainObj.defaultMicMuted : false)
    readonly property bool camMuted: root.isPreview ? false : (mainObj ? mainObj.cameraMuted : false)
    readonly property bool hasMic: root.isPreview ? true : (mainObj ? mainObj.hasDefaultMic : false)
    readonly property bool hasCam: root.isPreview ? true : (mainObj ? mainObj.hasCameraDevice : false)
    readonly property string errMsg: root.isPreview ? "" : (mainObj ? mainObj.errorText : "")

    // Always visible when mic/camera mute button is enabled (default: mic mute button ON), or when any capture/mute is active
    property bool isFaceVisible: root.isPreview || root.showMicMute || root.showCamMute || root.hasActive || root.micMuted || root.camMuted

    function kindLabel(kind) {
        if (!plugin) return kind === "mic" ? "Microphone" : (kind === "camera" ? "Camera" : "Screen share");
        if (kind === "mic") return plugin.t("kind_mic", "Microphone");
        if (kind === "camera") return plugin.t("kind_camera", "Camera");
        return plugin.t("kind_screen", "Screen share");
    }

    tooltip: {
        if (!plugin) return "";
        if (root.errMsg !== "") return root.errMsg;

        var lines = [];
        lines.push((root.micMuted ? "󰍭 " : "󰍬 ") + (root.micMuted
            ? plugin.t("tt_mic_muted", "Microphone is muted")
            : plugin.t("tt_mic_unmuted", "Microphone is active")));

        if (root.hasCam || root.camMuted || root.cameraCount > 0) {
            lines.push((root.camMuted ? "󰗟 " : "󰄀 ") + (root.camMuted
                ? plugin.t("tt_cam_muted", "Camera is muted")
                : (root.cameraCount > 0
                    ? plugin.t("tt_cam_in_use", "Camera in use")
                    : plugin.t("tt_cam_ready", "Camera ready"))));
        }

        if (root.activeEntries.length > 0) {
            lines.push("");
            for (var i = 0; i < root.activeEntries.length; i++) {
                var e = root.activeEntries[i];
                var ico = Priv.kindIcon(e.kind, e.muted);
                var suffix = e.muted ? (" (" + plugin.t("status_muted", "Muted") + ")") : "";
                lines.push(ico + " " + e.appName + " — " + root.kindLabel(e.kind) + suffix);
            }
        }

        lines.push("");
        lines.push(plugin.t("tt_hint", "Click mic/camera to mute · Click shield or right click for apps"));
        return lines.join("\n");
    }

    // Fallback clicks on bar padding: open popup (or right-click opens popup)
    onClicked: root.togglePopup("controls")
    onRightClicked: root.togglePopup("controls")
    onMiddleClicked: if (!root.isPreview && root.mainObj) root.mainObj.toggleDefaultMicMute()

    Grid {
        id: barGrid

        readonly property bool showMicSlot: root.showMicMute || root.micCount > 0 || root.micMuted
        readonly property bool showCamSlot: root.showCamMute || root.cameraCount > 0 || root.camMuted
        readonly property bool showScrSlot: root.screenCount > 0
        readonly property bool showLabelText: root.isLabeled && root.hasActive && !root.isVertical && !root.isCompact
        readonly property bool showPopupBtn: !barGrid.showLabelText
        readonly property int visibleCols: (barGrid.showMicSlot ? 1 : 0)
            + (barGrid.showCamSlot ? 1 : 0)
            + (barGrid.showScrSlot ? 1 : 0)
            + (barGrid.showLabelText ? 1 : 0)
            + (barGrid.showPopupBtn ? 1 : 0)

        columns: root.isVertical ? 1 : Math.max(1, barGrid.visibleCols)
        spacing: root.s(root.isVertical ? 4 : 5)
        horizontalItemAlignment: Grid.AlignHCenter
        verticalItemAlignment: Grid.AlignVCenter

        // 1) 1-Click Microphone Mute Button (crossed out 󰍭 in red when muted, peach when active, text when idle)
        Item {
            visible: barGrid.showMicSlot
            width: root.s(22)
            height: root.s(22)

            Rectangle {
                anchors.fill: parent
                radius: root.s(6)
                color: {
                    if (!root.themeObj) return "transparent";
                    if (root.micMuted) return Qt.rgba(root.themeObj.red.r, root.themeObj.red.g, root.themeObj.red.b, 0.20);
                    if (root.micCount > 0) return Qt.rgba(root.themeObj.peach.r, root.themeObj.peach.g, root.themeObj.peach.b, 0.16);
                    return micClickArea.containsMouse ? Qt.rgba(root.themeObj.text.r, root.themeObj.text.g, root.themeObj.text.b, 0.12) : "transparent";
                }
            }

            PluginIcon {
                anchors.centerIn: parent
                text: root.micMuted ? "󰍭" : "󰍬"
                font.pixelSize: root.s(14)
                color: {
                    if (!root.themeObj) return root.micMuted ? "#f38ba8" : "#cdd6f4";
                    if (root.micMuted) return root.themeObj.red;
                    if (root.micCount > 0) return root.themeObj.peach;
                    return root.hasMic ? root.themeObj.text : root.themeObj.subtext0;
                }
            }

            MouseArea {
                id: micClickArea
                anchors.fill: parent
                enabled: !root.isPreview
                hoverEnabled: !root.isPreview
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: function (mouse) {
                    mouse.accepted = true;
                    if (mouse.button === Qt.RightButton) {
                        root.togglePopup("controls");
                    } else if (root.mainObj) {
                        root.mainObj.toggleDefaultMicMute();
                    }
                }
            }
        }

        // 2) 1-Click Camera Mute / Indicator (crossed out 󰗟 in red when muted, green when active)
        Item {
            visible: barGrid.showCamSlot
            width: root.s(22)
            height: root.s(22)

            Rectangle {
                anchors.fill: parent
                radius: root.s(6)
                color: {
                    if (!root.themeObj) return "transparent";
                    if (root.camMuted) return Qt.rgba(root.themeObj.red.r, root.themeObj.red.g, root.themeObj.red.b, 0.20);
                    if (root.cameraCount > 0) return Qt.rgba(root.themeObj.green.r, root.themeObj.green.g, root.themeObj.green.b, 0.16);
                    return camClickArea.containsMouse ? Qt.rgba(root.themeObj.text.r, root.themeObj.text.g, root.themeObj.text.b, 0.12) : "transparent";
                }
            }

            PluginIcon {
                anchors.centerIn: parent
                text: root.camMuted ? "󰗟" : "󰄀"
                font.pixelSize: root.s(14)
                color: {
                    if (!root.themeObj) return root.camMuted ? "#f38ba8" : "#a6e3a1";
                    if (root.camMuted) return root.themeObj.red;
                    if (root.cameraCount > 0) return root.themeObj.green;
                    return root.themeObj.text;
                }
            }

            MouseArea {
                id: camClickArea
                anchors.fill: parent
                enabled: !root.isPreview
                hoverEnabled: !root.isPreview
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: function (mouse) {
                    mouse.accepted = true;
                    if (mouse.button === Qt.RightButton) {
                        root.togglePopup("controls");
                    } else if (root.mainObj) {
                        root.mainObj.toggleCameraMute();
                    }
                }
            }
        }

        // 3) Active Screencast indicator
        PluginIcon {
            visible: barGrid.showScrSlot
            text: "󰍹"
            font.pixelSize: root.s(14)
            color: Priv.kindColor(root.themeObj, "screen", false)
        }

        // 4) Optional active app label in "labeled" variant (click opens popup)
        PluginText {
            visible: barGrid.showLabelText
            text: {
                var list = root.activeEntries;
                if (list.length === 0) return "";
                if (list.length === 1) return Priv.shortText(list[0].appName, 14);
                return Priv.shortText(list[0].appName, 11) + " +" + (list.length - 1);
            }
            font.pixelSize: root.s(12)
            font.weight: Font.Medium
            color: root.themeObj ? root.themeObj.text : "#cdd6f4"
            elide: Text.ElideRight
            maximumLineCount: 1
        }

        // 5) Compact Privacy popup button (1-click opens per-app mute list)
        Item {
            visible: barGrid.showPopupBtn
            width: root.s(20)
            height: root.s(22)

            Rectangle {
                anchors.fill: parent
                radius: root.s(6)
                color: (root.themeObj && popBtnArea.containsMouse)
                    ? Qt.rgba(root.themeObj.text.r, root.themeObj.text.g, root.themeObj.text.b, 0.12)
                    : "transparent"
            }

            PluginIcon {
                anchors.centerIn: parent
                text: "󰒃"
                font.pixelSize: root.s(13)
                color: root.hasActive
                    ? (root.themeObj ? root.themeObj.peach : "#fab387")
                    : (root.themeObj ? root.themeObj.subtext0 : "#a6adc8")
            }

            MouseArea {
                id: popBtnArea
                anchors.fill: parent
                enabled: !root.isPreview
                hoverEnabled: !root.isPreview
                cursorShape: Qt.PointingHandCursor
                onClicked: function (mouse) {
                    mouse.accepted = true;
                    root.togglePopup("controls");
                }
            }
        }
    }
}
