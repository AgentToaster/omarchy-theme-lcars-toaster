import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// A live LCARS frame. Three layer surfaces reserve the top, left and bottom
// edges like a bar does, so tiled windows sit inside the frame rather than
// under it. Shown only while an LCARS Toaster theme or alert is active.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string home: Quickshell.env("HOME")
  readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME") || ""
  property string computerName: ""
  property string themeName: ""
  property bool redAlertRequested: false
  property bool alertStateLoaded: false
  property bool alertStateInvalid: false
  property bool alertRecoveryStarted: false
  property bool awaitingAlertUnlock: false
  property bool alertLockObserved: false
  property bool alertLockPollFailed: false
  property bool alertThemeFailed: false
  property string alertError: ""
  property string alertThemeTarget: ""
  property string alertThemeAction: ""
  property var alertState: null
  readonly property string alertThemeName: "lcars-toaster-red-alert"
  readonly property bool redAlertTheme: themeName === alertThemeName
  readonly property bool redAlert: redAlertRequested || redAlertTheme
  readonly property bool active: themeName === "lcars-toaster" || redAlertTheme || redAlertRequested

  QtObject {
    id: popupShell

    function validPluginId(value) {
      return /^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$/.test(String(value || ""))
    }

    function validPayload(value) {
      var payload = String(value || "{}")
      if (payload.length > 16384) return ""
      try {
        JSON.parse(payload)
        return payload
      } catch (error) {
        console.warn("LCARS Toaster rejected invalid panel payload")
        return ""
      }
    }

    function summon(pluginId, payloadJson) {
      var id = String(pluginId || "")
      var payload = validPayload(payloadJson)
      if (!validPluginId(id) || payload === "") return false
      Quickshell.execDetached(["omarchy-shell", "shell", "summon", id, payload])
      return true
    }

    function hide(pluginId) {
      var id = String(pluginId || "")
      if (!validPluginId(id)) return false
      Quickshell.execDetached(["omarchy-shell", "shell", "hide", id])
      return true
    }

    function toggle(pluginId, payloadJson) {
      var id = String(pluginId || "")
      if (!validPluginId(id)) return false
      var payload = validPayload(payloadJson)
      if (payload === "") return false
      Quickshell.execDetached(["omarchy-shell", "shell", "toggle", id, payload])
      return true
    }

    function firstPartyServiceFor() { return null }
    function updateEntryInline() { return false }
  }

  QtObject {
    id: popupBar

    readonly property var shell: popupShell
    readonly property color foreground: Commons.Color.foreground
    readonly property color barForeground: Commons.Color.foreground
    readonly property color urgent: Commons.Color.urgent
    readonly property color accent: Commons.Color.accent
    readonly property string fontFamily: Style.font.family
    readonly property string position: "top"
    readonly property int barSize: root.rz
    property var activePopout: null
    property var clickTargets: []

    function barSizeFor() { return root.rz }
    function run(command) { Util.execDetached(String(command || "")) }
    function moduleWidgets() { return [] }
    function switchPanelFrom() { return false }
    function notePopoutCard() {}
    function popoutCardFor() { return null }

    function registerClickTarget(target) {
      if (!target || clickTargets.indexOf(target) !== -1) return
      var next = clickTargets.slice()
      next.push(target)
      clickTargets = next
    }

    function unregisterClickTarget(target) {
      var next = clickTargets.slice()
      var index = next.indexOf(target)
      if (index < 0) return
      next.splice(index, 1)
      clickTargets = next
    }

    function targetBelongsToWindow(target, window) {
      return !!target && !!window && !!target.QsWindow && target.QsWindow.window === window
    }

    function requestPopout(owner) {
      if (activePopout && activePopout !== owner && typeof activePopout.close === "function")
        activePopout.close()
      activePopout = owner
    }

    function releasePopout(owner) {
      if (activePopout === owner) activePopout = null
    }
  }

  // Palette
  readonly property color cO: redAlert ? "#ef233c" : "#ff9900"
  readonly property color cP: redAlert ? "#fff0f2" : "#ffcc99"
  readonly property color cL: redAlert ? "#ffffff" : "#cc99cc"
  readonly property color cV: redAlert ? "#ffd6dd" : "#9999ff"
  readonly property color cI: redAlert ? "#fff7f8" : "#99ccff"
  readonly property color cR: redAlert ? "#b20d24" : "#cc4444"
  readonly property color cY: redAlert ? "#fffdfd" : "#ffcc66"
  readonly property color cDim: redAlert ? "#30060d" : "#231a26"
  readonly property color cDimText: redAlert ? "#d98894" : "#7a5f80"
  readonly property var cycle: [cL, cP, cV, cI, cY]
  readonly property string face: "Antonio"

  // Geometry
  readonly property int lw: 150   // left column width
  readonly property int sh: 28    // strip height
  readonly property int ir: 16    // inner elbow radius
  readonly property int orad: 46  // outer elbow radius
  readonly property int gap: 6
  // Bands draw their elbows taller than the space they reserve, so tiled
  // windows run right up to the strips and tuck into the inner curve.
  readonly property int th: sh + ir
  readonly property int bh: sh + ir
  readonly property int rz: sh + 2       // reserved by the top/bottom bands
  readonly property int workspaceSlots: 10

  Process {
    id: computerNameProc
    command: ["hostname"]
    stdout: StdioCollector { id: computerNameOutput; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        console.warn("LCARS Toaster could not read the computer name")
        return
      }
      var name = String(computerNameOutput.text || "").trim()
      if (name.length === 0) {
        console.warn("LCARS Toaster received an empty computer name")
        return
      }
      root.computerName = name
    }
  }

  // ---- Theme gate ---------------------------------------------------------
  FileView {
    id: themeFile
    path: root.home + "/.local/state/omarchy/current/theme.name"
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      root.themeName = text().trim()
      root.reconcileAlertState()
    }
    onLoadFailed: root.themeName = ""
  }
  // theme-set may replace the file rather than write it; poll as a backstop.
  Timer { interval: 3000; running: true; repeat: true; onTriggered: themeFile.reload() }

  property var workspaceBlocks: ({})
  function readWorkspaceBlocks(text) {
    var next = {}
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      var block = parseInt(fields[0], 10)
      if (fields.length >= 3 && fields[1] !== "" && Number.isFinite(block) && block >= 0)
        next[fields[1]] = block
    }
    workspaceBlocks = next
  }
  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state") + "/omarchy/monitors/workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readWorkspaceBlocks(text())
    onLoadFailed: root.readWorkspaceBlocks("")
  }

  FileView {
    id: alertStateFile
    path: root.home + "/.local/state/omarchy/lcars-toaster-red-alert.json"
    blockLoading: true
    atomicWrites: true
    printErrors: true
    onLoaded: root.readAlertState(text())
    onLoadFailed: {
      root.alertStateLoaded = true
      root.alertStateInvalid = false
      root.alertState = null
      root.reconcileAlertState()
    }
  }

  Process {
    id: alertThemeProc
    command: ["omarchy", "theme", "set", root.alertThemeTarget]
    stdout: StdioCollector { id: alertThemeOutput; waitForEnd: true }
    onExited: function(exitCode) { root.finishAlertThemeChange(exitCode) }
  }
  Process {
    id: alertLockRequestProc
    command: ["omarchy", "system", "lock"]
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        root.awaitingAlertUnlock = false
        alertLockStatusTimer.stop()
        alertLockTimeout.stop()
        root.alertError = "LOCK REQUEST FAILED"
        console.warn("LCARS Toaster could not request the Omarchy lock screen")
      }
    }
  }
  Process {
    id: alertLockStatusProc
    command: ["omarchy-shell", "lock", "status"]
    stdout: StdioCollector { id: alertLockStatusOutput; waitForEnd: true }
    onExited: function(exitCode) {
      if (!root.awaitingAlertUnlock) return
      if (exitCode !== 0) {
        if (!root.alertLockPollFailed)
          console.warn("LCARS Toaster could not read lock status")
        root.alertLockPollFailed = true
        root.alertError = "CHECKING AUTHENTICATION"
        return
      }

      var raw = String(alertLockStatusOutput.text || "").trim()
      if (raw.length === 0 || raw.length > 8192) {
        root.alertLockPollFailed = true
        root.alertError = "CHECKING AUTHENTICATION"
        return
      }

      var status
      try {
        status = JSON.parse(raw)
      } catch (error) {
        if (!root.alertLockPollFailed)
          console.warn("LCARS Toaster could not parse lock status")
        root.alertLockPollFailed = true
        root.alertError = "CHECKING AUTHENTICATION"
        return
      }
      if (!status || typeof status.sessionLocked !== "boolean" || typeof status.secure !== "boolean") {
        root.alertLockPollFailed = true
        root.alertError = "CHECKING AUTHENTICATION"
        return
      }

      root.alertLockPollFailed = false
      if (status.sessionLocked || status.secure) {
        root.alertLockObserved = true
        alertLockTimeout.stop()
        return
      }
      if (root.alertLockObserved) root.authenticatedAlertExit()
    }
  }
  Timer {
    id: alertLockStatusTimer
    interval: 500
    repeat: true
    onTriggered: if (!alertLockStatusProc.running) alertLockStatusProc.running = true
  }
  Timer {
    id: alertLockTimeout
    interval: 15000
    repeat: false
    onTriggered: {
      if (root.awaitingAlertUnlock && !root.alertLockObserved) {
        root.awaitingAlertUnlock = false
        alertLockStatusTimer.stop()
        root.alertError = "LOCK SCREEN DID NOT START"
      }
    }
  }

  function validMonitorName(name) {
    return typeof name === "string" && /^[A-Za-z0-9._-]{1,64}$/.test(name)
  }
  function monitorExists(name) {
    var monitors = Hyprland.monitors.values
    for (var i = 0; i < monitors.length; i++)
      if (monitors[i].name === name) return true
    return false
  }
  function monitorBlock(name, activeId) {
    var block = root.workspaceBlocks[name]
    if (block !== undefined && Number.isFinite(block) && block >= 0) return block
    return activeId > 0 ? Math.floor((activeId - 1) / root.workspaceSlots) : 0
  }
  function workspaceExists(id) {
    var workspaces = Hyprland.workspaces.values
    for (var i = 0; i < workspaces.length; i++)
      if (Number(workspaces[i].id) === id) return true
    return false
  }
  function firstUnusedSlot(block) {
    for (var slot = 2; slot <= root.workspaceSlots; slot++)
      if (!root.workspaceExists(block * root.workspaceSlots + slot)) return slot
    return -1
  }
  function buildAlertState() {
    var monitors = Hyprland.monitors.values
    if (!monitors || monitors.length === 0 || monitors.length > 16) {
      alertError = "MONITOR LIST UNAVAILABLE"
      return null
    }

    var internalName = ""
    for (var i = 0; i < monitors.length; i++) {
      var name = String(monitors[i].name || "")
      if (/^(eDP|LVDS|DSI)(-|$)/i.test(name)) {
        internalName = name
        break
      }
    }
    if (!root.validMonitorName(internalName)) {
      alertError = "LAPTOP DISPLAY NOT FOUND"
      return null
    }

    var focusedName = Hyprland.focusedMonitor ? String(Hyprland.focusedMonitor.name || "") : internalName
    if (!root.validMonitorName(focusedName)) focusedName = internalName
    var displays = []
    for (var j = 0; j < monitors.length; j++) {
      var monitor = monitors[j]
      var monitorName = String(monitor.name || "")
      var activeId = monitor.activeWorkspace ? Number(monitor.activeWorkspace.id) : -1
      if (!root.validMonitorName(monitorName) || !Number.isFinite(activeId)
          || Math.floor(activeId) !== activeId || activeId <= 0) {
        alertError = "MONITOR WORKSPACE UNAVAILABLE"
        return null
      }

      var block = root.monitorBlock(monitorName, activeId)
      var slot = monitorName === internalName ? 1 : root.firstUnusedSlot(block)
      if (slot < 1) {
        alertError = "NO EMPTY EXTERNAL WORKSPACE"
        return null
      }
      displays.push({ name: monitorName, originalId: activeId, block: block, targetSlot: slot })
    }

    alertError = ""
    return {
      version: 1,
      phase: "entering",
      originalTheme: "lcars-toaster",
      internalMonitor: internalName,
      focusedMonitor: focusedName,
      displays: displays
    }
  }
  function persistAlertState() {
    if (!alertState) return false
    var text = JSON.stringify(alertState)
    if (text.length > 16384) {
      alertError = "WORKSPACE STATE TOO LARGE"
      console.warn("LCARS Toaster workspace state exceeds its size limit")
      return false
    }
    alertStateFile.setText(text + "\n")
    return true
  }
  function readAlertState(text) {
    alertStateLoaded = true
    alertStateInvalid = false
    var raw = String(text || "")
    if (raw.trim().length === 0) {
      alertState = null
      reconcileAlertState()
      return
    }
    if (raw.length > 16384) {
      alertStateInvalid = true
      alertError = "WORKSPACE STATE INVALID"
      console.warn("LCARS Toaster workspace state exceeds its size limit")
      reconcileAlertState()
      return
    }

    var parsed
    try {
      parsed = JSON.parse(raw)
    } catch (error) {
      alertStateInvalid = true
      alertError = "WORKSPACE STATE INVALID"
      console.warn("LCARS Toaster could not parse saved workspace state")
      reconcileAlertState()
      return
    }
    if (!parsed || parsed.version !== 1
        || (parsed.phase !== "entering" && parsed.phase !== "active" && parsed.phase !== "exiting")
        || parsed.originalTheme !== "lcars-toaster" || !Array.isArray(parsed.displays)
        || parsed.displays.length > 16) {
      alertStateInvalid = true
      alertError = "WORKSPACE STATE INVALID"
      console.warn("LCARS Toaster saved workspace state has an invalid shape")
      reconcileAlertState()
      return
    }

    var seen = []
    var displays = []
    for (var i = 0; i < parsed.displays.length; i++) {
      var display = parsed.displays[i]
      if (!display || !root.validMonitorName(display.name)
          || seen.indexOf(display.name) !== -1
          || typeof display.originalId !== "number" || !Number.isFinite(display.originalId)
          || Math.floor(display.originalId) !== display.originalId || display.originalId <= 0
          || typeof display.block !== "number" || !Number.isFinite(display.block)
          || Math.floor(display.block) !== display.block || display.block < 0
          || typeof display.targetSlot !== "number" || !Number.isFinite(display.targetSlot)
          || Math.floor(display.targetSlot) !== display.targetSlot
          || display.targetSlot < 1 || display.targetSlot > root.workspaceSlots) {
        alertStateInvalid = true
        alertError = "WORKSPACE STATE INVALID"
        console.warn("LCARS Toaster saved workspace state has an invalid display entry")
        reconcileAlertState()
        return
      }
      seen.push(display.name)
      displays.push({
        name: display.name,
        originalId: display.originalId,
        block: display.block,
        targetSlot: display.targetSlot
      })
    }

    var focusedName = typeof parsed.focusedMonitor === "string" && root.validMonitorName(parsed.focusedMonitor)
      ? parsed.focusedMonitor : ""
    var internalName = typeof parsed.internalMonitor === "string" && root.validMonitorName(parsed.internalMonitor)
      ? parsed.internalMonitor : ""
    alertState = {
      version: 1,
      phase: parsed.phase,
      originalTheme: "lcars-toaster",
      internalMonitor: internalName,
      focusedMonitor: focusedName,
      displays: displays
    }
    alertError = ""
    reconcileAlertState()
  }
  function startAlertThemeChange(name, action) {
    if (name !== "lcars-toaster" && name !== root.alertThemeName) return
    if (alertThemeProc.running) return
    alertThemeTarget = name
    alertThemeAction = action
    alertError = ""
    alertThemeFailed = false
    alertThemeProc.running = true
  }
  function focusMonitor(name) {
    if (!root.validMonitorName(name) || !root.monitorExists(name)) return
    Hyprland.dispatch("hl.dsp.focus({ monitor = " + JSON.stringify(name) + " })")
  }
  function applyAlertTargets() {
    if (!alertState || alertThemeProc.running) return
    for (var i = 0; i < alertState.displays.length; i++) {
      var display = alertState.displays[i]
      if (!root.monitorExists(display.name)) {
        console.warn("LCARS Toaster alert display is not connected: " + display.name)
        continue
      }
      Hyprland.dispatch("o.workspaces.focus(" + display.targetSlot + ", " + JSON.stringify(display.name) + ")")
    }
    root.focusMonitor(alertState.focusedMonitor)
    alertRecoveryStarted = true
    alertState.phase = "active"
    persistAlertState()
  }
  function restoreAlertWorkspaces(state) {
    if (!state || !Array.isArray(state.displays)) return
    for (var i = 0; i < state.displays.length; i++) {
      var display = state.displays[i]
      if (!root.monitorExists(display.name)) {
        console.warn("LCARS Toaster cannot restore a disconnected display: " + display.name)
        continue
      }
      root.focusMonitor(display.name)
      Hyprland.dispatch("hl.dsp.focus({ workspace = " + JSON.stringify(String(display.originalId)) + " })")
    }
    root.focusMonitor(state.focusedMonitor)
  }
  function clearAlertState() {
    alertStateFile.setText("")
    alertState = null
    alertStateLoaded = true
    alertStateInvalid = false
    alertRecoveryStarted = false
    redAlertRequested = false
    awaitingAlertUnlock = false
    alertLockObserved = false
    alertLockPollFailed = false
    alertThemeFailed = false
    alertError = ""
  }
  function completeAlertExit() {
    root.restoreAlertWorkspaces(alertState)
    root.clearAlertState()
  }
  function reconcileAlertState() {
    if (!alertStateLoaded || !themeName || alertThemeProc.running || alertThemeFailed) return

    if (!alertState) {
      if (!redAlertTheme) return
      redAlertRequested = true
      if (alertStateInvalid) return
      var freshState = root.buildAlertState()
      if (!freshState) {
        alertStateInvalid = true
        return
      }
      alertState = freshState
      persistAlertState()
      alertRecoveryStarted = false
      applyAlertTargets()
      return
    }

    redAlertRequested = true
    if (alertState.phase === "exiting") {
      if (themeName === alertState.originalTheme) root.completeAlertExit()
      else root.startAlertThemeChange(alertState.originalTheme, "exit")
      return
    }
    if (themeName !== alertThemeName) {
      root.startAlertThemeChange(alertThemeName, "enter")
      return
    }
    if (!alertRecoveryStarted) root.applyAlertTargets()
  }
  function startRedAlert() {
    if (redAlert || themeName !== "lcars-toaster" || alertThemeProc.running) return
    var nextState = root.buildAlertState()
    if (!nextState) {
      console.warn("LCARS Toaster could not prepare Red Alert: " + alertError)
      return
    }
    alertState = nextState
    alertStateLoaded = true
    alertStateInvalid = false
    alertRecoveryStarted = false
    redAlertRequested = true
    if (!persistAlertState()) {
      redAlertRequested = false
      return
    }
    root.startAlertThemeChange(alertThemeName, "enter")
  }
  function requestAlertExit() {
    if (!redAlert || awaitingAlertUnlock || alertThemeProc.running) return
    if (!alertState) {
      alertState = {
        version: 1,
        phase: "active",
        originalTheme: "lcars-toaster",
        internalMonitor: "",
        focusedMonitor: "",
        displays: []
      }
      alertStateLoaded = true
      persistAlertState()
    }
    alertError = "AUTHENTICATE TO EXIT"
    alertLockObserved = false
    alertLockPollFailed = false
    awaitingAlertUnlock = true
    alertLockStatusTimer.start()
    alertLockTimeout.start()
    alertLockRequestProc.running = true
  }
  function authenticatedAlertExit() {
    if (!awaitingAlertUnlock || !alertLockObserved) return
    alertLockStatusTimer.stop()
    alertLockTimeout.stop()
    awaitingAlertUnlock = false
    if (!alertState) return
    alertState.phase = "exiting"
    persistAlertState()
    alertThemeFailed = false
    root.reconcileAlertState()
  }
  function finishAlertThemeChange(exitCode) {
    var action = alertThemeAction
    alertThemeAction = ""
    if (exitCode !== 0) {
      alertThemeFailed = true
      alertError = "THEME CHANGE FAILED"
      console.warn("LCARS Toaster theme switch failed: " + action)
      return
    }
    alertThemeFailed = false
    if (action === "exit") {
      root.completeAlertExit()
    } else if (action === "enter") {
      alertRecoveryStarted = false
      root.applyAlertTargets()
    } else {
      root.reconcileAlertState()
    }
  }

  // ---- Actions ------------------------------------------------------------
  function beep(name) {
    Quickshell.execDetached([root.home + "/.local/bin/lcars-sounds", "play", name])
  }
  function launch(args) {
    root.beep("workspace")
    Quickshell.execDetached(args)
  }
  function focusWorkspace(id) {
    Hyprland.dispatch('hl.dsp.focus({ workspace = "' + id + '" })')
  }
  function focusWindow(addr) {
    var a = String(addr || "")
    if (a.indexOf("0x") !== 0) a = "0x" + a
    if (!/^0x[0-9a-f]+$/i.test(a)) return
    root.beep("workspace")
    Hyprland.dispatch('hl.dsp.focus({window = hl.get_window("address:' + a + '")})')
  }

  // ---- Live readouts ------------------------------------------------------
  property int cpu: 0
  property int mem: 0
  property real rx: 0
  property real tx: 0
  property int temp: 0
  property var prevCpu: null
  property var prevNet: null
  property double prevT: 0

  Process {
    id: statProc
    command: ["sh", "-c",
      "head -1 /proc/stat;" +
      "awk '/^MemTotal|^MemAvailable/{print $2}' /proc/meminfo;" +
      "sed 1,2d /proc/net/dev | tr ':' ' ' | awk '$1!=\"lo\"{r+=$2;t+=$10}END{print r+0, t+0}';" +
      "cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null || echo 0"]
    stdout: StdioCollector { onStreamFinished: root.parseStats(text) }
  }
  Timer {
    interval: 2000; repeat: true; triggeredOnStart: true
    running: root.active
    onTriggered: if (!statProc.running) statProc.running = true
  }

  function parseStats(t) {
    var l = String(t).trim().split("\n")
    if (l.length < 4) return
    var c = l[0].trim().split(/\s+/).slice(1).map(Number)
    var idle = c[3] + (c[4] || 0)
    var total = c.reduce(function(a, b) { return a + b }, 0)
    if (prevCpu) {
      var dt = total - prevCpu.total
      cpu = dt > 0 ? Math.max(0, Math.min(100, Math.round(100 * (1 - (idle - prevCpu.idle) / dt)))) : 0
    }
    prevCpu = { idle: idle, total: total }
    var mt = Number(l[1]), ma = Number(l[2])
    mem = mt > 0 ? Math.round(100 * (1 - ma / mt)) : 0
    var n = l[3].split(" ").map(Number)
    var now = Date.now()
    if (prevNet && now > prevT) {
      var s = (now - prevT) / 1000
      rx = Math.max(0, (n[0] - prevNet[0]) / s)
      tx = Math.max(0, (n[1] - prevNet[1]) / s)
    }
    prevNet = n; prevT = now
    temp = Math.round(Number(l[4] || 0) / 1000)
  }
  function rate(b) {
    if (b >= 1048576) return (b / 1048576).toFixed(1) + "M"
    if (b >= 1024) return Math.round(b / 1024) + "K"
    return Math.round(b) + "B"
  }

  property date now: new Date()
  Timer { interval: 1000; repeat: true; running: root.active; onTriggered: root.now = new Date() }
  readonly property string clock: Qt.formatTime(now, "HH:mm")
  readonly property string stardate: {
    var y = now.getFullYear()
    var a = new Date(y, 0, 1), b = new Date(y + 1, 0, 1)
    return ((y - 1946) * 1000 + (now - a) / (b - a) * 1000).toFixed(1)
  }

  readonly property string dateText: Qt.formatDate(now, "ddd d MMM").toUpperCase()

  // ---- Status (replaces the Omarchy bar) ----------------------------------
  property int volume: -1
  property bool muted: false
  property int battery: -1
  property string batteryState: ""
  property string netText: "…"
  property bool online: true
  property bool vpnConnected: false
  property bool coffeeOn: false
  property string vpnPluginId: ""
  property string copilotPluginId: ""

  Process {
    id: coffeeStatusProc
    command: ["omarchy", "toggle", "idle", "status"]
    stdout: StdioCollector { id: coffeeStatusOutput; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) {
        console.warn("LCARS Toaster could not read the Coffee status")
        return
      }

      var raw = String(coffeeStatusOutput.text || "").trim()
      if (raw.length === 0 || raw.length > 8192) {
        console.warn("LCARS Toaster received an invalid Coffee status")
        return
      }

      var status
      try {
        status = JSON.parse(raw)
      } catch (error) {
        console.warn("LCARS Toaster could not parse the Coffee status")
        return
      }
      if (!status || typeof status.enabled !== "boolean") {
        console.warn("LCARS Toaster received an invalid Coffee status")
        return
      }
      root.coffeeOn = status.enabled
    }
  }
  Process {
    id: coffeeToggleProc
    command: ["omarchy", "toggle", "idle"]
    onExited: function(exitCode) {
      if (exitCode !== 0) console.warn("LCARS Toaster could not toggle Coffee mode")
      root.refreshCoffeeStatus()
    }
  }
  FileView {
    path: root.home + "/.local/state/omarchy/indicators"
    watchChanges: true
    printErrors: false
    onFileChanged: root.refreshCoffeeStatus()
  }

  Process {
    id: sysProc
    command: ["sh", "-c",
      "wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || echo none;" +
      "b=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -1);" +
      "if [ -n \"$b\" ]; then cat $b/capacity $b/status; else echo -1; echo none; fi;" +
      "nmcli -t -f TYPE,STATE,CONNECTION dev 2>/dev/null | grep ':connected' | grep -v '^loopback' | head -1 || true"]
    stdout: StdioCollector { onStreamFinished: root.parseSys(text) }
  }
  Timer {
    id: sysTimer
    interval: 3000; repeat: true; triggeredOnStart: true
    running: root.active
    onTriggered: if (!sysProc.running) sysProc.running = true
  }
  Process {
    id: vpnStatusProc
    command: ["wg", "show", "interfaces"]
    stdout: StdioCollector { id: vpnStatusOutput; waitForEnd: true }
    onExited: function(exitCode) {
      root.vpnConnected = exitCode === 0 && String(vpnStatusOutput.text || "").trim().length > 0
    }
  }
  Timer {
    interval: 5000; repeat: true; triggeredOnStart: true
    running: root.active
    onTriggered: if (!vpnStatusProc.running) vpnStatusProc.running = true
  }
  Process {
    id: pluginCatalogProc
    command: ["omarchy", "plugin", "list", "--json"]
    stdout: StdioCollector { id: pluginCatalogOutput; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) return
      var raw = String(pluginCatalogOutput.text || "").trim()
      if (raw.length === 0 || raw.length > 200000) return

      var plugins
      try {
        plugins = JSON.parse(raw)
      } catch (error) {
        console.warn("LCARS Toaster could not read the shell plugin list")
        return
      }
      if (!Array.isArray(plugins) || plugins.length > 512) return

      for (var i = 0; i < plugins.length; i++) {
        var plugin = plugins[i]
        if (!plugin || typeof plugin.id !== "string" || typeof plugin.name !== "string") continue
        if (!/^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$/.test(plugin.id)) continue
        if (plugin.name === "WireGuard") root.vpnPluginId = plugin.id
        if (plugin.name === "GitHub Copilot") root.copilotPluginId = plugin.id
      }
    }
  }
  Component.onCompleted: {
    pluginCatalogProc.running = true
    computerNameProc.running = true
    root.refreshCoffeeStatus()
    root.reconcileAlertState()
  }
  function refreshSys() { if (!sysProc.running) sysProc.running = true }
  function refreshCoffeeStatus() {
    if (!coffeeStatusProc.running) coffeeStatusProc.running = true
  }
  function toggleCoffee() {
    if (!coffeeToggleProc.running) coffeeToggleProc.running = true
  }
  function togglePanel(pluginId) {
    if (!/^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$/.test(pluginId || "")) return
    Quickshell.execDetached(["omarchy-shell", "shell", "toggle", pluginId])
  }
  function toggleAnchoredPanel(loader, pluginId) {
    if (!loader) {
      console.warn("LCARS Toaster has no loader for the " + pluginId + " panel")
      root.togglePanel(pluginId)
      return
    }
    if (loader.item && typeof loader.item.toggle === "function") loader.item.toggle()
    else if (loader.status === Loader.Error) {
      console.warn("LCARS Toaster is falling back to the stock " + pluginId + " panel")
      root.togglePanel(pluginId)
    }
    else if (loader && "pendingOpen" in loader) {
      loader.pendingOpen = !loader.pendingOpen
      loader.active = true
    }
    else {
      console.warn("LCARS Toaster could not load its anchored " + pluginId + " panel")
      root.togglePanel(pluginId)
    }
  }

  function parseSys(t) {
    var l = String(t).split("\n")
    var m = /Volume:\s*([\d.]+)/.exec(l[0] || "")
    volume = m ? Math.round(Number(m[1]) * 100) : -1
    muted = /MUTED/.test(l[0] || "")
    battery = Number(l[1])
    batteryState = String(l[2] || "").trim()
    var n = String(l[3] || "").trim()
    if (!n) { online = false; netText = "OFFLINE"; return }
    online = true
    var parts = n.split(":")
    var type = parts[0] === "wifi" ? "WIFI" : parts[0] === "ethernet" ? "WIRED" : parts[0].toUpperCase()
    var name = parts.slice(2).join(":")
    netText = type === "WIFI" && name ? "WIFI " + name.toUpperCase().slice(0, 14) : type
  }

  function setVolume(delta) {
    Quickshell.execDetached(["wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", (Math.abs(delta) + "%" + (delta > 0 ? "+" : "-"))])
    volTimer.restart()
  }
  Timer { id: volTimer; interval: 120; onTriggered: root.refreshSys() }

  function menu(name) {
    root.beep("workspace")
    Quickshell.execDetached(["omarchy-menu", "toggle", name])
  }

  // ---- Reusable pieces ----------------------------------------------------
  component Label: Text {
    textFormat: Text.PlainText
    font.family: root.face
    font.weight: Font.DemiBold
    font.pixelSize: 15
    font.letterSpacing: 0.5
    color: "black"
    elide: Text.ElideRight
  }

  // A colored LCARS button: black label in the lower right, lightens on hover.
  component Block: Rectangle {
    id: blk
    property color base: root.cP
    property string label: ""
    property string sub: ""
    property bool dim: false
    property bool clickable: true
    signal clicked()
    signal rightClicked()
    signal scrolled(int delta)
    function triggerPress(button) {
      if (!clickable) return
      if (button === Qt.RightButton) rightClicked()
      else clicked()
    }
    Component.onCompleted: if (clickable) root.popupBar.registerClickTarget(blk)
    Component.onDestruction: if (clickable) root.popupBar.unregisterClickTarget(blk)
    color: dim ? root.cDim : (area.containsMouse && clickable ? Qt.lighter(base, 1.18) : base)
    Behavior on color { ColorAnimation { duration: Style.duration(160) } }
    Label {
      anchors { right: parent.right; bottom: parent.bottom; rightMargin: 8; bottomMargin: 3 }
      width: Math.min(implicitWidth, parent.width - 12)
      horizontalAlignment: Text.AlignRight
      text: blk.label
      color: blk.dim ? root.cDimText : "black"
    }
    Label {
      visible: blk.sub !== "" && blk.height > 34
      anchors { left: parent.left; top: parent.top; leftMargin: 8; topMargin: 4 }
      width: parent.width - 16
      font.pixelSize: 12
      font.weight: Font.Medium
      text: blk.sub
      color: blk.dim ? root.cDimText : "black"
      opacity: 0.75
    }
    MouseArea {
      id: area
      anchors.fill: parent
      hoverEnabled: true
      enabled: blk.clickable
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: blk.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: function(mouse) { if (mouse.button === Qt.RightButton) blk.rightClicked(); else blk.clicked() }
      onWheel: function(wheel) { blk.scrolled(wheel.angleDelta.y > 0 ? 1 : -1) }
    }
  }

  // A readout: label left, value right, a fill that tracks the value.
  component Gauge: Rectangle {
    id: g
    property string label: ""
    property string value: ""
    property real level: 0      // 0..1
    property color base: root.cV
    readonly property color tone: level > 0.85 ? root.cR : base
    color: Qt.darker(tone, 2.6)
    Rectangle {
      anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
      width: Math.max(54, parent.width * Math.min(1, g.level))
      color: g.tone
      Behavior on width { NumberAnimation { duration: Style.duration(600); easing.type: Easing.OutCubic } }
      Behavior on color { ColorAnimation { duration: Style.duration(300) } }
    }
    Label { anchors { left: parent.left; verticalCenter: parent.verticalCenter; leftMargin: 8 } text: g.label }
    Label {
      anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: 8 }
      text: g.value
      color: g.level > 0.82 ? "black" : g.tone
    }
  }

  // ---- One frame per screen ----------------------------------------------
  Variants {
    model: root.active ? Quickshell.screens : []

    delegate: Component {
      Scope {
        id: scr
        required property var modelData
        readonly property var monitor: Hyprland.monitorFor(modelData)
        readonly property int wsId: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1

        function blockOf(id) {
          return Math.floor((id - 1) / root.workspaceSlots)
        }
        readonly property int workspaceBlock: {
          var block = root.workspaceBlocks[scr.monitor ? scr.monitor.name : ""]
          if (block !== undefined) return block
          return scr.wsId > 0 ? scr.blockOf(scr.wsId) : 0
        }

        // Windows on this screen's workspace, left to right, top to bottom.
        readonly property var wins: {
          var out = []
          var tl = Hyprland.toplevels.values
          for (var i = 0; i < tl.length; i++) {
            var t = tl[i]
            if (!t.workspace || t.workspace.id !== scr.wsId) continue
            out.push(t)
          }
          out.sort(function(a, b) {
            var pa = a.lastIpcObject && a.lastIpcObject.at ? a.lastIpcObject.at : [0, 0]
            var pb = b.lastIpcObject && b.lastIpcObject.at ? b.lastIpcObject.at : [0, 0]
            return pa[0] - pb[0] || pa[1] - pb[1]
          })
          return out
        }

        // Show this monitor's workspaces, plus any that have moved onto it.
        readonly property var wsIds: {
          if (root.redAlert) return scr.wsId > 0 ? [scr.wsId] : []
          var base = scr.workspaceBlock * root.workspaceSlots
          var ids = [base + 1, base + 2, base + 3, base + 4, base + 5]
          var guests = []
          var ws = Hyprland.workspaces.values
          for (var i = 0; i < ws.length; i++) {
            var id = ws[i].id
            if (id <= 0) continue
            if (scr.blockOf(id) === scr.workspaceBlock) {
              if (ids.indexOf(id) === -1) ids.push(id)
            } else if (ws[i].monitor && scr.monitor && ws[i].monitor.name === scr.monitor.name) {
              guests.push(id)
            }
          }
          ids.sort(function(a, b) { return a - b })
          guests.sort(function(a, b) { return a - b })
          return ids.concat(guests)
        }

        function wsInfo(id) {
          var tl = Hyprland.toplevels.values
          var classes = []
          for (var i = 0; i < tl.length; i++) {
            var t = tl[i]
            if (!t.workspace || t.workspace.id !== id) continue
            var c = t.lastIpcObject && t.lastIpcObject.class ? String(t.lastIpcObject.class) : ""
            c = c.replace(/^.*\./, "").replace(/-/g, " ").toUpperCase()
            if (c && classes.indexOf(c) === -1) classes.push(c)
          }
          return classes
        }

        function winLabel(t) {
          var c = t.lastIpcObject && t.lastIpcObject.class ? String(t.lastIpcObject.class) : ""
          c = c.replace(/^.*\./, "").replace(/-/g, " ").toUpperCase()
          var title = String(t.title || "").replace(/\s+/g, " ").trim()
          if (title.length > 48) title = title.slice(0, 47) + "…"
          return c ? (title ? c + "  ·  " + title.toUpperCase() : c) : title.toUpperCase()
        }

        // ---------------- TOP BAND ----------------
        PanelWindow {
          id: topBand
          screen: scr.modelData
          WlrLayershell.layer: WlrLayer.Top
          WlrLayershell.namespace: "lcars-frame-top"
          anchors { top: true; left: true; right: true }
          implicitHeight: root.th
          exclusiveZone: root.rz
          color: "transparent"
          mask: Region {
            Region { item: topElbow }
            Region { item: topStrip }
            Region { item: topCorner }
          }

          Item { id: topStrip; x: 0; y: 0; width: parent.width; height: root.sh }

          // Elbow
          Rectangle {
            id: topElbow
            x: 0; y: 0; width: root.lw; height: root.th; topLeftRadius: root.orad
            color: elbowArea.containsMouse ? Qt.lighter(root.cO, 1.12) : root.cO
            MouseArea { id: elbowArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.menu("root") }
          }
          Rectangle { x: root.lw; y: 0; width: 70; height: root.sh; color: root.cO }
          Canvas {
            id: topCorner
            x: root.lw; y: root.sh; width: root.ir; height: root.ir
            onPaint: {
              var c = getContext("2d"); c.reset(); c.fillStyle = root.cO
              c.beginPath(); c.moveTo(0, 0); c.lineTo(width, 0)
              c.arc(width, height, width, -Math.PI / 2, Math.PI, true)
              c.closePath(); c.fill()
            }
          }
          Label {
            x: 30; width: root.lw - 40; y: 1
            horizontalAlignment: Text.AlignRight
            text: root.userName.toUpperCase()
          }
          Label {
            x: 30; width: root.lw - 40; y: 19
            horizontalAlignment: Text.AlignRight
            text: root.computerName.toUpperCase()
          }
          // Heartbeat: a small light that breathes so the frame reads as live.
          Rectangle {
            x: 14; y: root.sh - 16; width: 10; height: 10; radius: 5; color: "black"
            SequentialAnimation on opacity {
              loops: Animation.Infinite
              running: root.active
              NumberAnimation { from: 0.9; to: 0.15; duration: 1400; easing.type: Easing.InOutSine }
              NumberAnimation { from: 0.15; to: 0.9; duration: 1400; easing.type: Easing.InOutSine }
            }
          }

          RowLayout {
            x: root.lw + 70 + root.gap
            width: parent.width - x
            height: root.sh
            spacing: root.gap

            Repeater {
              model: root.redAlert ? [] : scr.wins
              delegate: Block {
                required property var modelData
                required property int index
                Layout.preferredHeight: root.sh
                Layout.preferredWidth: Math.max(110, Math.min(300, labelProbe.implicitWidth + 28))
                Layout.maximumWidth: 300
                base: modelData === Hyprland.activeToplevel ? root.cO
                  : modelData.urgent ? root.cR
                  : root.cycle[index % root.cycle.length]
                label: scr.winLabel(modelData)
                onClicked: root.focusWindow(modelData.address)
                Label { id: labelProbe; visible: false; text: scr.winLabel(modelData) }
              }
            }
            // Empty workspace placeholder
            Block {
              visible: !root.redAlert && scr.wins.length === 0
              Layout.preferredHeight: root.sh
              Layout.preferredWidth: 160
              dim: true
              clickable: false
              label: "NO ACTIVE PROCESSES"
            }
            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: root.sh; color: root.cL; opacity: 0.85 }

            // Status: what the Omarchy bar used to show.
            Block {
              id: dateBlock
              Layout.preferredHeight: root.sh; Layout.preferredWidth: 104
              base: root.cP
              label: root.dateText
              onClicked: root.toggleAnchoredPanel(datePanel, "omarchy.clock")

              Loader {
                id: datePanel
                property bool pendingOpen: false
                property string fallbackPluginId: "omarchy.clock"
                active: false
                anchors.fill: parent
                z: -1
                source: Qt.resolvedUrl("panels/clock/Panel.qml")
                onLoaded: {
                  if (!item) return
                  item.bar = popupBar
                  item.anchorItem = dateBlock
                  if (pendingOpen) {
                    pendingOpen = false
                    item.open()
                  }
                }
                onStatusChanged: {
                  if (status !== Loader.Error) return
                  console.warn("LCARS Toaster could not load the anchored calendar:", errorString())
                  if (pendingOpen) {
                    pendingOpen = false
                    root.togglePanel(fallbackPluginId)
                  }
                }
              }
            }
            Block {
              id: networkBlock
              Layout.preferredHeight: root.sh; Layout.preferredWidth: Math.max(90, netProbe.implicitWidth + 24)
              base: root.online ? root.cI : root.cR
              label: root.netText
              onClicked: root.toggleAnchoredPanel(networkPanel, "omarchy.network")
              Label { id: netProbe; visible: false; text: root.netText }

              Loader {
                id: networkPanel
                property bool pendingOpen: false
                property string fallbackPluginId: "omarchy.network"
                active: false
                anchors.fill: parent
                z: -1
                source: Qt.resolvedUrl("panels/network/Panel.qml")
                onLoaded: {
                  if (!item) return
                  item.bar = popupBar
                  item.lcarsAnchorItem = networkBlock
                  if (pendingOpen) {
                    pendingOpen = false
                    item.open()
                  }
                }
                onStatusChanged: {
                  if (status !== Loader.Error) return
                  console.warn("LCARS Toaster could not load the anchored network panel:", errorString())
                  if (pendingOpen) {
                    pendingOpen = false
                    root.togglePanel(fallbackPluginId)
                  }
                }
              }
            }
            Block {
              id: vpnBlock
              Layout.preferredHeight: root.sh; Layout.preferredWidth: 76
              base: root.vpnConnected ? root.cI : root.cR
              label: "VPN"
              onClicked: root.togglePanel(root.vpnPluginId)
            }
            Block {
              id: audioBlock
              Layout.preferredHeight: root.sh; Layout.preferredWidth: 90
              base: root.muted ? root.cR : root.cV
              label: root.volume < 0 ? "NO AUDIO" : root.muted ? "MUTED" : "VOL " + root.volume
              onClicked: root.toggleAnchoredPanel(audioPanel, "omarchy.audio")
              onScrolled: function(delta) { root.setVolume(delta * 5) }

              Loader {
                id: audioPanel
                property bool pendingOpen: false
                property string fallbackPluginId: "omarchy.audio"
                active: false
                anchors.fill: parent
                z: -1
                source: Qt.resolvedUrl("panels/audio/Panel.qml")
                onLoaded: {
                  if (!item) return
                  item.bar = popupBar
                  item.lcarsAnchorItem = audioBlock
                  if (pendingOpen) {
                    pendingOpen = false
                    item.open()
                  }
                }
                onStatusChanged: {
                  if (status !== Loader.Error) return
                  console.warn("LCARS Toaster could not load the anchored audio panel:", errorString())
                  if (pendingOpen) {
                    pendingOpen = false
                    root.togglePanel(fallbackPluginId)
                  }
                }
              }
            }
            Block {
              id: batteryBlock
              visible: root.battery >= 0
              Layout.preferredHeight: root.sh; Layout.preferredWidth: 90
              base: root.battery <= 15 && root.batteryState !== "Charging" ? root.cR : root.cY
              label: (root.batteryState === "Charging" ? "CHG " : "BAT ") + root.battery + "%"
              onClicked: root.toggleAnchoredPanel(batteryPanel, "omarchy.power")

              Loader {
                id: batteryPanel
                property bool pendingOpen: false
                property string fallbackPluginId: "omarchy.power"
                active: false
                anchors.fill: parent
                z: -1
                source: Qt.resolvedUrl("panels/power/Panel.qml")
                onLoaded: {
                  if (!item) return
                  item.bar = popupBar
                  item.lcarsAnchorItem = batteryBlock
                  if (pendingOpen) {
                    pendingOpen = false
                    item.open()
                  }
                }
                onStatusChanged: {
                  if (status !== Loader.Error) return
                  console.warn("LCARS Toaster could not load the anchored power panel:", errorString())
                  if (pendingOpen) {
                    pendingOpen = false
                    root.togglePanel(fallbackPluginId)
                  }
                }
              }
            }
            Block {
              Layout.preferredHeight: root.sh; Layout.preferredWidth: 70
              base: root.cO
              label: "MENU"
              onClicked: root.menu("root")
            }
            Block {
              Layout.preferredHeight: root.sh; Layout.preferredWidth: 76
              base: root.cR
              label: "POWER"
              onClicked: root.menu("system")
            }
            Text {
              textFormat: Text.PlainText
              Layout.preferredHeight: root.sh
              verticalAlignment: Text.AlignVCenter
              font.family: root.face; font.weight: Font.Bold; font.pixelSize: 30; font.letterSpacing: 1
              color: root.cO
              text: "LCARS"
              Layout.leftMargin: 4; Layout.rightMargin: 4
            }
            Rectangle {
              Layout.preferredHeight: root.sh; Layout.preferredWidth: root.sh
              color: root.cO
              topRightRadius: root.sh / 2; bottomRightRadius: root.sh / 2
              Layout.rightMargin: 10
            }
          }
        }

        PanelWindow {
          id: redAlertCover
          visible: root.redAlert
          screen: scr.modelData
          WlrLayershell.layer: WlrLayer.Top
          WlrLayershell.namespace: "lcars-red-alert-cover"
          WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
          anchors { top: true; right: true; bottom: true; left: true }
          exclusionMode: ExclusionMode.Ignore
          exclusiveZone: 0
          color: "transparent"
          mask: Region { Region { item: alertCurtain } }

          Rectangle {
            id: alertCurtain
            x: root.lw
            y: root.th
            width: Math.max(0, parent.width - root.lw)
            height: Math.max(0, parent.height - root.th - root.bh)
            color: "#5b0713"

            MouseArea {
              anchors.fill: parent
              acceptedButtons: Qt.AllButtons
              onPressed: function(mouse) { mouse.accepted = true }
              onClicked: function(mouse) { mouse.accepted = true }
              onWheel: function(wheel) { wheel.accepted = true }
            }

            Column {
              anchors.centerIn: parent
              width: parent.width
              spacing: 20

              Image {
                anchors.horizontalCenter: parent.horizontalCenter
                width: alertCurtain.width * 0.72
                height: alertCurtain.height * 0.72
                source: Qt.resolvedUrl("graphics/red-alert.svg")
                sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
              }

              Text {
                width: parent.width * 0.9
                anchors.horizontalCenter: parent.horizontalCenter
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: root.awaitingAlertUnlock ? "AUTHENTICATE TO RESTORE NORMAL OPERATIONS"
                  : root.alertError !== "" ? root.alertError
                  : "ALL STATIONS STANDBY"
                color: "#fff0f2"
                font.family: root.face
                font.pixelSize: 15
                font.bold: true
                font.letterSpacing: 0.8
              }
            }
          }
        }

        // ---------------- BOTTOM BAND ----------------
        PanelWindow {
          id: bottomBand
          screen: scr.modelData
          WlrLayershell.layer: WlrLayer.Top
          WlrLayershell.namespace: "lcars-frame-bottom"
          anchors { bottom: true; left: true; right: true }
          implicitHeight: root.bh
          exclusiveZone: root.rz
          color: "transparent"
          mask: Region {
            Region { item: botElbow }
            Region { item: botStrip }
            Region { item: botCorner }
          }

          Item { id: botStrip; x: 0; y: root.bh - root.sh; width: parent.width; height: root.sh }
          Rectangle { id: botElbow; x: 0; y: 0; width: root.lw; height: root.bh; color: root.cL; bottomLeftRadius: root.orad }
          Rectangle { x: root.lw; y: root.bh - root.sh; width: 70; height: root.sh; color: root.cL }
          Canvas {
            id: botCorner
            x: root.lw; y: root.bh - root.sh - root.ir; width: root.ir; height: root.ir
            onPaint: {
              var c = getContext("2d"); c.reset(); c.fillStyle = root.cL
              c.beginPath(); c.moveTo(0, height); c.lineTo(width, height)
              c.arc(width, 0, width, Math.PI / 2, Math.PI, false)
              c.closePath(); c.fill()
            }
          }
          Label {
            x: 10; width: root.lw - 20; y: root.bh - root.sh + 6
            horizontalAlignment: Text.AlignRight
            text: "SD " + root.stardate
          }

          RowLayout {
            x: root.lw + 70 + root.gap
            y: root.bh - root.sh
            width: parent.width - x
            height: root.sh
            spacing: root.gap

            Block { Layout.preferredWidth: 110; Layout.preferredHeight: root.sh; base: root.cO; label: "TERMINAL"; onClicked: root.launch(["omarchy", "launch", "terminal"]) }
            Block { Layout.preferredWidth: 110; Layout.preferredHeight: root.sh; base: root.cP; label: "BROWSER"; onClicked: root.launch(["omarchy", "launch", "browser"]) }
            Block { Layout.preferredWidth: 90; Layout.preferredHeight: root.sh; base: root.cV; label: "FILES"; onClicked: root.launch(["omarchy", "launch", "files"]) }
            Block { Layout.preferredWidth: 90; Layout.preferredHeight: root.sh; base: root.cI; label: "APPS"; onClicked: root.launch(["omarchy-shell", "omarchy.dock", "apps"]) }
            Block { Layout.preferredWidth: 90; Layout.preferredHeight: root.sh; base: root.cY; label: "SYSTEM"; onClicked: root.launch(["omarchy", "launch", "about"]) }
            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: root.sh; color: root.cO; opacity: 0.85 }
            Block {
              Layout.preferredWidth: 110; Layout.preferredHeight: root.sh
              base: root.cI
              label: "COPILOT"
              onClicked: root.togglePanel(root.copilotPluginId)
            }
            Text {
              textFormat: Text.PlainText
              Layout.preferredHeight: root.sh
              verticalAlignment: Text.AlignVCenter
              font.family: root.face; font.weight: Font.Bold; font.pixelSize: 26; font.letterSpacing: 1
              color: root.cP
              text: "STARDATE " + root.stardate + "   " + root.clock
              Layout.leftMargin: 4; Layout.rightMargin: 4
            }
            Item {
              Layout.preferredHeight: root.sh
              Layout.preferredWidth: root.sh

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.coffeeOn ? "" : "󰅶"
                color: root.coffeeOn || coffeeMouseArea.containsMouse ? root.cO : root.cL
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 22
              }

              MouseArea {
                id: coffeeMouseArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton
                onClicked: root.toggleCoffee()
              }
            }
            Rectangle {
              Layout.preferredHeight: root.sh; Layout.preferredWidth: root.sh
              color: root.cV
              topRightRadius: root.sh / 2; bottomRightRadius: root.sh / 2
              Layout.rightMargin: 10
            }
          }
        }

        // ---------------- LEFT COLUMN ----------------
        PanelWindow {
          id: leftCol
          screen: scr.modelData
          WlrLayershell.layer: WlrLayer.Top
          WlrLayershell.namespace: "lcars-frame-left"
          anchors { top: true; bottom: true; left: true }
          implicitWidth: root.lw
          exclusiveZone: root.lw
          color: "transparent"

          ColumnLayout {
            anchors.fill: parent
            anchors.topMargin: root.th - root.rz + root.gap
            spacing: root.gap

            Repeater {
              model: scr.wsIds
              delegate: Block {
                required property int modelData
                required property int index
                readonly property var apps: scr.wsInfo(modelData)
                readonly property bool current: modelData === scr.wsId
                Layout.fillWidth: true
                Layout.preferredHeight: current ? 64 : 46
                Behavior on Layout.preferredHeight { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
                base: current ? root.cO : root.cycle[index % root.cycle.length]
                dim: !current && apps.length === 0
                label: String(modelData).padStart(2, "0") + (current ? "  ACTIVE" : "")
                sub: apps.join(" · ")
                onClicked: if (!current) root.focusWorkspace(modelData)
              }
            }

            Item { Layout.preferredHeight: root.gap * 2 }

            Gauge { Layout.fillWidth: true; Layout.preferredHeight: 26; base: root.cV; label: "CPU"; value: root.cpu + "%"; level: root.cpu / 100 }
            Gauge { Layout.fillWidth: true; Layout.preferredHeight: 26; base: root.cI; label: "MEM"; value: root.mem + "%"; level: root.mem / 100 }
            Gauge { Layout.fillWidth: true; Layout.preferredHeight: 26; base: root.cY; label: "NET ↓"; value: root.rate(root.rx); level: Math.min(1, Math.log(1 + root.rx) / Math.log(1 + 50 * 1048576)) }
            Gauge { Layout.fillWidth: true; Layout.preferredHeight: 26; base: root.cP; label: "NET ↑"; value: root.rate(root.tx); level: Math.min(1, Math.log(1 + root.tx) / Math.log(1 + 20 * 1048576)) }
            Gauge {
              visible: root.temp > 0
              Layout.fillWidth: true; Layout.preferredHeight: 26; base: root.cO
              label: "TEMP"; value: root.temp + "°C"; level: root.temp / 100
            }

            // Filler that runs into the bottom elbow.
            Rectangle {
              Layout.fillWidth: true
              Layout.fillHeight: true
              Layout.topMargin: root.gap * 2
              color: root.cL
              Label {
                anchors { right: parent.right; top: parent.top; rightMargin: 8; topMargin: 4 }
                text: root.redAlert ? "ALERT ACTIVE"
                  : String(Hyprland.toplevels.values.length).padStart(2, "0") + " PROC"
              }
            }
          }

          Rectangle {
            id: redAlertButtonPlate
            x: 0
            y: parent.height - root.bh - height
            width: root.lw
            height: (width - 16) * 148 / 252
            z: 1
            color: root.cDim

            Image {
              id: redAlertButton
              x: 8
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - 16
              height: width * 148 / 252
              source: Qt.resolvedUrl("graphics/red-alert.svg")
              sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
              fillMode: Image.PreserveAspectFit
              smooth: true
              mipmap: true

              Rectangle {
                visible: root.alertError !== "" && !root.redAlert
                anchors.centerIn: parent
                width: alertButtonError.implicitWidth + 12
                height: alertButtonError.implicitHeight + 8
                color: "#10080a"
                border.color: "#ff0000"
                radius: 2
                Text {
                  id: alertButtonError
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "ALERT ERROR"
                  color: "#fff0f2"
                  font.family: root.face
                  font.pixelSize: 10
                  font.bold: true
                }
              }
            }

            MouseArea {
              id: redAlertButtonArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              acceptedButtons: Qt.LeftButton
              onEntered: redAlertButton.opacity = 0.72
              onExited: redAlertButton.opacity = 1
              onClicked: root.redAlert ? root.requestAlertExit() : root.startRedAlert()
            }
          }
        }
      }
    }
  }
}
