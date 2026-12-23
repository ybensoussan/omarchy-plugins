import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

// Date/time label for the bar, and the host for the calendar popup.
//
// Left click reveals the calendar — asking "what is the date?" is what a
// click on a clock means — right click walks the common label formats, and
// middle click opens the timezone picker.
BarWidget {
  id: root
  moduleName: "omarchy.clock"

  property date displayDate: clock.date

  // ---- Calendar integration. calendar-fetch.py (Outlook via Graph, Gmail
  //      via ICS) writes a flat event cache every 5 minutes; this widget
  //      only reads it, so network/credential code stays out of the shell.
  readonly property string pluginDir: Quickshell.env("HOME") + "/.config/omarchy/plugins/yonathan.clock"
  property int nowEpoch: Math.floor(Date.now() / 1000)
  readonly property var calendarCache: {
    try { return JSON.parse(calendarFile.text() || "{}") } catch (e) { return {} }
  }
  readonly property var calendarEvents: calendarCache.events || []
  readonly property var calendarErrors: calendarCache.errors || []
  readonly property var calendarByDay: Model.eventsByDay(calendarEvents)
  readonly property var upcomingMeeting: Model.nextMeeting(calendarEvents, nowEpoch)
  readonly property bool hasUpcomingMeeting: upcomingMeeting !== null
  readonly property int secsToMeeting: hasUpcomingMeeting ? upcomingMeeting.start - nowEpoch : 0
  // Within 15 minutes of starting (or already running, within the grace
  // window nextMeeting applies), the clock label makes way for it: a
  // meeting about to start is more useful than the time of day.
  readonly property bool meetingImminent: hasUpcomingMeeting && secsToMeeting <= 900

  function joinUpcomingMeeting() {
    if (hasUpcomingMeeting && upcomingMeeting.url) Qt.openUrlExternally(upcomingMeeting.url)
  }

  FileView {
    id: calendarFile
    path: Quickshell.env("HOME") + "/.cache/omarchy-calendar.json"
    watchChanges: true
    printErrors: false
    blockLoading: true
    onFileChanged: reload()
  }

  Process {
    id: calendarFetcher
    command: [root.pluginDir + "/.venv/bin/python", root.pluginDir + "/calendar-fetch.py"]
  }

  // Fetch on load and every 5 minutes; a second, cheaper timer just keeps
  // the countdown and the "is it imminent yet" check live between fetches.
  Timer { interval: 300000; running: true; repeat: true; triggeredOnStart: true; onTriggered: calendarFetcher.running = true }
  Timer {
    interval: 15000; running: true; repeat: true
    onTriggered: {
      root.nowEpoch = Math.floor(Date.now() / 1000)
      if (root.hasUpcomingMeeting && root.upcomingMeeting.end <= root.nowEpoch) calendarFetcher.running = true
    }
  }


  readonly property string configuredFormat: vertical
    ? setting("verticalFormat", "HH\n—\nmm")
    : setting("format", "dddd HH:mm")
  readonly property string configuredAltFormat: vertical
    ? setting("verticalFormatAlt", "dd\nMMM\n'W'ww\n''yy")
    : setting("formatAlt", "d MMMM 'W'ww yyyy")

  readonly property var formatRing: Model.clockFormatRing(configuredFormat, configuredAltFormat, Model.clockFormats(vertical))

  // What the bar shows is what shell.json stores, so a cycled format is the
  // format from then on rather than something that reverts on restart.
  readonly property string activeFormat: configuredFormat

  // A seconds label needs the clock to tick sixty times as often, and a
  // repaint a second is a price only the formats that print seconds pay.
  readonly property bool showsSeconds: Model.clockNeedsSeconds(activeFormat)
  readonly property string clockText: formatted(displayDate)
  // A meeting starting within 15 minutes bumps the clock text itself: what
  // is coming up next is more useful right now than the time of day. Only
  // in the horizontal label — the vertical bar has no room to spare.
  readonly property string meetingText: hasUpcomingMeeting
    ? (upcomingMeeting.url ? "󰊻 " : "󰃭 ") + Model.shortTitle(Model.sanitizeText(upcomingMeeting.title), 24) + " · " + Model.meetingCountdownText(secsToMeeting)
    : ""
  readonly property string displayText: (!vertical && meetingImminent) ? meetingText : clockText
  readonly property var verticalLines: displayText.split("\n")

  function refresh() {
    displayDate = new Date()
    if (panelLoader.item && panelLoader.item.refresh) panelLoader.item.refresh()
  }

  function cycleFormat() {
    var current = String(configuredFormat)
    var next = Model.nextClockFormat(formatRing, current)
    if (next === "" || next === current) return

    var entry = { id: root.moduleName }
    for (var key in root.settings) if (key !== "id") entry[key] = root.settings[key]
    entry[vertical ? "verticalFormat" : "format"] = next

    // Applied locally first so the label changes on the click itself; the
    // shell.json write comes back through the bar as the same value.
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  // Day and month names follow the Omarchy language, not the system locale,
  // which only catches up at the next login.
  readonly property var formatLocale: Qt.locale(I18n.formatLocale)

  // The ISO week goes in as a literal, so its digits are localized here the
  // way Qt localizes the rest of the format.
  function formatted(date) {
    var week = Model.isoWeekLiteral(date.getFullYear(), date.getMonth(), date.getDate())
    week = week.split("").map(function(digit) { return I18n.formatNumber(digit) }).join("")
    return date.toLocaleString(root.formatLocale, activeFormat.replace(/ww/g, week))
  }

  // ---- Calendar popup. Shape contract for shell.summon/hide/toggle
  //      routing: Bar.findPanelWidget requires open/close/opened on the
  //      bar-widget root.
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false

  function open() {
    if (panelLoader.item) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function togglePanel() {
    if (panelLoader.item) panelLoader.item.toggle()
  }

  function toggleWeekStart() {
    if (panelLoader.item) panelLoader.item.toggleWeekStart()
  }

  // The clock fills more slot than it paints a mark for, at both
  // orientations: horizontally it is a text label in a padded slot, so the
  // dot takes the label width; vertically it is a stack of icon-sized lines,
  // so the dot takes one line — the same mark every icon widget gets, rather
  // than a rule running the height of the whole stack.
  readonly property real openPanelIndicatorWidth: button.labelWidth
  readonly property real openPanelIndicatorHeight: Math.max(Style.space(10), Math.round(Style.bar.iconSlot * 0.55))

  // Forwarded so this widget can stand in for the panel as the bar's popout
  // identity: Bar.requestPopout prefers closeForPopoutSwitch over close, and
  // KeyboardPanel reads popoutSwitchClosing back off its owner.
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
    if ("calendarEvents" in target) target.calendarEvents = root.calendarEvents
    if ("calendarByDay" in target) target.calendarByDay = root.calendarByDay
    if ("calendarErrors" in target) target.calendarErrors = root.calendarErrors
  }

  onCalendarEventsChanged: injectPanel()
  onCalendarErrorsChanged: injectPanel()

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  WallClock {
    id: clock
    step: root.showsSeconds ? 1000 : 60000
    onDateChanged: root.displayDate = date
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  ShellIpc {
    target: "omarchy.clock"

    function refresh(): void { root.broadcast("refresh") }
    function cycleFormat(): void { root.cycleFormat() }
    function toggleWeekStart(): void { root.toggleWeekStart() }
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.togglePanel() }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.vertical ? "" : root.displayText
    labelVisible: !root.vertical
    hasVisualContent: root.vertical ? root.verticalLines.length > 0 : text !== ""
    fixedHeight: root.vertical ? root.verticalLines.length * Style.bar.iconSlot : -1
    horizontalMargin: 8.75
    verticalPadding: 8.75
    tooltipText: root.meetingImminent ? Model.sanitizeText(root.upcomingMeeting.title) : I18n.t("clock.toggleFormat")
    // The clock is text to read, not an icon to press, so a click never
    // shrinks it; the format it cycles to, or the panel it opens, is feedback.
    pressFeedbackButtons: Qt.NoButton

    onPressed: function(b) {
      if (b === Qt.RightButton) root.cycleFormat()
      else if (b === Qt.MiddleButton) { if (root.bar) root.bar.run("omarchy-menu-timezone") }
      else root.togglePanel()
    }

    Column {
      visible: root.vertical
      anchors.fill: parent

      Repeater {
        model: root.verticalLines

        OpticalGlyph {
          required property string modelData
          width: button.width
          height: Style.bar.iconSlot
          text: modelData
          fontFamily: button.fontFamily
          fontSize: modelData.length > 3
            ? button.fontSize * 0.9
            : button.fontSize
          color: button.foreground
        }
      }
    }
  }
}
