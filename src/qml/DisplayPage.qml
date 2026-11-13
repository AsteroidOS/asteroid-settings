/*
 * Copyright (C) 2026 - Timo Könnecke <github.com/moWerk>
 * Copyright (C) 2020 - Darrel Griët <idanlcontact@gmail.com>
 * Copyright (C) 2015 - Florent Revest <revestflo@gmail.com>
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
import QtQuick.Layouts
import org.asteroid.controls
import org.asteroid.utils
import org.asteroid.settings
import org.asteroid.settings
import Nemo.Configuration
import Nemo.Mce

Item {
    property int depth
    property var pop
    TapToWake { id: tapToWake }
    TiltToWake { id: tiltToWake }
    DisplaySettings { id: displaySettings }
    ConfigurationValue {
        id: bipLevel
        key: "/org/asteroidos/settings/burn-in-protection-level"
        defaultValue: DeviceSpecs.needsBurnInProtection ? 1.0 : 0.0
    }

    property var bipLabels: [
        //% "Off"
        qsTrId("id-off"),
        //% "High"
        qsTrId("id-high"),
        //% "Medium"
        qsTrId("id-medium"),
        //% "Low"
        qsTrId("id-low")
    ]

    property var bipValues: [0.0, 1.0, 0.5, 0.25]

    ConfigurationValue {
        id: alwaysOnDisplay
        key: "/org/asteroidos/settings/always-on-display"
        defaultValue: true
    }

    ConfigurationValue {
        id: displayRotation
        key: "/desktop/asteroid/display-rotation"
        defaultValue: 0
    }

    ConfigurationValue {
        id: nightstandEnabled
        key: "/desktop/asteroid/nightstand/enabled"
        defaultValue: true
    }

    MceChargerType {
        id: mceChargerType
    }

    property string rowHeight: Dims.h(25)

    Flickable {
        anchors.fill: parent
        contentHeight: contentColumn.implicitHeight

        Column {
            id: contentColumn
            anchors.fill: parent

            Item { width: parent.width; height: Dims.l(15) }

            Label {
                id: brightnessLabel
                width: parent.width
                height: Dims.l(12)
                //% "Brightness"
                text: qsTrId("id-brightness")
                font.pixelSize: Dims.l(6)
                verticalAlignment: Text.AlignBottom
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }

            IntSelector {
                width: parent.width
                height: rowHeight
                stepSize: 10
                min: 10
                value: displaySettings.brightness
                onValueChanged: displaySettings.brightness = value
            }

            RowSeparator {}

            LabeledSwitch {
                height: rowHeight
                width: parent.width
                //% "Automatic brightness"
                text: qsTrId("id-automatic-brightness")
                checked: displaySettings.ambientLightSensorEnabled
                onCheckedChanged: displaySettings.ambientLightSensorEnabled = checked
            }

            RowSeparator {}

            LabeledSwitch {
                height: rowHeight
                width: parent.width
                //% "Always on Display"
                text: qsTrId("id-always-on-display")
                checked: alwaysOnDisplay.value
                onCheckedChanged: {
                    if (alwaysOnDisplay.value === checked)
                        return
                    alwaysOnDisplay.value = checked
                    // alter displaySettings unless NightStand mode is active
                    // and we are on a charger
                    if (!nightstandEnabled.value || mceChargerType.type == MceChargerType.None) {
                        displaySettings.lowPowerModeEnabled = checked
                    }
                }
            }

            RowSeparator {}

            Label {
                width: parent.width
                height: Dims.l(12)
                visible: alwaysOnDisplay.value
                //% "Always on brightness"
                text: qsTrId("id-always-on-brightness")
                font.pixelSize: Dims.l(6)
                verticalAlignment: Text.AlignBottom
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }

            IntSelector {
                width: parent.width
                height: rowHeight
                visible: alwaysOnDisplay.value
                stepSize: 1
                min: 1
                // A drag lands one value per percent, and mce refilters the
                // brightness, starts a fade and writes its settings file on
                // each one, so the row sends the value the finger settles on.
                debounce: true
                value: displaySettings.lowPowerModeBrightness
                onValueChanged: displaySettings.lowPowerModeBrightness = value
            }

            RowSeparator {
                visible: alwaysOnDisplay.value
            }

            OptionCycler {
                height: rowHeight
                width: parent.width
                visible: DeviceSpecs.needsBurnInProtection
                //% "Burn-in Protection"
                text: qsTrId("id-burn-in-protection")
                valueArray: bipLabels
                currentValue: bipLabels[bipValues.indexOf(bipLevel.value)] || bipLabels[0]
                onValueChanged: (value) => bipLevel.value = bipValues[bipLabels.indexOf(value)]
            }

            RowSeparator {}

            LabeledSwitch {
                height: rowHeight
                width: parent.width
                //% "Rotate by 180°"
                text: qsTrId("id-rotate-by-180")
                checked: displayRotation.value === 180
                onCheckedChanged: {
                    var angle = checked ? 180 : 0
                    if (displayRotation.value !== angle)
                        displayRotation.value = angle
                }
            }

            RowSeparator {}

            LabeledSwitch {
                height: rowHeight
                width: parent.width
                opacity: !tiltToWake.available ? 0.6 : 1.0
                enabled: tiltToWake.available
                //% "Tilt-to-wake"
                text: qsTrId("id-tilt-to-wake")
                checked: tiltToWake.enabled
                onCheckedChanged: tiltToWake.enabled = checked
            }

            RowSeparator {}

            LabeledSwitch {
                height: rowHeight
                width: parent.width
                //% "Tap-to-wake"
                text: qsTrId("id-tap-to-wake")
                checked: tapToWake.enabled
                onCheckedChanged: tapToWake.enabled = checked
            }

            Item { width: parent.width; height: Dims.l(15) }
        }
    }

    PageHeader {
        id: title
        text: qsTrId("id-display-page")
    }
}

