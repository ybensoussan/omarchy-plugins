import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Ui

// Searchable Remmina connection launcher. Styled like Omarchy's menu and the other
// overlay plugins: focused-monitor overlay with scrim, BorderSurface card, FilterInput
// header, transparent rows, and theme selected colours on the active row.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  property var connections: []
  property var matches: []
  property int selected: 0
  property string query: ""
  property bool pointerMoved: false

  readonly property color background: Color.menu.background
  readonly property color foreground: Color.menu.text
  readonly property color scrim: Color.menu.scrim
  readonly property color selectedBackground: Color.menu.selectedBackground
  readonly property color selectedText: Color.menu.selectedText
  readonly property var borderSpec: Border.surfaceSpec("menu", "border", Color.menu.border, Math.max(1, Style.space(2)))
  readonly property var selectedBorderSpec: Border.surfaceSpec("menu", "selected-border", Color.menu.selectedBorder, 0)
  readonly property string font: Style.font.menuFamily
  readonly property int cornerRadius: Style.cornerRadius
  readonly property int headerHeight: Math.max(Style.space(34), Style.font.title + Style.spacing.controlPaddingY * 2)
  readonly property int rowHeight: Math.max(Style.space(52), Style.font.body + Style.font.caption + Style.spacing.rowPaddingX * 2)
  readonly property int maxVisibleRows: 8
  readonly property int rowSpacing: Style.spacing.xs

  readonly property string script: String(Qt.resolvedUrl("list.sh")).replace(/^file:\/\//, "")

  function refresh() {
    loadConnections.running = true
  }

  function open() {
    pointerMoved = false
    query = ""
    filter.text = ""
    selected = 0
    opened = true
    refresh()
  }

  function close() {
    opened = false
  }

  function subtitleFor(entry) {
    if (!entry) return ""
    var parts = []
    if (entry.server) parts.push(entry.server)
    if (entry.username) parts.push("user: " + entry.username)
    return parts.join("  ·  ")
  }

  function updateMatches() {
    var terms = query.trim().toLowerCase().split(/\s+/).filter(function(t) { return t })
    matches = connections.filter(function(entry) {
      var haystack = (entry.name + " " + entry.proto + " " + entry.server + " " + entry.username).toLowerCase()
      return terms.every(function(term) { return haystack.indexOf(term) >= 0 })
    })
    selected = 0
  }

  function step(delta) {
    var count = matches.length
    if (count === 0) return
    selected = Math.max(0, Math.min(count - 1, selected + delta))
  }

  function activate(index) {
    var entry = matches[index]
    if (!entry || !entry.file) return
    close()
    Quickshell.execDetached(["uwsm-app", "--", "remmina", "-c", entry.file])
  }

  onQueryChanged: {
    if (query !== "") panel.pinCard()
    updateMatches()
  }

  Process {
    id: loadConnections
    command: [root.script]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.connections = text.split("\n").filter(function(l) { return l }).map(function(l) {
          var p = l.split("\t")
          return {
            name: p[0] || "",
            proto: p[1] || "",
            server: p[2] || "",
            username: p[3] || "",
            file: p[4] || ""
          }
        })
        root.updateMatches()
        if (root.opened) filter.forceActiveFocus()
      }
    }
  }

  IpcHandler {
    target: "yonathan.remmina-launcher"
    function toggle(): void { if (root.opened) root.close(); else root.open() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
  }

  // Not Ui/OverlayWindow: monitors scaled below 1 report DPR 1 and would never reveal it.
  PanelWindow {
    id: panel
    readonly property bool shown: root.opened
    readonly property bool contentRevealed: shown && visible
    visible: shown
    screen: {
      var name = Hyprland.focusedMonitor ? String(Hyprland.focusedMonitor.name || "") : ""
      for (var i = 0; i < Quickshell.screens.length; i++) if (Quickshell.screens[i].name === name) return Quickshell.screens[i]
      return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    }
    anchors { top: true; left: true; bottom: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "yonathan-remmina-launcher"

    property int cardTop: -1
    readonly property int centeredTop: Math.max(Style.gapsOut, Math.round((height - card.height) / 2))
    onShownChanged: if (!shown) cardTop = -1
    function pinCard() { if (contentRevealed && height > 0 && cardTop < 0) cardTop = centeredTop }
    onContentRevealedChanged: if (contentRevealed) Qt.callLater(function() { filter.forceActiveFocus() })

    Rectangle { anchors.fill: parent; color: root.scrim }
    MouseArea { anchors.fill: parent; onClicked: root.close() }

    BorderSurface {
      id: card
      anchors.horizontalCenter: parent.horizontalCenter
      y: panel.cardTop >= 0 ? panel.cardTop : panel.centeredTop
      width: Math.min(Math.max(Style.space(520), Style.space(640)), Math.max(Style.space(320), panel.width - 2 * Style.gapsOut))
      height: content.implicitHeight + 2 * padding
      radius: root.cornerRadius
      color: root.background
      borderSpec: root.borderSpec
      padding: Style.spacing.panelPadding

      MouseArea { anchors.fill: parent }

      Item {
        id: keys
        Keys.onPressed: function(event) {
          var ctrl = event.modifiers & Qt.ControlModifier
          switch (event.key) {
          case Qt.Key_Escape: root.close(); break
          case Qt.Key_Up:
          case Qt.Key_Backtab: root.step(-1); break
          case Qt.Key_Down:
          case Qt.Key_Tab: root.step(1); break
          case Qt.Key_PageUp: root.step(-root.maxVisibleRows); break
          case Qt.Key_PageDown: root.step(root.maxVisibleRows); break
          case Qt.Key_Return:
          case Qt.Key_Enter: root.activate(root.selected); break
          default:
            if (ctrl && event.key === Qt.Key_N) root.step(1)
            else if (ctrl && event.key === Qt.Key_P) root.step(-1)
            else return
          }
          event.accepted = true
        }
      }

      Column {
        id: content
        x: card.padding
        y: card.padding
        width: card.width - 2 * card.padding
        spacing: Style.spacing.md

        // ---------- header: search line ----------
        Item {
          width: parent.width
          height: root.headerHeight

          FilterInput {
            id: filter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            keyHandler: keys
            color: root.foreground
            font.family: root.font
            font.pixelSize: Style.font.heading
            onTextChanged: root.query = text
          }

          Text {
            textFormat: Text.PlainText
            anchors.fill: filter
            verticalAlignment: Text.AlignVCenter
            visible: !filter.text && !filter.preeditText
            text: "Remmina connections…"
            color: root.foreground
            opacity: 0.58
            font.family: root.font
            font.pixelSize: Style.font.heading
            elide: Text.ElideRight
          }
        }

        PanelSeparator {
          width: parent.width
          foreground: root.foreground
        }

        // ---------- results ----------
        ListView {
          id: list
          visible: root.matches.length > 0
          width: parent.width
          readonly property int shownCount: Math.min(root.matches.length, root.maxVisibleRows)
          height: shownCount > 0 ? shownCount * root.rowHeight + (shownCount - 1) * root.rowSpacing : 0
          model: root.matches
          clip: true
          spacing: root.rowSpacing
          boundsBehavior: Flickable.StopAtBounds
          currentIndex: root.selected
          onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)

          delegate: BorderSurface {
            id: row
            required property var modelData
            required property int index
            readonly property bool hasCursor: index === root.selected
            readonly property color ink: hasCursor ? root.selectedText : root.foreground
            readonly property string subtitle: root.subtitleFor(modelData)

            width: list.width
            height: root.rowHeight
            radius: root.cornerRadius
            color: hasCursor ? root.selectedBackground : "transparent"
            borderSpec: hasCursor ? root.selectedBorderSpec : Border.none()

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onPositionChanged: {
                if (!root.pointerMoved) { root.pointerMoved = true; return }
                if (!row.hasCursor) root.selected = row.index
              }
              onClicked: root.activate(row.index)
            }

            Column {
              anchors.left: parent.left
              anchors.right: proto.left
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Border.left(root.selectedBorderSpec) + Style.space(12)
              anchors.rightMargin: Style.space(12)
              spacing: Style.space(2)

              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: row.modelData.name
                color: row.ink
                font.family: root.font
                font.pixelSize: Style.font.body
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                textFormat: Text.PlainText
                visible: row.subtitle !== ""
                width: parent.width
                text: row.subtitle
                color: row.ink
                opacity: row.hasCursor ? 0.85 : 0.6
                font.family: root.font
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }

            Text {
              id: proto
              textFormat: Text.PlainText
              anchors.right: parent.right
              anchors.rightMargin: Border.right(root.selectedBorderSpec) + Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              text: row.modelData.proto
              color: row.ink
              opacity: row.hasCursor ? 0.9 : 0.55
              font.family: root.font
              font.pixelSize: Style.font.caption
              font.bold: true
            }
          }
        }

        Text {
          textFormat: Text.PlainText
          visible: root.matches.length === 0
          width: parent.width
          height: Style.space(64)
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
          text: root.connections.length === 0 ? "No saved Remmina connections" : "No connections match your search"
          color: root.foreground
          opacity: 0.58
          font.family: root.font
          font.pixelSize: Style.font.body
        }

        // ---------- footer ----------
        Item {
          width: parent.width
          height: footerLeft.implicitHeight

          Text {
            id: footerLeft
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "↑↓ move  ·  Enter connect  ·  Esc close"
            color: root.foreground
            opacity: 0.55
            font.family: root.font
            font.pixelSize: Style.font.caption
          }

          Text {
            textFormat: Text.PlainText
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.query.trim() !== ""
              ? root.matches.length + " / " + root.connections.length
              : root.connections.length + (root.connections.length === 1 ? " connection" : " connections")
            color: root.foreground
            opacity: 0.55
            font.family: root.font
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }
}
