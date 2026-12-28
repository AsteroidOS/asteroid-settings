/*
 * Copyright (C) 2023 - Arseniy Movshev <dodoradio@outlook.com>
 *               2022 - Ed Beroset <github.com/beroset>
 *               2017-2022 - Chupligin Sergey <neochapay@gmail.com>
 *               2021 - Darrel Griët <idanlcontact@gmail.com>
 *               2016 - Sylvia van Os <iamsylvie@openmailbox.org>
 *               2015 - Florent Revest <revestflo@gmail.com>
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */

/* A large proportion of this code has been referenced from Nemomobile-UX Glacier-Settings, published at https://github.com/nemomobile-ux/glacier-settings/blob/master/src/plugins/wifi/WifiSettings.qml
 */

import QtQuick
import org.asteroid.controls
import org.asteroid.utils
import QtQuick.VirtualKeyboard

Item {
    id: dialogItem

    property string servicePath
    property string networkName
    // Whether opening this page also connects
    property bool connectNow: false

    readonly property var service: connector.service
    readonly property real rowHeight: Dims.h(25)
    readonly property real rowMargin: Dims.w(15)
    // The names of the fields to fill in, in the order in which they are shown.
    // An "alternate" field, such as WPS beside the passphrase, is not needed.
    readonly property var fieldNames: ["Name", "Identity", "Passphrase", "Username", "Password", "WPS"].filter(
            (name) => connector.fields[name] !== undefined
                      && connector.fields[name]["Requirement"] !== "informational"
                      && (connector.fields[name]["Requirement"] !== "alternate"
                          || connector.fields["Passphrase"] === undefined))

    function fieldText(name) {
        var index = fieldNames.indexOf(name)
        return index < 0 || !loginFields.itemAt(index) ? "" : loginFields.itemAt(index).text
    }

    readonly property bool allEmpty: {
        for (var i = 0; i < loginFields.count; i++) {
            if (loginFields.itemAt(i) && loginFields.itemAt(i).text.length > 0)
                return false
        }
        return true
    }
    // With empty fields a failed connection can be tried again as it was
    readonly property bool canSubmit: connector.phase === "failed" && allEmpty
                                      || fieldText("WPS").length > 0
                                      || fieldNames.indexOf("Passphrase") < 0 && !allEmpty
                                      || connector.keyComplete(fieldText("Passphrase"))

    function submit() {
        if (!canSubmit)
            return
        Qt.inputMethod.hide()
        dialogItem.forceActiveFocus()
        if (allEmpty) {
            connector.connectService()
            return
        }
        var reply = {}
        for (const name of fieldNames) {
            if (fieldText(name).length > 0)
                reply[name] = fieldText(name)
        }
        connector.submit(reply)
    }

    // The keyboard leaves room for one field with its label: this one
    property Item editedField: null

    Binding {
        // Follows the field, which moves when the texts above it change
        target: flickable
        property: "contentY"
        value: dialogItem.editedField ? Math.max(0, dialogItem.editedField.y - Dims.h(5)) : 0
        when: inputPanel.active
        restoreMode: Binding.RestoreNone
    }

    WiFiConnector {
        id: connector
        servicePath: dialogItem.servicePath

        onPhaseChanged: {
            if (phase === "input")
                Qt.callLater(dialogItem.focusFirstField)
            else if (phase === "connected")
                Qt.inputMethod.hide()
        }
    }

    function focusFirstField() {
        if (loginFields.count > 0 && loginFields.itemAt(0))
            loginFields.itemAt(0).edit()
    }

    Component.onCompleted: if (connectNow) connector.connectService()

    InputPanel {
        id: inputPanel
        z: 99
        visible: active
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        // The default keyboard of Qt is low and wide, the bottom of a round screen would cut it off
        anchors.bottomMargin: height < dialogItem.height / 2 ? Dims.h(25) : 0
        externalLanguageSwitchEnabled: false
        onActiveChanged: if (!active) flickable.contentY = 0
    }

    Flickable {
        id: flickable
        anchors.fill: parent
        contentHeight: contentColumn.height + (inputPanel.active ? dialogItem.height : 0)
        interactive: !inputPanel.active

        Column {
            id: contentColumn
            width: parent.width

            Item { height: Dims.h(13); width: parent.width }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Dims.w(60)
                height: Dims.l(10)
                horizontalAlignment: Text.AlignHCenter
                opacity: inputPanel.active ? 0 : 1
                text: dialogItem.service.name || dialogItem.networkName
            }
            Label {
                id: statusLabel
                anchors.horizontalCenter: parent.horizontalCenter
                width: Dims.w(74)
                visible: text.length > 0
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                font.pixelSize: Dims.l(6)
                color: connector.phase === "failed" ? "#ff8a80" : "white"
                text: {
                    switch (connector.phase) {
                    case "connecting":
                        //% "Connecting…"
                        return qsTrId("id-wifi-connecting")
                    case "failed":
                        return connector.error === "invalid-key"
                                //% "Wrong key"
                                ? qsTrId("id-wifi-wrong-key")
                                //% "Could not connect. Is the key correct and the network near?"
                                : qsTrId("id-wifi-connect-failed")
                    case "input":
                        return ""
                    default:
                        return dialogItem.service.connected ? qsTrId("id-wifi-connected") : ""
                    }
                }

                SequentialAnimation on opacity {
                    running: connector.phase === "connecting"
                    loops: Animation.Infinite
                    onRunningChanged: if (!running) statusLabel.opacity = 1
                    NumberAnimation { to: 0.4; duration: 700 }
                    NumberAnimation { to: 1; duration: 700 }
                }
            }

            Repeater {
                id: loginFields
                model: dialogItem.fieldNames

                Column {
                    id: loginField
                    required property string modelData
                    required property int index
                    readonly property bool last: index === dialogItem.fieldNames.length - 1
                    property alias text: fieldInput.text

                    function edit() {
                        fieldInput.editor.forceActiveFocus()
                        Qt.inputMethod.show()
                        dialogItem.editedField = loginField
                    }

                    // Only hidden, so that the text is still there after an error
                    visible: connector.inputNeeded
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Dims.w(70)
                    spacing: Dims.h(1)

                    Label {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: {
                            switch (loginField.modelData) {
                            //% "Name (SSID):"
                            case "Name": return qsTrId("id-wifi-ssid")
                            //% "Name (Identity):"
                            case "Identity": return qsTrId("id-wifi-identity")
                            //% "Passphrase:"
                            case "Passphrase": return qsTrId("id-wifi-passphrase")
                            //% "WPS:"
                            case "WPS": return qsTrId("id-wifi-wps")
                            //% "Username:"
                            case "Username": return qsTrId("id-wifi-username")
                            //% "Password:"
                            case "Password": return qsTrId("id-wifi-password")
                            }
                            return loginField.modelData
                        }
                        font.pixelSize: Dims.l(6)
                    }
                    TextField {
                        id: fieldInput
                        width: parent.width
                        // A key is typed as it is: no capital at the start, no suggestions
                        inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText | Qt.ImhSensitiveData
                        enterKeyAction: loginField.last ? EnterKeyAction.Done : EnterKeyAction.Next
                        enterKeyEnabled: !loginField.last || dialogItem.canSubmit
                        onEnterKeyClicked: {
                            if (loginField.last)
                                dialogItem.submit()
                            else
                                loginFields.itemAt(loginField.index + 1).edit()
                        }

                        Connections {
                            target: fieldInput.editor
                            function onActiveFocusChanged() {
                                if (fieldInput.editor.activeFocus)
                                    dialogItem.editedField = loginField
                            }
                        }

                        Component.onCompleted: {
                            var previous = connector.fields["PreviousPassphrase"]
                            if (loginField.modelData === "Passphrase" && previous && previous["Value"])
                                text = previous["Value"]
                        }
                    }
                }
            }

            IconButton {
                visible: connector.inputNeeded
                enabled: dialogItem.canSubmit
                opacity: enabled ? 1 : 0.4
                iconName: "ios-checkmark-circle-outline"
                width: Dims.w(20)
                height: width
                anchors.horizontalCenter: parent.horizontalCenter
                onClicked: dialogItem.submit()
            }

            Label {
                visible: dialogItem.service.connected
                anchors.horizontalCenter: parent.horizontalCenter
                width: Dims.w(74)
                text: "IP: " + (dialogItem.service.ipv4["Address"] || "")
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: Dims.l(6)
            }
            LabeledActionButton {
                visible: dialogItem.service.connected
                width: parent.width
                height: dialogItem.rowHeight
                //% "Disconnect"
                text: qsTrId("id-wifi-disconnect")
                icon: "ios-close-circle-outline"
                onClicked: {
                    dialogItem.service.requestDisconnect()
                    layerStack.pop(layerStack.currentLayer)
                }
            }
            LabeledSwitch {
                visible: dialogItem.service.connected || dialogItem.service.favorite
                width: parent.width
                height: dialogItem.rowHeight
                //% "Autoconnect"
                text: qsTrId("id-wifi-autoconnect")
                checked: dialogItem.service.autoConnect
                onClicked: dialogItem.service.autoConnect = checked
            }
            LabeledActionButton {
                visible: dialogItem.service.connected || dialogItem.service.favorite
                width: parent.width
                height: dialogItem.rowHeight
                //% "Forget network"
                text: qsTrId("id-wifi-removenetwork")
                icon: "ios-trash-circle"
                onClicked: {
                    dialogItem.service.remove()
                    layerStack.pop(layerStack.currentLayer)
                }
            }
            Item { height: Dims.h(15); width: parent.width }
        }
    }
}
