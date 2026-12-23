import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

BarWidget {
  id: root
  moduleName: "yonathan.spotify"

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property color fg: bar ? bar.foreground : Commons.Color.foreground
  readonly property color bg: Commons.Color.background
  readonly property color accent: Commons.Color.accent
  readonly property color dim: Qt.darker(fg, 1.55)
  readonly property color urgentColor: bar ? bar.urgent : Commons.Color.urgent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property color hoverFill: bar ? Style.hoverFillFor(bar.foreground, accent) : "transparent"
  readonly property color selectedFill: bar ? Style.selectedFillFor(bar.foreground, accent) : "transparent"

  readonly property bool showTrackInBar: setting("showTrackInBar", true) === true
  readonly property int barMaxChars: {
    var v = parseInt(String(setting("barMaxChars", 28)), 10)
    return isFinite(v) ? Math.max(10, Math.min(60, v)) : 28
  }

  // Full app window state (minimizes cleanly to the bar widget when false)
  property bool windowOpen: false
  readonly property bool opened: windowOpen

  property string activeTab: "playlists" // "search" | "playlists" | "albums" | "devices" | "setup"
  property bool showCountdown: true
  property int listCursor: 0
  property bool cursorActive: false

  readonly property var currentItems: {
    if (!spotify.authenticated || activeTab === "setup") return []
    if (activeTab === "search") {
      var list = []
      for (var i = 0; i < spotify.searchTracks.length; i++) list.push(spotify.searchTracks[i])
      for (var j = 0; j < spotify.searchAlbums.length; j++) list.push(spotify.searchAlbums[j])
      for (var k = 0; k < spotify.searchPlaylists.length; k++) list.push(spotify.searchPlaylists[k])
      return list
    }
    if (activeTab === "playlists") {
      return spotify.drillKind === "playlist" ? spotify.drillTracks : spotify.playlists
    }
    if (activeTab === "albums") {
      return spotify.drillKind === "album" ? spotify.drillTracks : spotify.albums
    }
    if (activeTab === "songs") {
      return spotify.songs
    }
    if (activeTab === "podcasts") {
      return spotify.drillKind === "podcast" ? spotify.drillTracks : spotify.podcasts
    }
    if (activeTab === "devices") {
      return spotify.devices
    }
    return []
  }

  readonly property string barLabel: {
    if (!spotify.authenticated || !spotify.hasTrack || !showTrackInBar || root.vertical) return "󰓇"
    var glyph = spotify.playing ? "󰓇 " : "󰏤 "
    var title = Model.elideText(spotify.trackName, root.barMaxChars)
    return glyph + title
  }

  readonly property string barTooltip: {
    if (!spotify.hasTrack) return strings.t("spotify.tooltipIdle")
    var text = spotify.trackName + (spotify.trackArtist !== "" ? " — " + spotify.trackArtist : "")
    return Model.stripMarkup(text)
  }

  function open() {
    windowOpen = true
    listCursor = 0
    cursorActive = false
    spotify.refreshStatus()
    if (spotify.authenticated) {
      if (activeTab === "playlists") spotify.loadPlaylists(false)
      else if (activeTab === "albums") spotify.loadAlbums(false)
      else if (activeTab === "songs") spotify.loadSongs(false)
      else if (activeTab === "podcasts") spotify.loadPodcasts(false)
      else if (activeTab === "devices") spotify.refreshDevices()
    }
    Qt.callLater(function() { if (playerContent) playerContent.forceActiveFocus() })
  }

  function close() {
    windowOpen = false
  }

  function minimizeToBar() {
    windowOpen = false
  }

  function toggle() {
    if (windowOpen) minimizeToBar()
    else open()
  }

  function switchTab(tab) {
    if (activeTab !== tab) {
      spotify.closeDrill()
      activeTab = tab
      listCursor = 0
      cursorActive = false
    }
    if (tab === "playlists") spotify.loadPlaylists(false)
    else if (tab === "albums") spotify.loadAlbums(false)
    else if (tab === "songs") spotify.loadSongs(false)
    else if (tab === "podcasts") spotify.loadPodcasts(false)
    else if (tab === "devices") spotify.refreshDevices()
    else if (tab === "search") {
      Qt.callLater(function() {
        if (playerContent && playerContent.searchField) playerContent.searchField.forceActiveFocus()
      })
    }
  }

  function clampCursor() {
    var len = currentItems.length
    if (len <= 0) listCursor = 0
    else listCursor = Math.max(0, Math.min(listCursor, len - 1))
  }

  function moveListCursor(delta, listView) {
    var len = currentItems.length
    if (len <= 0) return
    cursorActive = true
    listCursor = Math.max(0, Math.min(len - 1, listCursor + delta))
    if (listView) listView.positionViewAtIndex(listCursor, ListView.Contain)
  }

  function activateItem(item) {
    if (!item) return
    if (activeTab === "devices") {
      if (item.source === "cast") spotify.wakeCastDevice(item)
      else if (item.id) spotify.transferToDevice(item.id)
      return
    }
    var kind = String(item.kind || "")
    if (kind === "track" || kind === "episode") {
      spotify.playUri(item.uri, spotify.drillUri)
    } else if (kind === "playlist") {
      spotify.openPlaylist(item)
      listCursor = 0
    } else if (kind === "album") {
      spotify.openAlbum(item)
      listCursor = 0
    } else if (kind === "show") {
      spotify.openPodcast(item)
      listCursor = 0
    }
  }

  function playSelectedContext() {
    if (spotify.drillUri !== "") {
      spotify.playUri(spotify.drillUri, "")
      return
    }
    clampCursor()
    if (currentItems.length === 0) return
    var item = currentItems[listCursor]
    if (item && item.uri) spotify.playUri(item.uri, "")
  }

  function activateCurrentItem() {
    if (!spotify.authenticated) {
      spotify.login()
      return
    }
    clampCursor()
    if (currentItems.length === 0) return
    activateItem(currentItems[listCursor])
  }

  function handleBackOrClose() {
    if (spotify.drillKind !== "") {
      spotify.closeDrill()
      listCursor = 0
      return
    }
    minimizeToBar()
  }

  onCurrentItemsChanged: clampCursor()

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Service {
    id: spotify
    settings: root.settings
    panelOpen: root.windowOpen
    devicesTabActive: root.activeTab === "devices"
  }

  ShellIpc {
    target: "yonathan.spotify"
    function open(): void { root.open() }
    function close(): void { root.minimizeToBar() }
    function show(): void { root.open() }
    function hide(): void { root.minimizeToBar() }
    function toggle(): void { root.toggle() }
    function playPause(): void { spotify.togglePlayPause() }
    function next(): void { spotify.nextTrack() }
    function prev(): void { spotify.prevTrack() }
    function cycleLoop(): void { spotify.cycleRepeat() }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barLabel
    active: spotify.playing || root.windowOpen
    tooltipText: root.barTooltip
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.MiddleButton) spotify.togglePlayPause()
      else if (mouseButton === Qt.RightButton) spotify.nextTrack()
      else root.toggle()
    }
  }

  FloatingWindow {
    id: appWindow
    title: "Spotify"
    color: root.bg
    visible: root.windowOpen
    implicitWidth: Style.space(860)
    implicitHeight: Style.space(580)
    minimumSize: Qt.size(Style.space(560), Style.space(420))

    onVisibleChanged: {
      if (!visible && root.windowOpen) root.windowOpen = false
    }

    PlayerContent {
      id: playerContent
      anchors.fill: parent
      host: root
      spotify: spotify
      strings: strings
    }
  }
}
