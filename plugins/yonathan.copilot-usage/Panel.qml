import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  moduleName: "yonathan.copilot-usage"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property string dir: Quickshell.env("HOME") + "/.config/omarchy/plugins/yonathan.copilot-usage"
  property var usage: null
  property string error: ""
  property bool loading: false
  property var updated: null
  property int hoverDay: -1

  readonly property color fg: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(fg, 1.4)
  readonly property color accent: Commons.Color.accent
  readonly property color track: Qt.rgba(fg.r, fg.g, fg.b, 0.12)
  readonly property color includedColor: Qt.rgba(fg.r, fg.g, fg.b, 0.38)
  readonly property string family: bar ? bar.fontFamily : Style.font.family

  readonly property real pool: usage ? Number(usage.pool) || 0 : 0
  readonly property real includedUsed: usage ? Number(usage.included) || 0 : 0
  readonly property int includedPct: pool > 0 ? Math.round(includedUsed / pool * 100) : 0
  readonly property real additional: usage ? Number(usage.additional) || 0 : 0

  readonly property string label: error && !usage ? " !" : !usage ? " …"
    : " " + includedPct + "% · $" + Math.round(additional)

  function n(v) { return Math.round(v).toLocaleString(Qt.locale("en_US"), "f", 0) }
  function usd(v) { return "$" + Number(v).toFixed(2) }
  function monthName() {
    return usage ? Qt.locale("en_US").monthName(usage.month - 1, Locale.LongFormat) + " " + usage.year : ""
  }
  function daysLeft() {
    if (!usage) return 0
    var dim = new Date(usage.year, usage.month, 0).getDate()
    return dim - usage.day + 1
  }

  function refresh() {
    if (fetcher.running) return
    loading = true
    fetcher.running = true
  }

  function open() {
    root.controller.show()
    if (!usage || !updated || Date.now() - updated > 60000) refresh()
  }

  function close() { root.controller.hide() }
  function toggle() { opened ? close() : open() }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  Process {
    id: fetcher
    command: [root.dir + "/copilot-usage.py"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.loading = false
        try {
          var all = JSON.parse(text)
          var o = all[0]
          if (!o) { root.error = "No organization configured"; return }
          if (o.error) { root.error = o.error; return }
          root.usage = o
          root.error = ""
          root.updated = Date.now()
        } catch (e) {
          root.error = "Could not read usage data"
        }
      }
    }
  }

  Timer {
    interval: 1800000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  component Dim: Text {
    textFormat: Text.PlainText
    color: root.dim
    font.family: root.family
    font.pixelSize: Style.font.caption
  }

  component Meter: Item {
    property real value: 0
    property color barColor: root.accent
    width: parent.width
    height: Style.space(8)
    Rectangle {
      anchors.fill: parent
      radius: height / 2
      color: root.track
    }
    Rectangle {
      width: parent.width * Math.max(0, Math.min(1, parent.value))
      height: parent.height
      radius: height / 2
      color: parent.barColor
      Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: false
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(560))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) { if (t === "r") root.refresh() }

      Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: column
          width: scroll.width
          spacing: Style.space(14)

          Item {
            width: parent.width
            height: heading.implicitHeight

            Column {
              id: heading
              anchors.left: parent.left
              anchors.right: status.left
              spacing: Style.space(2)
              Text {
                textFormat: Text.PlainText
                text: "Copilot AI usage"
                color: root.fg
                font.family: root.family
                font.pixelSize: Style.font.title
                font.bold: true
              }
              Dim {
                text: root.usage ? (root.usage.org + " · " + root.monthName()).toUpperCase() : ""
                font.bold: true
                font.letterSpacing: 1.2
              }
            }

            Dim {
              id: status
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              font.pixelSize: Style.font.body
              text: root.loading ? "Refreshing…"
                : root.error ? root.error
                : root.usage ? "Resets in " + root.daysLeft() + (root.daysLeft() === 1 ? " day" : " days") : ""
            }
          }

          Row {
            width: parent.width
            spacing: Style.space(12)
            visible: !!root.usage

            Column {
              width: (parent.width - parent.spacing) / 2
              spacing: Style.space(6)
              Dim { text: "INCLUDED CREDITS"; font.bold: true; font.letterSpacing: 1.2 }
              Row {
                spacing: Style.space(6)
                Text {
                  textFormat: Text.PlainText
                  text: root.n(root.includedUsed)
                  color: root.fg
                  font.family: root.family
                  font.pixelSize: Style.font.display
                  font.bold: true
                }
                Dim {
                  anchors.baseline: parent.children[0].baseline
                  font.pixelSize: Style.font.body
                  text: "/ " + root.n(root.pool)
                }
              }
              Meter { value: root.pool > 0 ? root.includedUsed / root.pool : 0; barColor: root.includedColor }
              Dim { text: root.n(root.usage ? root.usage.credits : 0) + " credits used in total" }
            }

            Column {
              width: (parent.width - parent.spacing) / 2
              spacing: Style.space(6)
              Dim { text: "ADDITIONAL USAGE"; font.bold: true; font.letterSpacing: 1.2 }
              Text {
                textFormat: Text.PlainText
                text: root.usd(root.additional)
                color: root.fg
                font.family: root.family
                font.pixelSize: Style.font.display
                font.bold: true
              }
              Meter {
                visible: !!(root.usage && root.usage.budget)
                value: root.usage && root.usage.budget ? root.additional / root.usage.budget : 0
              }
              Dim {
                text: root.usage && root.usage.budget
                  ? Math.round(root.additional / root.usage.budget * 100) + "% of $" + root.usage.budget + " budget"
                  : "No budget set"
              }
            }
          }

          PanelSeparator { foreground: root.fg }

          Item {
            width: parent.width
            height: chartHead.implicitHeight
            visible: !!root.usage

            PanelSectionHeader {
              id: chartHead
              foreground: root.fg
              fontFamily: root.family
              text: "DAILY SPEND"
            }

            Row {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(12)
              Row {
                spacing: Style.space(4)
                anchors.verticalCenter: parent.verticalCenter
                Rectangle { width: Style.space(8); height: width; radius: 2; color: root.includedColor; anchors.verticalCenter: parent.verticalCenter }
                Dim { text: "Included" }
              }
              Row {
                spacing: Style.space(4)
                anchors.verticalCenter: parent.verticalCenter
                Rectangle { width: Style.space(8); height: width; radius: 2; color: root.accent; anchors.verticalCenter: parent.verticalCenter }
                Dim { text: "Additional" }
              }
            }
          }

          Item {
            id: chart
            width: parent.width
            height: Style.space(150)
            visible: !!root.usage

            readonly property var days: root.usage && root.usage.daily ? root.usage.daily : []
            readonly property int count: root.usage ? new Date(root.usage.year, root.usage.month, 0).getDate() : 30
            readonly property real maxValue: {
              var m = 1
              for (var i = 0; i < days.length; i++) m = Math.max(m, days[i].gross)
              return Math.ceil(m / 15) * 15
            }
            readonly property real axisWidth: Style.space(36)
            readonly property real plotHeight: height - Style.space(16)

            Repeater {
              model: 3
              Item {
                width: chart.width
                y: chart.plotHeight * (1 - (index + 1) / 3)
                Rectangle { x: chart.axisWidth; width: parent.width - chart.axisWidth; height: 1; color: root.track }
                Dim {
                  y: -implicitHeight / 2
                  text: "$" + Math.round(chart.maxValue * (index + 1) / 3)
                }
              }
            }

            Row {
              id: plot
              x: chart.axisWidth
              width: chart.width - chart.axisWidth
              height: chart.plotHeight
              spacing: Style.space(2)

              Repeater {
                model: chart.count
                Item {
                  id: slot
                  readonly property var entry: index < chart.days.length ? chart.days[index] : null
                  width: (plot.width - plot.spacing * (chart.count - 1)) / chart.count
                  height: plot.height

                  Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: parent.height
                    radius: 2
                    color: root.hoverDay === index + 1 ? Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08) : "transparent"
                  }
                  Rectangle {
                    id: addBar
                    anchors.bottom: parent.bottom
                    width: parent.width
                    radius: 2
                    color: root.accent
                    height: slot.entry ? plot.height * slot.entry.additional / chart.maxValue : 0
                    Behavior on height { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
                  }
                  Rectangle {
                    anchors.bottom: addBar.top
                    width: parent.width
                    radius: 2
                    color: root.includedColor
                    height: slot.entry ? plot.height * Math.max(0, slot.entry.gross - slot.entry.additional) / chart.maxValue : 0
                    Behavior on height { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
                  }
                  MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onEntered: root.hoverDay = index + 1
                    onExited: if (root.hoverDay === index + 1) root.hoverDay = -1
                  }
                }
              }
            }

            Dim {
              x: chart.axisWidth
              y: chart.height - implicitHeight
              text: "1"
            }
            Dim {
              anchors.right: parent.right
              y: chart.height - implicitHeight
              text: chart.count
            }
            Dim {
              anchors.horizontalCenter: parent.horizontalCenter
              y: chart.height - implicitHeight
              color: root.fg
              visible: root.hoverDay > 0 && root.hoverDay <= chart.days.length
              text: {
                if (root.hoverDay < 1 || root.hoverDay > chart.days.length) return ""
                var e = chart.days[root.hoverDay - 1]
                return Qt.locale("en_US").monthName(root.usage.month - 1, Locale.ShortFormat) + " " + root.hoverDay
                  + " · " + root.usd(e.gross) + " (" + root.usd(e.additional) + " additional)"
              }
            }
          }

          PanelSeparator { foreground: root.fg; visible: !!root.usage }

          PanelSectionHeader {
            visible: !!(root.usage && root.usage.users && root.usage.users.length > 0)
            foreground: root.fg
            fontFamily: root.family
            text: "BY USER"
          }

          Column {
            width: parent.width
            spacing: Style.space(8)
            visible: !!root.usage

            Repeater {
              model: root.usage && root.usage.users ? root.usage.users : []
              Column {
                width: parent.width
                spacing: Style.space(3)
                readonly property real topCredits: root.usage && root.usage.users && root.usage.users.length ? root.usage.users[0].credits : 0

                Item {
                  width: parent.width
                  height: nameText.implicitHeight
                  Text {
                    id: nameText
                    textFormat: Text.PlainText
                    text: modelData.login
                    color: root.fg
                    font.family: root.family
                    font.pixelSize: Style.font.body
                  }
                  Text {
                    textFormat: Text.PlainText
                    anchors.right: parent.right
                    color: root.dim
                    font.family: root.family
                    font.pixelSize: Style.font.body
                    text: root.n(modelData.credits) + " credits · " + root.usd(modelData.additional) + " extra"
                  }
                }
                Meter { value: parent.topCredits > 0 ? modelData.credits / parent.topCredits : 0 }
              }
            }
          }

          PanelSeparator { foreground: root.fg; visible: !!root.usage }

          PanelSectionHeader {
            visible: !!root.usage
            foreground: root.fg
            fontFamily: root.family
            text: "TOP MODELS"
          }

          Column {
            width: parent.width
            spacing: Style.space(4)
            visible: !!root.usage

            Repeater {
              model: root.usage && root.usage.models ? root.usage.models : []
              Item {
                width: parent.width
                height: modelName.implicitHeight
                Text {
                  id: modelName
                  textFormat: Text.PlainText
                  text: modelData.model
                  color: root.fg
                  font.family: root.family
                  font.pixelSize: Style.font.body
                }
                Text {
                  textFormat: Text.PlainText
                  anchors.right: parent.right
                  color: root.dim
                  font.family: root.family
                  font.pixelSize: Style.font.body
                  text: root.n(modelData.credits) + " credits"
                }
              }
            }
          }

          Dim {
            width: parent.width
            horizontalAlignment: Text.AlignRight
            text: "Press R to refresh · Esc to close"
          }
        }
      }
    }
  }
}
