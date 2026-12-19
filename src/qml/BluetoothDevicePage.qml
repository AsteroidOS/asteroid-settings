/*
 * Copyright (C) 2026 - Vicy-DE <maier_victor@web.de>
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
import org.asteroid.controls
import org.asteroid.settings

Item {
    id: page
    property int depth
    property var pop

    property BluetoothDevice device
    property BluetoothDeviceModel deviceModel
    property var typeIcon
    property var statusText

    readonly property bool busy: device !== null && device.state !== BluetoothDevice.Connected
                                 && device.state !== BluetoothDevice.Disconnected
    property real rowHeight: Dims.h(19)

    onDeviceChanged: {
        if (device === null && layerStack.currentLayer === page)
            layerStack.pop(page)
    }

    Flickable {
        anchors.fill: parent
        contentHeight: content.height
        boundsBehavior: Flickable.DragOverBounds
        flickableDirection: Flickable.VerticalFlick

        Column {
            id: content
            width: parent.width

            Item { width: parent.width; height: title.height }

            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Dims.l(15)
                height: width
                name: device ? page.typeIcon(device.type) : ""
            }

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - Dims.w(30)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                font.pixelSize: Dims.l(6)
                text: device ? page.statusText(device.paired, device.state, device.error, device.audio) : ""
            }

            Item { width: parent.width; height: Dims.h(3) }

            LabeledActionButton {
                width: parent.width
                height: page.rowHeight
                iconSize: Dims.l(12)
                visible: device !== null && (!device.connected || (device.audioCapable && !device.audio))
                enabled: !page.busy
                opacity: enabled ? 1.0 : 0.4
                text: device && device.connected ?
                    //% "Connect audio"
                    qsTrId("id-bt-connect-audio") :
                    //% "Connect"
                    qsTrId("id-bt-connect")
                icon: "ios-link-outline"
                onClicked: deviceModel.connectDevice(device.path)
            }

            LabeledActionButton {
                width: parent.width
                height: page.rowHeight
                iconSize: Dims.l(12)
                visible: device !== null && device.connected
                enabled: !page.busy
                opacity: enabled ? 1.0 : 0.4
                //% "Disconnect"
                text: qsTrId("id-bt-disconnect")
                icon: "ios-close-circle-outline"
                onClicked: deviceModel.disconnectDevice(device.path)
            }

            LabeledActionButton {
                width: parent.width
                height: page.rowHeight
                iconSize: Dims.l(12)
                visible: device !== null
                //% "Forget"
                text: qsTrId("id-bt-forget")
                icon: "ios-trash-circle"
                onClicked: layerStack.push(forgetPageComponent)
            }

            Item { width: parent.width; height: Dims.h(15) }
        }
    }

    PageHeader {
        id: title
        text: device ? "<span>" + device.name.replace(/&/g, "&amp;").replace(/</g, "&lt;") + "</span>" : ""
    }

    Component {
        id: forgetPageComponent

        Item {
            id: forgetPage
            property int depth
            property var pop

            PageHeader {
                id: forgetTitle
                text: qsTrId("id-bt-forget")
            }

            Label {
                anchors {
                    top: forgetTitle.bottom
                    bottom: confirmButton.top
                    left: parent.left
                    right: parent.right
                    leftMargin: Dims.w(12)
                    rightMargin: Dims.w(12)
                }
                font.pixelSize: Dims.l(6)
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                textFormat: Text.PlainText
                //% "Forget %1? It has to be paired again before it can connect."
                text: qsTrId("id-bt-forget-confirm").arg(device ? device.name : "")
            }

            IconButton {
                id: confirmButton
                iconName: "ios-checkmark-circle-outline"
                anchors {
                    bottom: parent.bottom
                    horizontalCenter: parent.horizontalCenter
                    bottomMargin: Dims.iconButtonMargin
                }
                onClicked: {
                    layerStack.pop(forgetPage)
                    if (device)
                        deviceModel.forget(device.path)
                    else
                        layerStack.pop(page)
                }
            }
        }
    }
}
