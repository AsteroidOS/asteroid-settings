/*
 * Copyright (C) 2026 Vicy-DE <maier_victor@web.de>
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
import Connman

// Connects to one Wi-Fi network and asks for its key when that is needed.
//
// connman only waits two minutes for a key, which is short for typing on a
// watch, and it reports a wrong key to the agent only. So the key is kept
// here: if connman does not wait for it any more, the connection is started
// again and the key is sent as soon as connman asks.
Item {
    id: root

    property string servicePath
    readonly property alias service: networkService

    // What connman asks for, as in the RequestInput method of its agent
    property var fields: ({})
    readonly property bool inputNeeded: phase === "input" || phase === "failed"
    // "", "connecting", "input", "failed" or "connected"
    property string phase: ""
    // Why the phase is "failed", for example "invalid-key"
    property string error: ""

    // Privately: whether connman waits for an answer, and an answer which
    // waits for connman
    property bool asked: false
    property var answer: null
    property bool triedAnswer: false

    readonly property bool needsKey: networkService.securityType !== NetworkService.SecurityNone
                                     && networkService.securityType !== NetworkService.SecurityUnknown

    function connectService() {
        answer = null
        error = ""
        phase = "connecting"
        networkService.requestConnect()
    }

    function submit(values) {
        error = ""
        phase = "connecting"
        if (asked) {
            send(values)
            return
        }
        // Without this connman may try the old key again instead of asking
        if (triedAnswer || networkService.saved)
            networkService.remove()
        answer = values
        networkService.requestConnect()
    }

    // A key which is too short cannot be right
    function keyComplete(key) {
        switch (networkService.securityType) {
        case NetworkService.SecurityPSK:
        case NetworkService.SecurityPSKSAE:
            return key.length >= 8
        default:
            return key.length > 0
        }
    }

    function send(values) {
        asked = false
        answer = null
        triedAnswer = true
        userAgent.sendUserReply(values)
    }

    function fail(reason) {
        asked = false
        answer = null
        error = reason
        if (needsKey && Object.keys(fields).length === 0)
            fields = { "Passphrase": { "Type": "psk", "Requirement": "mandatory" } }
        phase = "failed"
    }

    NetworkService {
        id: networkService
        path: root.servicePath

        onConnectedChanged: {
            if (networkService.connected) {
                root.answer = null
                root.fields = {}
                root.phase = "connected"
            } else if (root.phase === "connected") {
                root.phase = ""
            }
        }
        // Also when connman was already connecting by itself
        onServiceStateChanged: {
            if (root.phase === "connecting" && !root.answer
                    && networkService.serviceState === NetworkService.FailureState)
                root.fail(networkService.error || "connect-failed")
        }
        onConnectRequestFailed: (message) => {
            // While the user types, this is only connman's time limit. After
            // a failed connection the agent gets the reason first.
            if (root.phase !== "connecting" || root.answer || networkService.connected
                    || networkService.lastConnectError === "")
                return
            root.fail("connect-failed")
        }
    }

    UserAgent {
        id: userAgent
        onUserInputRequested: (path, requested) => {
            if (path !== root.servicePath) {
                // An empty answer cancels, otherwise connman waits for it
                Qt.callLater(userAgent.sendUserReply, {})
                return
            }
            root.asked = true
            if (root.answer) {
                // Not from inside of this signal, the library still uses the request
                Qt.callLater(root.send, root.answer)
                return
            }
            // The same fields again keep what was typed
            if (Object.keys(requested).join() !== Object.keys(root.fields).join())
                root.fields = requested
            root.phase = "input"
        }
        onUserInputCanceled: root.asked = false
        onErrorReported: (path, reason) => {
            if (path === root.servicePath && root.phase !== "input")
                root.fail(reason)
        }
    }
}
