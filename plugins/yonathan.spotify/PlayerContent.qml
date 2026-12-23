import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

PanelKeyCatcher {
  id: keyCatcher

  required property var host
  required property var spotify
  required property var strings

  property alias searchField: searchField
  property alias mainList: mainList

  readonly property color fg: host.fg
  readonly property color accent: host.accent
  readonly property color dim: host.dim
  readonly property color urgentColor: host.urgentColor
  readonly property string fontFamily: host.fontFamily
  readonly property color hoverFill: host.hoverFill
  readonly property color selectedFill: host.selectedFill

  blocked: searchField.activeFocus || clientIdField.activeFocus || soloistKeyField.activeFocus

  property bool _fromReturn: false

  onMoveRequested: function(dx, dy) {
    if (dy !== 0) host.moveListCursor(dy, mainList)
    else if (dx !== 0 && spotify.hasTrack) spotify.seekBy(dx * 10000)
  }
  onReturnRequested: {
    _fromReturn = true
    host.activateCurrentItem()
  }
  onActivateRequested: {
    if (_fromReturn) {
      _fromReturn = false
      return
    }
    spotify.togglePlayPause()
  }
  onCloseRequested: host.handleBackOrClose()
  onTabRequested: function(direction) {
    var tabs = ["search", "playlists", "albums", "songs", "podcasts", "devices", "setup"]
    var idx = tabs.indexOf(host.activeTab)
    if (idx < 0) idx = 0
    var nextIdx = (idx + direction + tabs.length) % tabs.length
    host.switchTab(tabs[nextIdx])
  }
  onTextKey: function(t) {
    if (t === " ") spotify.togglePlayPause()
    else if (t === "n" || t === "]") spotify.nextTrack()
    else if (t === "p" || t === "[") spotify.prevTrack()
    else if (t === "r") spotify.cycleRepeat()
    else if (t === "c") host.showCountdown = !host.showCountdown
    else if (t === "q") host.minimizeToBar()
    else if (t === "P") host.playSelectedContext()
    else if (t === "/") host.switchTab("search")
    else if (t === "1") host.switchTab("search")
    else if (t === "2") host.switchTab("playlists")
    else if (t === "3") host.switchTab("albums")
    else if (t === "4") host.switchTab("songs")
    else if (t === "5") host.switchTab("podcasts")
    else if (t === "6" || t === "d") host.switchTab("devices")
    else if (t === "7") host.switchTab("setup")
  }

  Keys.onPressed: function(event) {
    if (searchField.activeFocus || clientIdField.activeFocus || soloistKeyField.activeFocus) return
    if (event.key === Qt.Key_Backspace && spotify.drillKind !== "") {
      spotify.closeDrill()
      host.listCursor = 0
      event.accepted = true
    }
  }

  RowLayout {
    id: rootRow
    anchors.fill: parent
    anchors.margins: Style.space(24)
    spacing: Style.space(24)

    // =========================================================================
    // LEFT PANE (~28-30%): ALBUM ART + TRACK INFO + CONTROLS & PROGRESS BAR
    // =========================================================================
    Item {
      id: leftPane
      Layout.fillHeight: true
      Layout.preferredWidth: Math.max(Style.space(260), Math.round(rootRow.width * 0.28))
      Layout.minimumWidth: Style.space(250)
      Layout.maximumWidth: Math.max(Style.space(300), Math.round(rootRow.width * 0.34))

      readonly property int artSize: Math.max(
        Style.space(140),
        Math.min(Style.space(300), width - Style.space(16), Math.round(height * 0.44))
      )

      ColumnLayout {
        anchors.fill: parent
        spacing: Style.space(16)

        Item { Layout.fillHeight: true }

        // Album Art (strictly bounded square, centered cleanly)
        Rectangle {
          Layout.alignment: Qt.AlignHCenter
          Layout.preferredWidth: leftPane.artSize
          Layout.preferredHeight: leftPane.artSize
          Layout.maximumWidth: leftPane.artSize
          Layout.maximumHeight: leftPane.artSize
          radius: Style.cornerRadius
          color: Qt.rgba(keyCatcher.fg.r, keyCatcher.fg.g, keyCatcher.fg.b, 0.07)
          clip: true

          Image {
            anchors.fill: parent
            source: spotify.trackArtPath
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: status === Image.Ready
          }

          Text {
            anchors.centerIn: parent
            visible: spotify.trackArtPath === ""
            textFormat: Text.PlainText
            text: "󰓇"
            color: keyCatcher.dim
            font.family: keyCatcher.fontFamily
            font.pixelSize: Style.space(64)
          }
        }

        // Track Title / Artist / Album
        ColumnLayout {
          Layout.fillWidth: true
          Layout.maximumWidth: Math.max(leftPane.artSize + Style.space(80), Style.space(360))
          Layout.alignment: Qt.AlignHCenter
          spacing: Style.space(4)

          Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: spotify.hasTrack ? spotify.trackName : strings.t("spotify.nothingPlaying")
            color: keyCatcher.fg
            font.family: keyCatcher.fontFamily
            font.pixelSize: Style.font.heading
            font.bold: true
            elide: Text.ElideRight
          }

          Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: spotify.hasTrack ? spotify.trackArtist : strings.t("spotify.selectToPlay")
            color: keyCatcher.dim
            font.family: keyCatcher.fontFamily
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
          }

          Text {
            Layout.fillWidth: true
            visible: spotify.hasTrack && spotify.trackAlbum !== ""
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: spotify.trackAlbum
            color: Qt.darker(keyCatcher.dim, 1.15)
            font.family: keyCatcher.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }
        }

        Item { Layout.fillHeight: true }

        // ---- CONTROLS & PROGRESS BAR (pinned cleanly at bottom of left pane) ----
        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.space(10)
          visible: spotify.authenticated

          // Progress bar + elapsed / countdown
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(10)

            Text {
              textFormat: Text.PlainText
              text: Model.formatMs(spotify.progressMs)
              color: keyCatcher.dim
              font.family: keyCatcher.fontFamily
              font.pixelSize: Style.font.caption
            }

            Item {
              Layout.fillWidth: true
              height: Style.space(18)

              Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: Style.space(5)
                radius: Style.cornerRadius > 0 ? height / 2 : 0
                color: Qt.rgba(keyCatcher.fg.r, keyCatcher.fg.g, keyCatcher.fg.b, 0.14)

                Rectangle {
                  width: Math.round(parent.width * Model.progressRatio(spotify.progressMs, spotify.durationMs))
                  height: parent.height
                  radius: parent.radius
                  color: Style.selectedStateColor(keyCatcher.fg, keyCatcher.accent)

                  Behavior on width {
                    NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
                  }
                }
              }

              MouseArea {
                anchors.fill: parent
                enabled: spotify.hasTrack && spotify.durationMs > 0
                cursorShape: Qt.PointingHandCursor
                onClicked: function(mouse) {
                  var ratio = Model.clamp(mouse.x / Math.max(1, width), 0, 1)
                  spotify.seekTo(Math.round(ratio * spotify.durationMs))
                }
              }
            }

            Text {
              textFormat: Text.PlainText
              text: host.showCountdown
                ? Model.formatRemaining(spotify.progressMs, spotify.durationMs)
                : Model.formatMs(spotify.durationMs)
              color: keyCatcher.dim
              font.family: keyCatcher.fontFamily
              font.pixelSize: Style.font.caption

              MouseArea {
                id: timeToggleMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: host.showCountdown = !host.showCountdown

                PanelToolTip {
                  visible: timeToggleMouse.containsMouse
                  text: strings.t("spotify.toggleCountdown")
                  fontFamily: keyCatcher.fontFamily
                }
              }
            }
          }

          // Transport controls + active device pill
          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(8)

            // Active device pill on the left
            Rectangle {
              implicitWidth: Math.min(Style.space(180), devRow.implicitWidth + Style.space(16))
              implicitHeight: Style.space(28)
              radius: Style.cornerRadius
              color: devBadgeMouse.containsMouse ? keyCatcher.hoverFill : Qt.rgba(keyCatcher.fg.r, keyCatcher.fg.g, keyCatcher.fg.b, 0.05)

              RowLayout {
                id: devRow
                anchors.fill: parent
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                spacing: Style.space(6)

                Text {
                  textFormat: Text.PlainText
                  text: Model.deviceIcon(spotify.deviceType)
                  color: spotify.deviceName !== "" ? keyCatcher.accent : keyCatcher.dim
                  font.family: keyCatcher.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }

                Text {
                  Layout.fillWidth: true
                  textFormat: Text.PlainText
                  text: spotify.deviceName !== "" ? spotify.deviceName : strings.t("spotify.noDevice")
                  color: spotify.deviceName !== "" ? keyCatcher.fg : keyCatcher.dim
                  font.family: keyCatcher.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }

              MouseArea {
                id: devBadgeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: host.switchTab("devices")
              }
            }

            Item { Layout.fillWidth: true }

            // Prev / Play-Pause / Next / Loop
            PanelActionButton {
              iconText: "󰒮"
              tooltipText: strings.t("spotify.prev")
              foreground: keyCatcher.fg
              fontFamily: keyCatcher.fontFamily
              onClicked: spotify.prevTrack()
            }

            PanelActionButton {
              iconText: spotify.playing ? "󰏤" : "󰐊"
              tooltipText: spotify.playing ? strings.t("spotify.pause") : strings.t("spotify.play")
              foreground: keyCatcher.fg
              fontFamily: keyCatcher.fontFamily
              onClicked: spotify.togglePlayPause()
            }

            PanelActionButton {
              iconText: "󰒭"
              tooltipText: strings.t("spotify.next")
              foreground: keyCatcher.fg
              fontFamily: keyCatcher.fontFamily
              onClicked: spotify.nextTrack()
            }

            PanelActionButton {
              iconText: Model.repeatIcon(spotify.repeatState)
              tooltipText: spotify.repeatState === "track"
                ? strings.t("spotify.repeatTrack")
                : (spotify.repeatState === "context" ? strings.t("spotify.repeatContext") : strings.t("spotify.repeatOff"))
              foreground: spotify.repeatState === "off" ? keyCatcher.dim : keyCatcher.accent
              fontFamily: keyCatcher.fontFamily
              onClicked: spotify.cycleRepeat()
            }
          }

          // Subtle keybind hints
          Text {
            Layout.fillWidth: true
            topPadding: Style.space(4)
            textFormat: Text.PlainText
            text: strings.t("spotify.hints")
            color: Qt.darker(keyCatcher.dim, 1.15)
            font.family: keyCatcher.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
          }
        }
      }
    }

    // Vertical hairline divider
    Rectangle {
      Layout.fillHeight: true
      Layout.preferredWidth: Style.spacing.hairline
      color: keyCatcher.fg
      opacity: 0.14
    }

    // =========================================================================
    // RIGHT PANE (~70%): TOP NAVIGATION + LIBRARY / SEARCH / DEVICES LIST
    // =========================================================================
    ColumnLayout {
      Layout.fillHeight: true
      Layout.fillWidth: true
      spacing: Style.space(14)

      // Top Header + Minimize to bar
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.space(8)

        PanelActionButton {
          visible: spotify.authenticated && spotify.drillKind !== ""
          iconText: "󰁍"
          tooltipText: strings.t("spotify.back")
          foreground: keyCatcher.fg
          fontFamily: keyCatcher.fontFamily
          onClicked: {
            spotify.closeDrill()
            host.listCursor = 0
          }
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: {
            if (!spotify.authenticated) return strings.t("spotify.title")
            if (spotify.drillKind !== "") return spotify.drillTitle
            if (host.activeTab === "search") return strings.t("spotify.tabSearch")
            if (host.activeTab === "playlists") return strings.t("spotify.tabPlaylists")
            if (host.activeTab === "albums") return strings.t("spotify.tabAlbums")
            if (host.activeTab === "songs") return strings.t("spotify.tabSongs")
            if (host.activeTab === "podcasts") return strings.t("spotify.tabPodcasts")
            if (host.activeTab === "devices") return strings.t("spotify.tabDevices")
            return strings.t("spotify.tabSetup")
          }
          color: keyCatcher.fg
          font.family: keyCatcher.fontFamily
          font.pixelSize: Style.font.heading
          font.bold: true
          elide: Text.ElideRight
        }

        PanelActionButton {
          visible: spotify.authenticated && spotify.drillKind !== "" && spotify.drillKind !== "podcast"
          iconText: "󰐊"
          tooltipText: strings.t("spotify.playAll")
          foreground: keyCatcher.accent
          fontFamily: keyCatcher.fontFamily
          onClicked: host.playSelectedContext()
        }

        PanelActionButton {
          visible: spotify.authenticated && host.activeTab === "devices"
          iconText: "󰑐"
          tooltipText: "Refresh devices"
          foreground: keyCatcher.dim
          fontFamily: keyCatcher.fontFamily
          onClicked: spotify.refreshDevices()
        }

        PanelActionButton {
          iconText: "󰖰"
          tooltipText: strings.t("spotify.minimizeToBar")
          foreground: keyCatcher.dim
          fontFamily: keyCatcher.fontFamily
          onClicked: host.minimizeToBar()
        }
      }

      // Navigation Pills (Search / Playlists / Albums / Songs / Podcasts / Devices / Setup)
      Flow {
        Layout.fillWidth: true
        spacing: Style.space(6)
        visible: spotify.authenticated

        Repeater {
          model: [
            { id: "search", key: "1", icon: "󰍉", label: strings.t("spotify.tabSearch") },
            { id: "playlists", key: "2", icon: "󰲸", label: strings.t("spotify.tabPlaylists") },
            { id: "albums", key: "3", icon: "󰀥", label: strings.t("spotify.tabAlbums") },
            { id: "songs", key: "4", icon: "󰝚", label: strings.t("spotify.tabSongs") },
            { id: "podcasts", key: "5", icon: "󰍬", label: strings.t("spotify.tabPodcasts") },
            { id: "devices", key: "6", icon: "󰓃", label: strings.t("spotify.tabDevices") },
            { id: "setup", key: "7", icon: "󰒓", label: strings.t("spotify.tabSetup") }
          ]

          Rectangle {
            required property var modelData
            readonly property bool selected: host.activeTab === modelData.id
            width: pillRow.implicitWidth + Style.space(20)
            height: Style.space(32)
            radius: Style.cornerRadius
            color: selected ? keyCatcher.selectedFill : (pillMouse.containsMouse ? keyCatcher.hoverFill : Qt.rgba(keyCatcher.fg.r, keyCatcher.fg.g, keyCatcher.fg.b, 0.04))
            border.width: selected ? Style.spacing.hairline : 0
            border.color: Style.normalBorderFor(keyCatcher.fg, keyCatcher.accent)

            Row {
              id: pillRow
              anchors.centerIn: parent
              spacing: Style.space(6)

              Text {
                textFormat: Text.PlainText
                text: "[" + modelData.key + "]"
                color: selected ? keyCatcher.accent : Qt.darker(keyCatcher.dim, 1.15)
                font.family: keyCatcher.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Text {
                textFormat: Text.PlainText
                text: modelData.label
                color: selected ? keyCatcher.fg : keyCatcher.dim
                font.family: keyCatcher.fontFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: selected
              }
            }

            MouseArea {
              id: pillMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: host.switchTab(modelData.id)
            }
          }
        }
      }

      PanelSeparator {
        Layout.fillWidth: true
        foreground: keyCatcher.fg
        visible: spotify.authenticated
      }

      // Error / rate-limit banner
      Text {
        visible: spotify.lastError !== "" || spotify.rateLimitedSec > 0
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: spotify.rateLimitedSec > 0
          ? strings.t("spotify.rateLimited").arg(Commons.I18n.formatNumber(spotify.rateLimitedSec))
          : spotify.lastError
        color: keyCatcher.urgentColor
        font.family: keyCatcher.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      // Search input
      TextField {
        id: searchField
        visible: spotify.authenticated && host.activeTab === "search"
        Layout.fillWidth: true
        foreground: keyCatcher.fg
        font.family: keyCatcher.fontFamily
        placeholderText: strings.t("spotify.searchPlaceholder")
        onAccepted: {
          spotify.search(text)
          keyCatcher.forceActiveFocus()
        }
        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Escape) {
            keyCatcher.forceActiveFocus()
            event.accepted = true
          } else if (event.key === Qt.Key_Down) {
            host.cursorActive = true
            host.listCursor = 0
            keyCatcher.forceActiveFocus()
            event.accepted = true
          }
        }
      }

      // Local Spotify Soloist daemon card (in Devices tab)
      CursorSurface {
        visible: spotify.authenticated && host.activeTab === "devices"
        Layout.fillWidth: true
        implicitHeight: daemonCol.implicitHeight + Style.space(20)
        foreground: keyCatcher.fg

        ColumnLayout {
          id: daemonCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.margins: Style.space(10)
          spacing: Style.space(8)

          RowLayout {
            Layout.fillWidth: true
            spacing: Style.space(10)

            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(2)

              Text {
                textFormat: Text.PlainText
                text: strings.t("spotify.localDaemon")
                color: keyCatcher.dim
                font.family: keyCatcher.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: !spotify.daemonInstalled
                  ? strings.t("spotify.daemonMissing")
                  : (!spotify.daemonAuthenticated
                    ? strings.t("spotify.daemonNeedsAuth")
                    : (spotify.daemonRunning ? strings.t("spotify.daemonRunning") : strings.t("spotify.daemonStopped")))
                color: (spotify.daemonRunning && spotify.daemonAuthenticated) ? keyCatcher.accent : keyCatcher.dim
                font.family: keyCatcher.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }

            Rectangle {
              visible: spotify.daemonInstalled && spotify.daemonAuthenticated
              implicitWidth: daemonBtnLabel.implicitWidth + Style.space(16)
              implicitHeight: Style.space(26)
              radius: Style.cornerRadius
              color: daemonBtnMouse.containsMouse ? keyCatcher.hoverFill : "transparent"
              border.width: Style.spacing.hairline
              border.color: Style.normalBorderFor(keyCatcher.fg, keyCatcher.accent)

              Text {
                id: daemonBtnLabel
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: spotify.daemonRunning ? strings.t("spotify.restartDaemon") : strings.t("spotify.startDaemon")
                color: keyCatcher.fg
                font.family: keyCatcher.fontFamily
                font.pixelSize: Style.font.caption
              }

              MouseArea {
                id: daemonBtnMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: spotify.daemonAction(spotify.daemonRunning ? "restart" : "start")
              }
            }
          }

          RowLayout {
            visible: spotify.daemonInstalled && !spotify.daemonAuthenticated
            Layout.fillWidth: true
            spacing: Style.space(8)

            TextField {
              id: soloistKeyField
              Layout.fillWidth: true
              foreground: keyCatcher.fg
              font.family: keyCatcher.fontFamily
              echoMode: TextInput.Password
              placeholderText: strings.t("spotify.soloistKeyPlaceholder")
              onAccepted: {
                spotify.saveSoloistKey(text)
                text = ""
                keyCatcher.forceActiveFocus()
              }
              Keys.onEscapePressed: function(event) {
                keyCatcher.forceActiveFocus()
                event.accepted = true
              }
            }

            Rectangle {
              implicitWidth: saveKeyLabel.implicitWidth + Style.space(16)
              implicitHeight: Style.space(28)
              radius: Style.cornerRadius
              color: saveKeyMouse.containsMouse ? keyCatcher.hoverFill : keyCatcher.selectedFill
              border.width: Style.spacing.hairline
              border.color: Style.normalBorderFor(keyCatcher.fg, keyCatcher.accent)

              Text {
                id: saveKeyLabel
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: spotify.daemonAuthInProgress ? strings.t("spotify.savingKey") : strings.t("spotify.saveAndStart")
                color: keyCatcher.fg
                font.family: keyCatcher.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              MouseArea {
                id: saveKeyMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: !spotify.daemonAuthInProgress
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  spotify.saveSoloistKey(soloistKeyField.text)
                  soloistKeyField.text = ""
                  keyCatcher.forceActiveFocus()
                }
              }
            }
          }
        }
      }

      // Main virtualized list
      ListView {
        id: mainList
        visible: spotify.authenticated && host.activeTab !== "setup" && host.currentItems.length > 0
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: Style.space(4)
        model: host.currentItems
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        // Track actual pointer coordinates in viewport space so scrolling the
        // list underneath a stationary mouse never hijacks keyboard selection.
        property real lastPointerX: -1
        property real lastPointerY: -1

        delegate: CursorSurface {
          id: rowSurface
          required property var modelData
          required property int index

          width: mainList.width
          implicitHeight: Math.max(rowLayout.implicitHeight, Style.space(48)) + Style.space(16)
          hasCursor: host.cursorActive && host.listCursor === index
          current: (host.activeTab === "devices" && modelData.isActive === true)
            || (modelData.uri && modelData.uri === spotify.trackUri)
          foreground: keyCatcher.fg
          fill: keyCatcher.hoverFill
          currentFill: keyCatcher.selectedFill

          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPositionChanged: function(mouse) {
              var pt = mapToItem(mainList, mouse.x, mouse.y)
              if (Math.abs(pt.x - mainList.lastPointerX) < 1 && Math.abs(pt.y - mainList.lastPointerY) < 1) return
              mainList.lastPointerX = pt.x
              mainList.lastPointerY = pt.y
              host.cursorActive = true
              host.listCursor = index
            }
            onClicked: {
              host.cursorActive = true
              host.listCursor = index
              host.activateItem(modelData)
            }
          }

          RowLayout {
            id: rowLayout
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.space(12)
            anchors.rightMargin: Style.space(14)
            spacing: Style.space(14)

            // Album / Playlist / Podcast Art Thumbnail (or icon for devices)
            Rectangle {
              readonly property bool hasArt: host.activeTab !== "devices" && !!modelData.artUrl && String(modelData.artUrl) !== ""
              Layout.preferredWidth: host.activeTab === "devices" ? Style.space(34) : Style.space(48)
              Layout.preferredHeight: host.activeTab === "devices" ? Style.space(34) : Style.space(48)
              radius: Style.cornerRadius
              color: Qt.rgba(keyCatcher.fg.r, keyCatcher.fg.g, keyCatcher.fg.b, 0.07)
              clip: true

              Image {
                anchors.fill: parent
                source: parent.hasArt ? String(modelData.artUrl) : ""
                sourceSize.width: 96
                sourceSize.height: 96
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                visible: parent.hasArt && status === Image.Ready
              }

              Text {
                anchors.centerIn: parent
                visible: !parent.hasArt
                textFormat: Text.PlainText
                text: {
                  if (host.activeTab === "devices") return Model.deviceIcon(modelData.type)
                  if (modelData.kind === "playlist") return "󰲸"
                  if (modelData.kind === "album") return "󰀥"
                  if (modelData.kind === "show" || modelData.kind === "episode") return "󰍬"
                  return "󰝚"
                }
                color: rowSurface.current ? keyCatcher.accent : keyCatcher.dim
                font.family: keyCatcher.fontFamily
                font.pixelSize: Style.font.heading
              }
            }

            ColumnLayout {
              Layout.fillWidth: true
              spacing: Style.space(3)

              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: String(modelData.name || "")
                color: keyCatcher.fg
                font.family: keyCatcher.fontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: rowSurface.current
                elide: Text.ElideRight
              }

              Text {
                Layout.fillWidth: true
                visible: text !== ""
                textFormat: Text.PlainText
                text: {
                  if (host.activeTab === "devices") {
                    if (modelData.isActive) return strings.t("spotify.activeDevice")
                    if (modelData.source === "cast") return (modelData.castModel ? String(modelData.castModel) + " · " : "") + "Google Cast (idle — click to wake)"
                    return String(modelData.type || "")
                  }
                  if (modelData.kind === "track") {
                    return String(modelData.artist || "") + (modelData.album ? " · " + modelData.album : "")
                  }
                  if (modelData.kind === "episode") {
                    return String(modelData.artist || "")
                  }
                  if (modelData.kind === "album") {
                    return String(modelData.artist || "")
                  }
                  if (modelData.kind === "show") {
                    var epCount = Number(modelData.totalEpisodes || 0)
                    var epStr = strings.tn("spotify.episodeCount", epCount).arg(Commons.I18n.formatNumber(epCount))
                    return modelData.publisher ? (modelData.publisher + " · " + epStr) : epStr
                  }
                  if (modelData.kind === "playlist") {
                    var count = Number(modelData.totalTracks || 0)
                    var countStr = strings.tn("spotify.trackCount", count).arg(Commons.I18n.formatNumber(count))
                    return modelData.owner ? (modelData.owner + " · " + countStr) : countStr
                  }
                  return ""
                }
                color: keyCatcher.dim
                font.family: keyCatcher.fontFamily
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }
            }

            Text {
              visible: (modelData.kind === "track" || modelData.kind === "episode") && Number(modelData.durationMs || 0) > 0
              textFormat: Text.PlainText
              text: Model.formatMs(modelData.durationMs)
              color: keyCatcher.dim
              font.family: keyCatcher.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
          }
        }
      }

      // Empty / loading state
      Item {
        visible: spotify.authenticated && host.activeTab !== "setup" && host.currentItems.length === 0
        Layout.fillWidth: true
        Layout.fillHeight: true

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: {
            if (spotify.searching) return strings.t("spotify.searching")
            if (spotify.loadingBrowse) return strings.t("spotify.loading")
            if (host.activeTab === "search") {
              return spotify.lastSearchQuery === "" ? strings.t("spotify.searchPrompt") : strings.t("spotify.noResults")
            }
            if (host.activeTab === "playlists") {
              return spotify.drillKind === "playlist" ? strings.t("spotify.noTracks") : strings.t("spotify.noPlaylists")
            }
            if (host.activeTab === "albums") {
              return spotify.drillKind === "album" ? strings.t("spotify.noTracks") : strings.t("spotify.noAlbums")
            }
            if (host.activeTab === "songs") return strings.t("spotify.noSongs")
            if (host.activeTab === "podcasts") {
              return spotify.drillKind === "podcast" ? strings.t("spotify.noTracks") : strings.t("spotify.noPodcasts")
            }
            if (host.activeTab === "devices") return strings.t("spotify.noDevices")
            return ""
          }
          color: keyCatcher.dim
          font.family: keyCatcher.fontFamily
          font.pixelSize: Style.font.body
        }
      }

      // Login / Setup View
      ColumnLayout {
        visible: !spotify.authenticated || host.activeTab === "setup"
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Style.space(12)

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: spotify.authenticated ? strings.t("spotify.signedInAs") : strings.t("spotify.loginHeading")
          color: keyCatcher.fg
          font.family: keyCatcher.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
        }

        Text {
          visible: !spotify.authenticated
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: strings.t("spotify.loginBody")
          color: keyCatcher.dim
          font.family: keyCatcher.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.WordWrap
        }

        Rectangle {
          implicitWidth: loginLabel.implicitWidth + Style.space(24)
          implicitHeight: Style.space(32)
          radius: Style.cornerRadius
          color: loginMouse.containsMouse ? keyCatcher.hoverFill : keyCatcher.selectedFill
          border.width: Style.spacing.hairline
          border.color: Style.normalBorderFor(keyCatcher.fg, keyCatcher.accent)

          Text {
            id: loginLabel
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: spotify.authInProgress
              ? strings.t("spotify.loggingIn")
              : (spotify.authenticated ? strings.t("spotify.logoutButton") : strings.t("spotify.loginButton"))
            color: keyCatcher.fg
            font.family: keyCatcher.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: true
          }

          MouseArea {
            id: loginMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: !spotify.authInProgress
            cursorShape: Qt.PointingHandCursor
            onClicked: spotify.authenticated ? spotify.logout() : spotify.login()
          }
        }

        PanelSeparator { Layout.fillWidth: true; foreground: keyCatcher.fg }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: strings.t("spotify.customClientHeading")
          color: keyCatcher.dim
          font.family: keyCatcher.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(8)

          TextField {
            id: clientIdField
            Layout.fillWidth: true
            foreground: keyCatcher.fg
            font.family: keyCatcher.fontFamily
            text: spotify.customClientId
            placeholderText: strings.t("spotify.customClientPlaceholder")
            onAccepted: {
              spotify.setCustomClientId(text)
              keyCatcher.forceActiveFocus()
            }
            Keys.onEscapePressed: function(event) {
              keyCatcher.forceActiveFocus()
              event.accepted = true
            }
          }

          Rectangle {
            implicitWidth: saveClientLabel.implicitWidth + Style.space(18)
            implicitHeight: Style.space(30)
            radius: Style.cornerRadius
            color: saveClientMouse.containsMouse ? keyCatcher.hoverFill : "transparent"
            border.width: Style.spacing.hairline
            border.color: Style.normalBorderFor(keyCatcher.fg, keyCatcher.accent)

            Text {
              id: saveClientLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: strings.t("spotify.saveClient")
              color: keyCatcher.fg
              font.family: keyCatcher.fontFamily
              font.pixelSize: Style.font.caption
            }

            MouseArea {
              id: saveClientMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: spotify.setCustomClientId(clientIdField.text)
            }
          }
        }

        Text {
          visible: spotify.statusMessage === "saved"
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: strings.t("spotify.clientSaved")
          color: keyCatcher.accent
          font.family: keyCatcher.fontFamily
          font.pixelSize: Style.font.caption
        }

        Item { Layout.fillHeight: true }
      }
    }
  }
}
