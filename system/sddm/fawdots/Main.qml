// fawdots SDDM theme — frosted, macOS-style login, colored from the
// wallpaper. Colors + background come from theme.conf.user, which
// sddm-theme-sync rewrites (via matugen-apply) into /var/lib/fawdots-sddm.
//
// Layout: blurred wallpaper; clock + date up top; avatar, name and a pill
// password field in the middle; session picker bottom-left, power buttons
// bottom-right. Icons are Hugeicons (bundled font, same as waybar/kitty).
import QtQuick
import QtQuick.Effects

Rectangle {
    id: root
    width: 1920
    height: 1080
    color: cfg("backgroundColor", "#111318")

    function cfg(key, fallback) {
        var v = config.stringValue(key)
        return (v && v.length) ? v : fallback
    }

    readonly property color cPrimary: cfg("primary", "#a7c8ff")
    readonly property color cOnPrimary: cfg("onPrimary", "#04305f")
    readonly property color cBg: cfg("backgroundColor", "#111318")
    readonly property color cFg: cfg("foreground", "#e1e2e9")
    readonly property color cSurface: cfg("surface", "#1d2024")
    readonly property real s: Math.max(0.75, Math.min(width / 1920, height / 1080))

    // Hugeicons codepoints
    readonly property string icArrow: "㭺"
    readonly property string icPower: "䕴"
    readonly property string icReboot: "䗬"
    readonly property string icSleep: "䏤"
    readonly property string icSession: "䉒"
    readonly property string icCaps: "䈁"
    readonly property string icUser: "䧬"

    FontLoader { id: iconFont; source: "hgi-stroke-rounded-bold.ttf" }
    readonly property string uiFont: "Ubuntu"

    // ---------------------------------------------------------------- data
    property int userIndex: userModel.lastIndex >= 0 ? userModel.lastIndex : 0
    property int sessionIndex: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0

    // Invisible 1x1 views just to expose the current user's / session's
    // roles (a zero-size or visible:false ListView instantiates no delegates).
    ListView {
        id: users
        width: 1; height: 1; opacity: 0; interactive: false
        model: userModel
        currentIndex: root.userIndex
        delegate: Item {
            width: 1; height: 1
            property string uName: model.name
            property string uReal: model.realName
            property string uIcon: model.icon
        }
    }
    ListView {
        id: sessions
        width: 1; height: 1; opacity: 0; interactive: false
        model: sessionModel
        currentIndex: root.sessionIndex
        delegate: Item { width: 1; height: 1; property string sName: model.name }
    }
    readonly property string userName: users.currentItem ? users.currentItem.uName : userModel.lastUser
    readonly property string displayName: users.currentItem && users.currentItem.uReal.length
                                          ? users.currentItem.uReal : userName
    // Avatar: ~/.face(.icon) copied out by sddm-theme-sync, else the
    // account icon — unless that's SDDM's stock silhouette (faces/.face.icon), in which case
    // the accent initial (below) looks better.
    readonly property string accountIcon: users.currentItem ? users.currentItem.uIcon : ""
    readonly property string userIcon: cfg("avatar", "").length ? cfg("avatar", "")
        : (/\/faces\/\.face\.icon$|default\.face\.icon$/.test(accountIcon) ? "" : accountIcon)
    readonly property string sessionName: sessions.currentItem ? sessions.currentItem.sName : ""

    function doLogin() {
        if (password.text.length === 0 && !busy) return
        busy = true
        errorText.text = ""
        sddm.login(root.userName, password.text, root.sessionIndex)
    }
    property bool busy: false

    Connections {
        target: sddm
        function onLoginFailed() {
            root.busy = false
            password.text = ""
            errorText.text = "Incorrect password"
            shake.restart()
            password.forceActiveFocus()
        }
        function onLoginSucceeded() { root.busy = false }
    }

    // ---------------------------------------------------------- background
    Image {
        id: wall
        anchors.fill: parent
        source: cfg("background", "background.png")
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
        visible: false
    }
    MultiEffect {
        anchors.fill: parent
        source: wall
        blurEnabled: true
        blur: parseFloat(cfg("blur", "0.7"))
        blurMax: 64
        autoPaddingEnabled: false
    }
    Rectangle {
        anchors.fill: parent
        color: root.cBg
        opacity: parseFloat(cfg("dim", "0.35"))
    }

    // --------------------------------------------------------------- clock
    Column {
        id: clockCol
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.11
        spacing: 2 * root.s

        Text {
            id: dateText
            anchors.horizontalCenter: parent.horizontalCenter
            font.family: root.uiFont
            font.pixelSize: 22 * root.s
            font.weight: Font.Medium
            color: root.cFg
            opacity: 0.85
        }
        Text {
            id: timeText
            anchors.horizontalCenter: parent.horizontalCenter
            font.family: root.uiFont
            font.pixelSize: 112 * root.s
            font.weight: Font.Bold
            color: root.cFg
        }
        Timer {
            interval: 1000; running: true; repeat: true; triggeredOnStart: true
            onTriggered: {
                var now = new Date()
                dateText.text = Qt.formatDate(now, "dddd, d MMMM")
                var h = now.getHours() % 12 || 12  // 12-hour, like waybar's clock
                timeText.text = h + ":" + Qt.formatTime(now, "mm")
            }
        }
    }

    // ---------------------------------------------------------- login card
    Column {
        id: login
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.56
        spacing: 14 * root.s

        // Avatar: the account icon if SDDM has one, else an accent initial.
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 96 * root.s; height: width

            Rectangle {
                id: avatarBg
                anchors.fill: parent
                radius: width / 2
                color: root.cPrimary
                border.width: 2
                border.color: Qt.rgba(root.cFg.r, root.cFg.g, root.cFg.b, 0.25)
                Text {
                    anchors.centerIn: parent
                    visible: avatarImg.status !== Image.Ready
                    text: root.displayName.length ? root.displayName.charAt(0).toUpperCase() : ""
                    font.family: root.uiFont
                    font.pixelSize: parent.width * 0.42
                    font.weight: Font.Bold
                    color: root.cOnPrimary
                }
            }
            Image {
                id: avatarImg
                anchors.fill: parent
                anchors.margins: 2
                source: root.userIcon
                fillMode: Image.PreserveAspectCrop
                visible: false
            }
            MultiEffect {
                anchors.fill: avatarImg
                source: avatarImg
                visible: avatarImg.status === Image.Ready
                maskEnabled: true
                maskSource: avatarMask
            }
            Item {
                id: avatarMask
                anchors.fill: avatarImg
                layer.enabled: true
                visible: false
                Rectangle { anchors.fill: parent; radius: width / 2 }
            }
            MouseArea {  // cycle users when there's more than one
                anchors.fill: parent
                enabled: userModel.count > 1
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.userIndex = (root.userIndex + 1) % userModel.count
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.displayName
            font.family: root.uiFont
            font.pixelSize: 20 * root.s
            font.weight: Font.Bold
            color: root.cFg
        }

        // Password pill
        Rectangle {
            id: field
            anchors.horizontalCenter: parent.horizontalCenter
            width: 280 * root.s
            height: 42 * root.s
            radius: height / 2
            color: Qt.rgba(root.cSurface.r, root.cSurface.g, root.cSurface.b, 0.55)
            border.width: 1
            border.color: password.activeFocus
                          ? Qt.rgba(root.cPrimary.r, root.cPrimary.g, root.cPrimary.b, 0.8)
                          : Qt.rgba(root.cFg.r, root.cFg.g, root.cFg.b, 0.15)

            transform: Translate { id: shakeX; x: 0 }
            SequentialAnimation {
                id: shake
                loops: 1
                NumberAnimation { target: shakeX; property: "x"; to: -10; duration: 50 }
                NumberAnimation { target: shakeX; property: "x"; to: 10; duration: 70 }
                NumberAnimation { target: shakeX; property: "x"; to: -6; duration: 60 }
                NumberAnimation { target: shakeX; property: "x"; to: 6; duration: 60 }
                NumberAnimation { target: shakeX; property: "x"; to: 0; duration: 50 }
            }

            TextInput {
                id: password
                anchors.left: parent.left
                anchors.right: go.left
                anchors.leftMargin: 18 * root.s
                anchors.rightMargin: 8 * root.s
                anchors.verticalCenter: parent.verticalCenter
                echoMode: TextInput.Password
                passwordCharacter: "●"
                font.family: root.uiFont
                font.pixelSize: 15 * root.s
                font.letterSpacing: 2
                color: root.cFg
                selectionColor: root.cPrimary
                clip: true
                focus: true
                enabled: !root.busy
                Keys.onReturnPressed: root.doLogin()
                Keys.onEnterPressed: root.doLogin()
                Keys.onEscapePressed: text = ""

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: password.text.length === 0
                    text: root.busy ? "Signing in…" : "Enter password"
                    font.family: root.uiFont
                    font.pixelSize: 14 * root.s
                    color: root.cFg
                    opacity: 0.5
                }
            }

            Rectangle {
                id: go
                anchors.right: parent.right
                anchors.rightMargin: 5 * root.s
                anchors.verticalCenter: parent.verticalCenter
                width: parent.height - 10 * root.s
                height: width
                radius: width / 2
                color: root.cPrimary
                opacity: password.text.length ? 1 : 0.45
                Behavior on opacity { NumberAnimation { duration: 150 } }
                Text {
                    anchors.centerIn: parent
                    text: root.icArrow
                    font.family: iconFont.name
                    font.pixelSize: parent.width * 0.55
                    color: root.cOnPrimary
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.doLogin()
                }
            }
        }

        // Status line: error, or caps-lock warning
        Text {
            id: errorText
            anchors.horizontalCenter: parent.horizontalCenter
            height: 18 * root.s
            text: ""
            font.family: root.uiFont
            font.pixelSize: 13 * root.s
            font.weight: Font.Medium
            color: "#ffb4ab"
            states: State {
                when: errorText.text === "" && keyboard.capsLock
                PropertyChanges {
                    errorText.text: "Caps Lock is on"
                    errorText.color: root.cFg
                    errorText.opacity: 0.7
                }
            }
        }
    }

    // ------------------------------------------------------------ bottom row
    component Pill: Rectangle {
        id: pill
        property string icon: ""
        property string label: ""
        signal clicked()
        height: 40 * root.s
        width: row.implicitWidth + 28 * root.s
        radius: height / 2
        color: Qt.rgba(root.cSurface.r, root.cSurface.g, root.cSurface.b, hover.containsMouse ? 0.75 : 0.5)
        border.width: 1
        border.color: Qt.rgba(root.cFg.r, root.cFg.g, root.cFg.b, 0.12)
        Behavior on color { ColorAnimation { duration: 120 } }
        Row {
            id: row
            anchors.centerIn: parent
            spacing: pill.label.length ? 8 * root.s : 0
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: pill.icon
                font.family: iconFont.name
                font.pixelSize: 18 * root.s
                color: root.cFg
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: pill.label.length > 0
                text: pill.label
                font.family: root.uiFont
                font.pixelSize: 13 * root.s
                font.weight: Font.Medium
                color: root.cFg
            }
        }
        MouseArea {
            id: hover
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pill.clicked()
        }
    }

    Pill {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 32 * root.s
        icon: root.icSession
        label: root.sessionName
        visible: sessionModel.rowCount() > 0
        onClicked: root.sessionIndex = (root.sessionIndex + 1) % sessionModel.rowCount()
    }

    Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 32 * root.s
        spacing: 10 * root.s
        Pill { icon: root.icSleep; label: "Sleep"; visible: sddm.canSuspend; onClicked: sddm.suspend() }
        Pill { icon: root.icReboot; label: "Restart"; visible: sddm.canReboot; onClicked: sddm.reboot() }
        Pill { icon: root.icPower; label: "Shut down"; visible: sddm.canPowerOff; onClicked: sddm.powerOff() }
    }

    Component.onCompleted: password.forceActiveFocus()
}
