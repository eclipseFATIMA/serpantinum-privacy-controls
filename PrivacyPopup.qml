import QtQuick
import qs.sdk
import "PrivacyHelpers.js" as Priv

Popup {
    id: root

    readonly property var mainObj: plugin ? plugin.main : null
    readonly property var themeObj: plugin ? plugin.theme : null
    readonly property var entries: mainObj ? mainObj.entries : []
    readonly property int activeCount: mainObj ? mainObj.activeCount : 0
    readonly property bool micMuted: mainObj ? mainObj.defaultMicMuted : false
    readonly property bool camMuted: mainObj ? mainObj.cameraMuted : false
    readonly property bool hasMic: mainObj ? mainObj.hasDefaultMic : false
    readonly property bool hasCam: mainObj ? mainObj.hasCameraDevice : false
    readonly property bool showCamControl: root.hasCam || (mainObj && mainObj.cameraCount > 0) || root.camMuted
    readonly property string camStatus: mainObj ? mainObj.cameraStatusText : ""
    readonly property string errMsg: mainObj ? mainObj.errorText : ""

    readonly property real pad: plugin ? Math.round(plugin.s(14)) : 14
    readonly property real headerH: plugin ? Math.round(plugin.s(36)) : 36
    readonly property real controlsH: plugin ? Math.round(plugin.s(38)) : 38
    readonly property real rowH: plugin ? Math.round(plugin.s(58)) : 58
    readonly property real rowGap: plugin ? Math.round(plugin.s(8)) : 8
    readonly property real cornerRadius: root.themeObj ? root.themeObj.borderRadius : 12

    onShownChanged: {
        if (shown && root.mainObj) root.mainObj.refresh();
    }

    function kindLabel(kind) {
        if (!plugin) return kind === "mic" ? "Microphone" : (kind === "camera" ? "Camera" : "Screen share");
        if (kind === "mic") return plugin.t("kind_mic", "Microphone");
        if (kind === "camera") return plugin.t("kind_camera", "Camera");
        return plugin.t("kind_screen", "Screen share");
    }

    PluginCard {
        anchors.fill: parent
        baseColor: root.themeObj ? root.themeObj.base : "#1e1e2e"

        // --- Header ---
        Item {
            id: header
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: root.pad
            anchors.leftMargin: root.pad
            anchors.rightMargin: root.pad
            height: root.headerH

            PluginIcon {
                id: hdrIcon
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "󰒃"
                font.pixelSize: plugin ? Math.round(plugin.s(18)) : 18
                color: root.activeCount > 0
                    ? (root.themeObj ? root.themeObj.peach : "#fab387")
                    : (root.themeObj ? root.themeObj.blue : "#89b4fa")
            }

            Item {
                anchors.left: hdrIcon.right
                anchors.right: parent.right
                anchors.leftMargin: plugin ? Math.round(plugin.s(8)) : 8
                anchors.verticalCenter: parent.verticalCenter
                height: titleTxt.implicitHeight + subTxt.implicitHeight + 2

                PluginText {
                    id: titleTxt
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    text: plugin ? plugin.t("popup_title", "Privacy") : "Privacy"
                    font.pixelSize: plugin ? Math.round(plugin.s(14)) : 14
                    font.bold: true
                    elide: Text.ElideRight
                }

                PluginText {
                    id: subTxt
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    text: {
                        if (!plugin) return "";
                        if (root.errMsg !== "") return root.errMsg;
                        if (root.activeCount === 0) return plugin.t("status_none", "No active streams");
                        return plugin.t("status_active", "{count} active").replace("{count}", String(root.activeCount));
                    }
                    font.pixelSize: plugin ? Math.round(plugin.s(11)) : 11
                    color: root.errMsg !== ""
                        ? (root.themeObj ? root.themeObj.red : "#f38ba8")
                        : (root.themeObj ? root.themeObj.subtext0 : "#a6adc8")
                    elide: Text.ElideRight
                }
            }
        }

        // --- Quick 1-click Mute Bar (Microphone + Camera, solid surface1 buttons, icon-only red when muted) ---
        Item {
            id: quickControls
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: plugin ? Math.round(plugin.s(10)) : 10
            anchors.leftMargin: root.pad
            anchors.rightMargin: root.pad
            height: root.controlsH

            readonly property real gap: plugin ? Math.round(plugin.s(8)) : 8
            readonly property real halfW: Math.floor((width - gap) / 2)

            // Microphone global mute toggle
            Rectangle {
                id: micToggleBtn
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: root.showCamControl ? parent.halfW : parent.width
                radius: root.cornerRadius
                opacity: root.hasMic ? 1.0 : 0.5
                color: root.themeObj
                    ? (micToggleArea.containsMouse ? root.themeObj.surface2 : root.themeObj.surface1)
                    : "#45475a"

                Row {
                    anchors.centerIn: parent
                    spacing: plugin ? Math.round(plugin.s(6)) : 6

                    PluginIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.micMuted ? "󰍭" : "󰍬"
                        font.pixelSize: plugin ? Math.round(plugin.s(15)) : 15
                        color: root.micMuted
                            ? (root.themeObj ? root.themeObj.red : "#f38ba8")
                            : (root.themeObj ? root.themeObj.text : "#cdd6f4")
                    }

                    PluginText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.micMuted
                            ? (plugin ? plugin.t("btn_mic_muted", "Mic muted") : "Mic muted")
                            : (plugin ? plugin.t("btn_mute_mic", "Mute mic") : "Mute mic")
                        font.pixelSize: plugin ? Math.round(plugin.s(12)) : 12
                        font.weight: Font.Medium
                        color: root.themeObj ? root.themeObj.text : "#cdd6f4"
                    }
                }

                MouseArea {
                    id: micToggleArea
                    anchors.fill: parent
                    enabled: root.mainObj !== null
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (root.mainObj) root.mainObj.toggleDefaultMicMute()
                }
            }

            // Camera global mute toggle (only shown when a camera is present or active/muted)
            Rectangle {
                id: camToggleBtn
                visible: root.showCamControl
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: parent.halfW
                radius: root.cornerRadius
                color: root.themeObj
                    ? (camToggleArea.containsMouse ? root.themeObj.surface2 : root.themeObj.surface1)
                    : "#45475a"

                Row {
                    anchors.centerIn: parent
                    spacing: plugin ? Math.round(plugin.s(6)) : 6

                    PluginIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.camMuted ? "󰗟" : "󰄀"
                        font.pixelSize: plugin ? Math.round(plugin.s(15)) : 15
                        color: root.camMuted
                            ? (root.themeObj ? root.themeObj.red : "#f38ba8")
                            : (root.themeObj ? root.themeObj.text : "#cdd6f4")
                    }

                    PluginText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.camMuted
                            ? (plugin ? plugin.t("btn_cam_muted", "Cam muted") : "Cam muted")
                            : (plugin ? plugin.t("btn_mute_cam", "Mute cam") : "Mute cam")
                        font.pixelSize: plugin ? Math.round(plugin.s(12)) : 12
                        font.weight: Font.Medium
                        color: root.themeObj ? root.themeObj.text : "#cdd6f4"
                    }
                }

                MouseArea {
                    id: camToggleArea
                    anchors.fill: parent
                    enabled: root.mainObj !== null
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (root.mainObj) root.mainObj.toggleCameraMute()
                }
            }
        }

        // --- Honest reason banner when camera mute cannot block (e.g., direct /dev/video*, missing exec, failed pw-link) ---
        Rectangle {
            id: statusBanner
            visible: root.camStatus !== ""
            anchors.top: quickControls.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: visible ? (plugin ? Math.round(plugin.s(8)) : 8) : 0
            anchors.leftMargin: root.pad
            anchors.rightMargin: root.pad
            height: visible ? (statusTxt.implicitHeight + (plugin ? Math.round(plugin.s(12)) : 12)) : 0
            radius: root.cornerRadius
            color: root.themeObj ? root.themeObj.surface0 : "#313244"

            PluginText {
                id: statusTxt
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: plugin ? Math.round(plugin.s(10)) : 10
                anchors.rightMargin: plugin ? Math.round(plugin.s(10)) : 10
                wrapMode: Text.WordWrap
                text: root.camStatus
                font.pixelSize: plugin ? Math.round(plugin.s(11)) : 11
                color: root.themeObj ? root.themeObj.red : "#f38ba8"
            }
        }

        Rectangle {
            id: sep
            anchors.top: statusBanner.visible ? statusBanner.bottom : quickControls.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: plugin ? Math.round(plugin.s(10)) : 10
            anchors.leftMargin: root.pad
            anchors.rightMargin: root.pad
            height: 1
            color: root.themeObj ? Qt.rgba(root.themeObj.text.r, root.themeObj.text.g, root.themeObj.text.b, 0.12) : "#22ffffff"
        }

        // --- Body (Per-app capture & mute list) ---
        Item {
            anchors.top: sep.bottom
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: plugin ? Math.round(plugin.s(10)) : 10
            anchors.bottomMargin: root.pad
            anchors.leftMargin: root.pad
            anchors.rightMargin: root.pad

            Item {
                anchors.centerIn: parent
                width: parent.width - (plugin ? Math.round(plugin.s(16)) : 16)
                height: emptyIcon.implicitHeight + emptyMsg.implicitHeight + (plugin ? Math.round(plugin.s(8)) : 8)
                visible: root.entries.length === 0

                PluginIcon {
                    id: emptyIcon
                    anchors.top: parent.top
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.errMsg !== "" ? "󰀦" : (root.micMuted ? "󰍭" : (root.camMuted ? "󰗟" : "󰒃"))
                    font.pixelSize: plugin ? Math.round(plugin.s(28)) : 28
                    color: (root.errMsg !== "" || root.micMuted || root.camMuted)
                        ? (root.themeObj ? root.themeObj.red : "#f38ba8")
                        : (root.themeObj ? root.themeObj.subtext0 : "#a6adc8")
                }

                PluginText {
                    id: emptyMsg
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: {
                        if (!plugin) return "";
                        if (root.errMsg !== "") return root.errMsg;
                        return plugin.t("empty_msg", "No apps are using your microphone, camera, or screen.");
                    }
                    font.pixelSize: plugin ? Math.round(plugin.s(12)) : 12
                    color: root.errMsg !== ""
                        ? (root.themeObj ? root.themeObj.red : "#f38ba8")
                        : (root.themeObj ? root.themeObj.subtext1 : "#bac2de")
                }
            }

            ListView {
                anchors.fill: parent
                visible: root.entries.length > 0
                clip: true
                spacing: root.rowGap
                boundsBehavior: Flickable.StopAtBounds
                model: root.entries

                delegate: Rectangle {
                    required property var modelData
                    readonly property color accentCol: Priv.kindColor(root.themeObj, modelData.kind, modelData.muted)

                    width: ListView.view.width
                    height: root.rowH
                    radius: root.cornerRadius
                    color: root.themeObj ? root.themeObj.surface0 : "#313244"

                    Rectangle {
                        id: iconBadge
                        anchors.left: parent.left
                        anchors.leftMargin: plugin ? Math.round(plugin.s(10)) : 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: plugin ? Math.round(plugin.s(34)) : 34
                        height: width
                        radius: root.cornerRadius
                        color: root.themeObj ? root.themeObj.surface1 : "#45475a"

                        PluginIcon {
                            anchors.centerIn: parent
                            text: Priv.kindIcon(modelData.kind, modelData.muted)
                            font.pixelSize: plugin ? Math.round(plugin.s(17)) : 17
                            color: modelData.active || modelData.muted
                                ? accentCol
                                : (root.themeObj ? root.themeObj.subtext0 : "#a6adc8")
                        }
                    }

                    // Per-app quick mute button for microphone streams (surface1, icon-only red when muted)
                    Rectangle {
                        id: streamMuteBtn
                        visible: modelData.canMute
                        anchors.right: parent.right
                        anchors.rightMargin: plugin ? Math.round(plugin.s(10)) : 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: plugin ? Math.round(plugin.s(34)) : 34
                        height: width
                        radius: root.cornerRadius
                        color: root.themeObj
                            ? (streamMuteArea.containsMouse ? root.themeObj.surface2 : root.themeObj.surface1)
                            : "#45475a"

                        PluginIcon {
                            anchors.centerIn: parent
                            text: modelData.streamMuted ? "󰍭" : "󰍬"
                            font.pixelSize: plugin ? Math.round(plugin.s(15)) : 15
                            color: modelData.streamMuted
                                ? (root.themeObj ? root.themeObj.red : "#f38ba8")
                                : (root.themeObj ? root.themeObj.text : "#cdd6f4")
                        }

                        MouseArea {
                            id: streamMuteArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.mainObj) root.mainObj.toggleEntryMute(modelData.nodeId)
                        }
                    }

                    // Camera mute button on PipeWire camera rows (hidden for direct /dev/video* streams that cannot be cut)
                    Rectangle {
                        id: camStreamBtn
                        visible: modelData.kind === "camera" && !modelData.directV4l2
                        anchors.right: parent.right
                        anchors.rightMargin: plugin ? Math.round(plugin.s(10)) : 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: plugin ? Math.round(plugin.s(34)) : 34
                        height: width
                        radius: root.cornerRadius
                        color: root.themeObj
                            ? (camStreamArea.containsMouse ? root.themeObj.surface2 : root.themeObj.surface1)
                            : "#45475a"

                        PluginIcon {
                            anchors.centerIn: parent
                            text: root.camMuted ? "󰗟" : "󰄀"
                            font.pixelSize: plugin ? Math.round(plugin.s(15)) : 15
                            color: root.camMuted
                                ? (root.themeObj ? root.themeObj.red : "#f38ba8")
                                : (root.themeObj ? root.themeObj.text : "#cdd6f4")
                        }

                        MouseArea {
                            id: camStreamArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.mainObj) root.mainObj.toggleCameraMute()
                        }
                    }

                    // Active badge for screen share or direct /dev/video* camera streams
                    Rectangle {
                        id: livePill
                        visible: modelData.kind === "screen" || (modelData.kind === "camera" && modelData.directV4l2)
                        anchors.right: parent.right
                        anchors.rightMargin: plugin ? Math.round(plugin.s(10)) : 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: liveTxt.implicitWidth + (plugin ? Math.round(plugin.s(14)) : 14)
                        height: plugin ? Math.round(plugin.s(22)) : 22
                        radius: root.cornerRadius
                        color: root.themeObj ? root.themeObj.surface1 : "#45475a"

                        PluginText {
                            id: liveTxt
                            anchors.centerIn: parent
                            text: modelData.directV4l2
                                ? (plugin ? plugin.t("badge_direct", "Direct") : "Direct")
                                : (plugin ? plugin.t("badge_live", "Active") : "Active")
                            font.pixelSize: plugin ? Math.round(plugin.s(10.5)) : 10.5
                            font.bold: true
                            color: accentCol
                        }
                    }

                    // App name + process metadata
                    Item {
                        anchors.left: iconBadge.right
                        anchors.leftMargin: plugin ? Math.round(plugin.s(10)) : 10
                        anchors.right: modelData.canMute ? streamMuteBtn.left : (camStreamBtn.visible ? camStreamBtn.left : livePill.left)
                        anchors.rightMargin: plugin ? Math.round(plugin.s(8)) : 8
                        anchors.verticalCenter: parent.verticalCenter
                        height: appTxt.implicitHeight + metaTxt.implicitHeight + 2

                        PluginText {
                            id: appTxt
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            text: modelData.appName
                            font.pixelSize: plugin ? Math.round(plugin.s(13)) : 13
                            font.bold: true
                            elide: Text.ElideRight
                        }

                        PluginText {
                            id: metaTxt
                            anchors.bottom: parent.bottom
                            anchors.left: parent.left
                            anchors.right: parent.right
                            text: {
                                var parts = [root.kindLabel(modelData.kind)];
                                if (modelData.binary && modelData.binary.toLowerCase() !== modelData.appName.toLowerCase()) {
                                    parts.push(modelData.binary);
                                }
                                if (modelData.pid) {
                                    parts.push("PID " + modelData.pid);
                                }
                                if (!modelData.active) {
                                    parts.push(plugin ? plugin.t("status_idle", "Idle") : "Idle");
                                }
                                if (modelData.muted) {
                                    parts.push(plugin ? plugin.t("status_muted", "Muted") : "Muted");
                                }
                                return parts.join(" · ");
                            }
                            font.pixelSize: plugin ? Math.round(plugin.s(10.5)) : 10.5
                            color: modelData.muted
                                ? (root.themeObj ? root.themeObj.red : "#f38ba8")
                                : (root.themeObj ? root.themeObj.subtext0 : "#a6adc8")
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}
