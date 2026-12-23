import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

Item {
  id: root

  property var settings: ({})
  property bool panelOpen: false
  property bool devicesTabActive: false

  readonly property string helperPath: Qt.resolvedUrl("spotify_ctl.py").toString().replace(/^file:\/\//, "")
  readonly property int pollIntervalSec: {
    var v = settings && settings.pollIntervalSec !== undefined ? parseInt(String(settings.pollIntervalSec), 10) : 5
    return isFinite(v) ? Math.max(2, Math.min(60, v)) : 5
  }

  // Auth & daemon state
  property bool authenticated: false
  property bool authInProgress: false
  property string customClientId: ""
  property bool daemonInstalled: false
  property bool daemonRunning: false
  property bool daemonAuthenticated: false
  property bool daemonAuthInProgress: false
  property string daemonDeviceName: ""

  // Playback state
  property bool playing: false
  property bool hasTrack: false
  property string trackId: ""
  property string trackUri: ""
  property string trackName: ""
  property string trackArtist: ""
  property string trackAlbum: ""
  property string trackArtPath: ""
  property int progressMs: 0
  property int durationMs: 0
  property string repeatState: "off"
  property bool shuffleState: false
  property int volumePercent: 100
  property string deviceId: ""
  property string deviceName: ""
  property string deviceType: ""

  // Library / Search / Devices state
  property var devices: []
  property string _devicesSig: "[]"
  property var searchTracks: []
  property var searchAlbums: []
  property var searchPlaylists: []
  property string lastSearchQuery: ""
  property bool searching: false

  property var playlists: []
  property bool playlistsLoaded: false
  property var albums: []
  property bool albumsLoaded: false
  property var songs: []
  property bool songsLoaded: false
  property var podcasts: []
  property bool podcastsLoaded: false

  property var drillTracks: []
  property string drillTitle: ""
  property string drillUri: ""
  property string drillKind: ""
  property bool loadingBrowse: false

  // Feedback
  property int rateLimitedSec: 0
  property string statusMessage: ""
  property string lastError: ""

  readonly property bool busy: statusProc.running || actionProc.running || browseProc.running || devicesProc.running || authProc.running

  function _clearErrorSoon() {
    errorClearTimer.restart()
  }

  function refreshStatus() {
    if (statusProc.running) return
    statusProc.command = ["python3", helperPath, "status"]
    statusProc.running = true
  }

  function refreshDevices() {
    if (!authenticated || devicesProc.running) return
    devicesProc.command = ["python3", helperPath, "devices"]
    devicesProc.running = true
  }

  function login() {
    if (authProc.running) return
    authInProgress = true
    lastError = ""
    statusMessage = ""
    authProc.command = ["python3", helperPath, "auth"]
    authProc.running = true
  }

  function logout() {
    _runAction(["logout"], function() {
      authenticated = false
      playing = false
      hasTrack = false
      trackName = ""
      trackArtist = ""
      trackAlbum = ""
      trackArtPath = ""
      deviceName = ""
      devices = []
      playlists = []
      playlistsLoaded = false
      albums = []
      albumsLoaded = false
      drillTracks = []
      drillTitle = ""
      drillUri = ""
    })
  }

  function setCustomClientId(clientId) {
    _runAction(["set-client-id", String(clientId || "").trim()], function(res) {
      if (res && res.ok) {
        customClientId = String(res.customClientId || "")
        statusMessage = "saved"
        _clearErrorSoon()
      }
    })
  }

  function daemonAction(action) {
    _runAction(["daemon", action], function(res) {
      if (res && res.daemon) _applyDaemon(res.daemon)
      delayedStatusTimer.restart()
    })
  }

  function saveSoloistKey(key) {
    var k = String(key || "").trim()
    if (k === "" || daemonAuthProc.running) return
    daemonAuthInProgress = true
    lastError = ""
    daemonAuthProc.command = ["python3", helperPath, "set-soloist-key", k]
    daemonAuthProc.running = true
  }

  function togglePlayPause() {
    if (!authenticated) return
    var nextPlaying = !playing
    playing = nextPlaying
    _runAction([nextPlaying ? "play" : "pause"], null)
  }

  function nextTrack() {
    if (!authenticated) return
    _runAction(["next"], null)
  }

  function prevTrack() {
    if (!authenticated) return
    _runAction(["prev"], null)
  }

  function cycleRepeat() {
    if (!authenticated) return
    var next = Model.nextRepeatState(repeatState)
    repeatState = next
    _runAction(["repeat", next], null)
  }

  function seekTo(ms) {
    if (!authenticated || !hasTrack || durationMs <= 0) return
    var clamped = Math.round(Model.clamp(ms, 0, durationMs))
    progressMs = clamped
    _runAction(["seek", String(clamped)], null)
  }

  function seekBy(deltaMs) {
    seekTo(progressMs + deltaMs)
  }

  function transferToDevice(id) {
    if (!authenticated || !id) return
    _runAction(["transfer", String(id)], function() {
      delayedDevicesTimer.restart()
    })
  }

  function wakeCastDevice(item) {
    if (!authenticated || !item || !item.castHost) return
    lastError = ""
    _runAction([
      "wake-cast",
      String(item.castHost || ""),
      String(item.castPort || 8009),
      String(item.castUuid || ""),
      String(item.castModel || ""),
      String(item.name || "")
    ], function() {
      delayedDevicesTimer.restart()
    })
  }

  function playUri(uri, contextUri) {
    if (!authenticated || !uri) return
    var args = ["play-uri", String(uri)]
    if (contextUri) args.push(String(contextUri))
    _runAction(args, null)
  }

  function search(query) {
    var q = String(query || "").trim()
    lastSearchQuery = q
    if (!authenticated || q === "") {
      searchTracks = []
      searchAlbums = []
      searchPlaylists = []
      searching = false
      return
    }
    searching = true
    _runBrowse("search", ["search", q])
  }

  function loadPlaylists(force) {
    if (!authenticated) return
    if (playlistsLoaded && !force) return
    loadingBrowse = true
    _runBrowse("playlists", ["playlists"])
  }

  function loadAlbums(force) {
    if (!authenticated) return
    if (albumsLoaded && !force) return
    loadingBrowse = true
    _runBrowse("albums", ["albums"])
  }

  function loadSongs(force) {
    if (!authenticated) return
    if (songsLoaded && !force) return
    loadingBrowse = true
    _runBrowse("songs", ["songs"])
  }

  function loadPodcasts(force) {
    if (!authenticated) return
    if (podcastsLoaded && !force) return
    loadingBrowse = true
    _runBrowse("podcasts", ["podcasts"])
  }

  function openPodcast(item) {
    if (!authenticated || !item || !item.id) return
    drillKind = "podcast"
    drillTitle = String(item.name || "")
    drillUri = String(item.uri || "")
    drillTracks = []
    loadingBrowse = true
    _runBrowse("podcast-episodes", ["podcast-episodes", String(item.id)])
  }

  function openPlaylist(item) {
    if (!authenticated || !item || !item.id) return
    drillKind = "playlist"
    drillTitle = String(item.name || "")
    drillUri = String(item.uri || "")
    drillTracks = []
    loadingBrowse = true
    _runBrowse("playlist-tracks", ["playlist-tracks", String(item.id)])
  }

  function openAlbum(item) {
    if (!authenticated || !item || !item.id) return
    drillKind = "album"
    drillTitle = String(item.name || "")
    drillUri = String(item.uri || "")
    drillTracks = []
    loadingBrowse = true
    _runBrowse("album-tracks", ["album-tracks", String(item.id)])
  }

  function closeDrill() {
    drillKind = ""
    drillTitle = ""
    drillUri = ""
    drillTracks = []
  }

  property var _actionCallback: null
  function _runAction(args, callback) {
    if (actionProc.running) actionProc.running = false
    _actionCallback = callback || null
    actionProc.command = ["python3", helperPath].concat(args)
    actionProc.running = true
  }

  property string _browseKind: ""
  function _runBrowse(kind, args) {
    if (browseProc.running) browseProc.running = false
    _browseKind = kind
    browseProc.command = ["python3", helperPath].concat(args)
    browseProc.running = true
  }

  function _applyDaemon(d) {
    if (!d) return
    daemonInstalled = d.installed === true
    daemonRunning = d.running === true
    daemonAuthenticated = d.authenticated === true
    daemonDeviceName = String(d.deviceName || "")
  }

  function _applyStatus(data) {
    if (!data) return
    var wasAuth = authenticated
    authenticated = data.authenticated === true
    if (!wasAuth && authenticated) {
      refreshDevices()
      if (!playlistsLoaded) loadPlaylists(false)
    }
    customClientId = String(data.customClientId || "")
    rateLimitedSec = Number(data.rateLimitedSec || 0)
    if (data.daemon) _applyDaemon(data.daemon)
    if (data.error) {
      lastError = String(data.error)
      _clearErrorSoon()
    } else if (!errorClearTimer.running) {
      lastError = ""
    }

    playing = data.playing === true
    hasTrack = data.hasTrack === true
    progressMs = Number(data.progressMs || 0)
    durationMs = Number(data.durationMs || 0)
    repeatState = String(data.repeatState || "off")
    shuffleState = data.shuffleState === true
    volumePercent = Number(data.volumePercent !== undefined ? data.volumePercent : 100)

    if (data.device) {
      deviceId = String(data.device.id || "")
      deviceName = String(data.device.name || "")
      deviceType = String(data.device.type || "")
    } else {
      deviceId = ""
      deviceName = ""
      deviceType = ""
    }

    if (data.track) {
      trackId = String(data.track.id || "")
      trackUri = String(data.track.uri || "")
      trackName = String(data.track.name || "")
      trackArtist = String(data.track.artist || "")
      trackAlbum = String(data.track.album || "")
      trackArtPath = String(data.track.artPath || "")
    } else {
      trackId = ""
      trackUri = ""
      trackName = ""
      trackArtist = ""
      trackAlbum = ""
      trackArtPath = ""
    }
  }

  // Local 1-second progress interpolation (zero API calls)
  Timer {
    id: progressTick
    interval: 1000
    repeat: true
    running: root.playing && root.hasTrack && root.durationMs > 0 && root.panelOpen
    onTriggered: {
      if (root.progressMs + 1000 < root.durationMs) {
        root.progressMs += 1000
      } else {
        root.progressMs = root.durationMs
        delayedStatusTimer.restart()
      }
    }
  }

  // Smart playback poll: active interval when panel is open or music is playing,
  // slower when idle, stopped when unauthenticated.
  Timer {
    id: pollTimer
    interval: (root.panelOpen || root.playing) ? root.pollIntervalSec * 1000 : 30000
    repeat: true
    running: root.authenticated && !root.authInProgress
    onTriggered: root.refreshStatus()
  }

  Timer {
    id: devicesPollTimer
    interval: 8000
    repeat: true
    running: root.authenticated && root.panelOpen && root.devicesTabActive && !root.authInProgress
    onTriggered: root.refreshDevices()
  }

  Timer {
    id: delayedStatusTimer
    interval: 600
    repeat: false
    onTriggered: root.refreshStatus()
  }

  Timer {
    id: delayedDevicesTimer
    interval: 700
    repeat: false
    onTriggered: {
      root.refreshDevices()
      root.refreshStatus()
    }
  }

  Timer {
    id: errorClearTimer
    interval: 8000
    repeat: false
    onTriggered: {
      root.lastError = ""
      root.statusMessage = ""
    }
  }

  Component.onCompleted: refreshStatus()

  Process {
    id: statusProc
    running: false
    stdout: StdioCollector { id: statusOut; waitForEnd: true }
    onExited: function() {
      try {
        var parsed = JSON.parse(String(statusOut.text || "{}"))
        root._applyStatus(parsed)
      } catch (e) {
      }
    }
  }

  Process {
    id: actionProc
    running: false
    stdout: StdioCollector { id: actionOut; waitForEnd: true }
    onExited: function() {
      var parsed = null
      try {
        parsed = JSON.parse(String(actionOut.text || "{}"))
      } catch (e) {
      }
      if (parsed && parsed.ok === false && parsed.error) {
        root.lastError = String(parsed.error)
        root._clearErrorSoon()
      }
      if (root._actionCallback) {
        var cb = root._actionCallback
        root._actionCallback = null
        cb(parsed)
      }
      delayedStatusTimer.restart()
    }
  }

  Process {
    id: browseProc
    running: false
    stdout: StdioCollector { id: browseOut; waitForEnd: true }
    onExited: function() {
      root.searching = false
      root.loadingBrowse = false
      var parsed = null
      try {
        parsed = JSON.parse(String(browseOut.text || "{}"))
      } catch (e) {
        return
      }
      if (!parsed) return
      if (parsed.ok === false && parsed.error) {
        root.lastError = String(parsed.error)
        root._clearErrorSoon()
      }
      if (root._browseKind === "search") {
        root.searchTracks = parsed.tracks || []
        root.searchAlbums = parsed.albums || []
        root.searchPlaylists = parsed.playlists || []
      } else if (root._browseKind === "playlists") {
        root.playlists = parsed.items || []
        root.playlistsLoaded = true
      } else if (root._browseKind === "albums") {
        root.albums = parsed.items || []
        root.albumsLoaded = true
      } else if (root._browseKind === "songs") {
        root.songs = parsed.items || []
        root.songsLoaded = true
      } else if (root._browseKind === "podcasts") {
        root.podcasts = parsed.items || []
        root.podcastsLoaded = true
      } else if (root._browseKind === "playlist-tracks" || root._browseKind === "album-tracks" || root._browseKind === "podcast-episodes") {
        root.drillTracks = parsed.items || []
      }
    }
  }

  Process {
    id: devicesProc
    running: false
    stdout: StdioCollector { id: devicesOut; waitForEnd: true }
    onExited: function() {
      try {
        var parsed = JSON.parse(String(devicesOut.text || "{}"))
        if (parsed.daemon) root._applyDaemon(parsed.daemon)
        if (parsed.devices) {
          var sig = JSON.stringify(parsed.devices)
          if (sig !== root._devicesSig) {
            root._devicesSig = sig
            root.devices = parsed.devices
          }
        }
        if (parsed.ok === false && parsed.error) {
          root.lastError = String(parsed.error)
          root._clearErrorSoon()
        }
      } catch (e) {
      }
    }
  }

  Process {
    id: authProc
    running: false
    stdout: StdioCollector { id: authOut; waitForEnd: true }
    onExited: function(exitCode) {
      root.authInProgress = false
      try {
        var parsed = JSON.parse(String(authOut.text || "{}"))
        if (parsed.ok && parsed.authenticated) {
          root.authenticated = true
          root.lastError = ""
          root.refreshStatus()
          root.refreshDevices()
          root.loadPlaylists(true)
          return
        }
        if (parsed.error) {
          root.lastError = String(parsed.error)
          root._clearErrorSoon()
        }
      } catch (e) {
        if (exitCode !== 0) {
          root.lastError = "Authentication failed"
          root._clearErrorSoon()
        }
      }
    }
  }

  Process {
    id: daemonAuthProc
    running: false
    stdout: StdioCollector { id: daemonAuthOut; waitForEnd: true }
    onExited: function() {
      root.daemonAuthInProgress = false
      try {
        var parsed = JSON.parse(String(daemonAuthOut.text || "{}"))
        if (parsed.daemon) root._applyDaemon(parsed.daemon)
        if (parsed.ok === false && parsed.error) {
          root.lastError = String(parsed.error)
          root._clearErrorSoon()
        }
      } catch (e) {
      }
      delayedDevicesTimer.restart()
    }
  }
}
