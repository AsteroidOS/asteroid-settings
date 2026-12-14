/*
 * Copyright (C) 2026 - Vicy-DE <maier_victor@web.de>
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

import QtQuick
import Nemo.Mce
import org.asteroid.controls
import org.asteroid.utils
import org.asteroid.settings

Item {
    id: root
    property int depth
    property var pop

    property bool searched: false

    function typeIcon(type) {
        switch (type) {
        case "headphones": return "ios-headset-outline"
        case "speaker": return "ios-volume-up"
        case "phone": return "ios-phone-portrait"
        case "computer": return "ios-laptop"
        }
        return "ios-bluetooth-outline"
    }

    function statusText(paired, state, error, audio) {
        switch (error) {
        //% "Couldn't pair"
        case BluetoothDevice.PairFailed: return qsTrId("id-bt-pair-failed")
        //% "Couldn't connect"
        case BluetoothDevice.ConnectFailed: return qsTrId("id-bt-connect-failed")
        //% "Couldn't disconnect"
        case BluetoothDevice.DisconnectFailed: return qsTrId("id-bt-disconnect-failed")
        //% "Couldn't forget"
        case BluetoothDevice.ForgetFailed: return qsTrId("id-bt-forget-failed")
        }
        switch (state) {
        //% "Pairing…"
        case BluetoothDevice.Pairing: return qsTrId("id-bt-pairing")
        //% "Connecting…"
        case BluetoothDevice.Connecting: return qsTrId("id-bt-connecting")
        //% "Disconnecting…"
        case BluetoothDevice.Disconnecting: return qsTrId("id-bt-disconnecting")
        case BluetoothDevice.Connected:
            return audio ?
                //% "Audio connected"
                qsTrId("id-bt-audio-connected") :
                //% "Connected"
                qsTrId("id-connected")
        }
        return paired ?
            //% "Not connected"
            qsTrId("id-disconnected") :
            //% "Tap to pair"
            qsTrId("id-bt-tap-to-pair")
    }

    function escaped(text) {
        return text.replace(/&/g, "&amp;").replace(/</g, "&lt;")
    }

    BluetoothStatus { id: btStatus }

    BluetoothDeviceModel { id: devices }

    MceDisplay {
        onStateChanged: if (state === MceDisplay.DisplayOff) devices.stopDiscovery()
    }

    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state !== Qt.ApplicationActive)
                devices.stopDiscovery()
        }
    }

    ListView {
        id: deviceList
        anchors.fill: parent
        model: btStatus.powered ? devices : null

        header: Column {
            width: root.width

            Item {
                //this is meant to look like an org.asteroid.controls StatusPage when collapsed
                width: root.width
                height: btStatus.powered ? width*0.6 : root.height
                Behavior on height { NumberAnimation { duration: 100 } }
                Rectangle {
                    id: statusIconBackground
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -parent.width*0.13
                    color: "black"
                    radius: width/2
                    opacity: btStatus.powered ? 0.4 : 0.2
                    width: parent.width*0.25
                    height: width
                    Icon {
                        anchors.fill: statusIconBackground
                        anchors.margins: parent.width*0.12
                        name: btStatus.powered ? "ios-bluetooth-outline" : "ios-bluetooth-off-outline"
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: btStatus.powered = !btStatus.powered
                    }
                }

                Label {
                    font.pixelSize: parent.width*0.05
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    wrapMode: Text.Wrap
                    elide: Text.ElideNone
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.leftMargin: parent.width*0.04; anchors.rightMargin: anchors.leftMargin
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: parent.width*0.15
                    text: "<h3>" + (btStatus.powered ?
                        //% "Bluetooth on"
                        qsTrId("id-bluetooth-on") :
                        //% "Bluetooth off"
                        qsTrId("id-bluetooth-off")) + "</h3>\n" + (devices.audioDevice !== "" ?
                        //% "Audio: %1"
                        qsTrId("id-bt-audio-device").arg(root.escaped(devices.audioDevice)) : btStatus.connected ?
                        //% "Connected"
                        qsTrId("id-connected") :
                        //% "Not connected"
                        qsTrId("id-disconnected"))
                }
            }

            Item {
                width: root.width
                height: btStatus.powered ? Dims.h(16) : 0
                visible: btStatus.powered

                HighlightBar {
                    onClicked: {
                        if (devices.discovering) {
                            devices.stopDiscovery()
                        } else {
                            root.searched = true
                            devices.startDiscovery()
                        }
                    }
                }

                Row {
                    anchors.centerIn: parent
                    spacing: Dims.w(3)
                    Icon {
                        id: searchIcon
                        width: Dims.l(9)
                        height: width
                        anchors.verticalCenter: parent.verticalCenter
                        name: devices.discovering ? "ios-refresh" : "ios-search-outline"
                        NumberAnimation on rotation {
                            running: devices.discovering
                            from: 0
                            to: 360
                            duration: 1200
                            loops: Animation.Infinite
                            onRunningChanged: if (!running) searchIcon.rotation = 0
                        }
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        font.pixelSize: Dims.l(6)
                        text: devices.discovering ?
                            //% "Searching…"
                            qsTrId("id-bt-searching") : devices.searchFailed ?
                            //% "Couldn't search"
                            qsTrId("id-bt-search-failed") :
                            //% "Search for devices"
                            qsTrId("id-bt-search")
                    }
                }
            }
        }

        section.property: "paired"
        section.delegate: Label {
            width: root.width
            height: Dims.h(10)
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignBottom
            font.pixelSize: Dims.l(5)
            opacity: 0.7
            text: section === "true" ?
                //% "Paired devices"
                qsTrId("id-bt-paired-devices") :
                //% "Nearby devices"
                qsTrId("id-bt-nearby-devices")
        }

        delegate: Item {
            width: deviceList.width
            height: Dims.h(21)

            HighlightBar {
                onClicked: {
                    if (model.paired)
                        layerStack.push(devicePageComponent, { device: model.device })
                    else
                        devices.pair(model.path)
                }
            }

            Icon {
                id: typeIcon
                width: Dims.l(12)
                height: width
                anchors {
                    verticalCenter: parent.verticalCenter
                    left: parent.left
                    leftMargin: DeviceSpecs.hasRoundScreen ? Dims.w(14) : Dims.w(6)
                }
                name: root.typeIcon(model.type)
            }

            Column {
                anchors {
                    left: typeIcon.right
                    leftMargin: Dims.w(3)
                    right: parent.right
                    rightMargin: DeviceSpecs.hasRoundScreen ? Dims.w(12) : Dims.w(6)
                    verticalCenter: parent.verticalCenter
                }
                Label {
                    width: parent.width
                    font.pixelSize: Dims.l(6)
                    textFormat: Text.PlainText
                    text: model.name
                }
                Label {
                    width: parent.width
                    font.pixelSize: Dims.l(5)
                    font.weight: Font.Thin
                    opacity: 0.8
                    text: root.statusText(model.paired, model.state, model.error, model.audio)
                }
            }
        }

        footer: Item {
            width: root.width
            height: btStatus.powered ? Dims.h(25) : 0
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: Dims.h(3)
                visible: btStatus.powered && root.searched && !devices.discovering && !devices.searchFailed
                         && devices.nearbyCount === 0
                font.pixelSize: Dims.l(5)
                opacity: 0.7
                //% "No devices found"
                text: qsTrId("id-bt-no-devices")
            }
        }
    }

    Component {
        id: devicePageComponent
        BluetoothDevicePage {
            deviceModel: devices
            typeIcon: root.typeIcon
            statusText: root.statusText
        }
    }
}
