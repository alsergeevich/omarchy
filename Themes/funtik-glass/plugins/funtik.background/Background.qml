import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root

  property var shell: null
  property bool suspended: false
  readonly property string home: Quickshell.env("HOME")
  readonly property string stateHome: home + "/.local/state"
  readonly property string currentBackgroundLink: stateHome + "/omarchy/current/background"
  readonly property string currentThemeBackgrounds: stateHome + "/omarchy/current/theme/backgrounds"
  readonly property string overridesPath: stateHome + "/omarchy/funtik-wallpapers.json"
  readonly property string themeGenerationPath: stateHome + "/omarchy/current/theme.generation"

  // Per-workspace wallpapers, keyed by Hyprland workspace id. An empty map
  // means every workspace follows the global current/background link.
  property var overrides: ({})
  property bool overridesLoaded: false
  property string storedGeneration: ""
  property string themeGeneration: ""

  property string currentBackground: ""
  property string displayedBackground: ""
  property string incomingBackground: ""
  property string oldBackground: ""
  // A theme switch names its next background before it has staged the rest of
  // the theme, so the incoming frame can decode while that work runs. A large
  // WebP takes ~130ms to decode at any sourceSize, which the reveal would
  // otherwise wait out after the transition arrives.
  property string preparedBackground: ""
  // The prepare and transition calls travel as separate IPC clients, so a
  // prepare can land after its transition. The path it names then must not be
  // decoded again.
  property string lastTransitionPath: ""
  // Native pixel size per wallpaper path, read from the file header before
  // the image loads. Decoding at screen size only saves memory for wallpapers
  // at least as large as the screen: with PreserveAspectCrop Qt scales the
  // decode up to cover sourceSize, so a smaller wallpaper would cost the
  // screen's worth of pixels instead of its own.
  property var nativeSizes: ({})
  property var seenPathSignatures: ({})
  property var sizeQueue: []
  property bool finishingTransition: false
  property int backgroundVersion: 0
  property int reloadVersion: 0
  property int revealStartedVersion: -1
  property int pendingThemeVersion: -1
  property string pendingColorsRaw: ""
  property string pendingShellRaw: ""
  property real revealProgress: 1
  readonly property bool ready: {
    if (isVideo(displayedBackground)) return true
    if (backgrounds.instances.length === 0) return false
    for (var panel of backgrounds.instances) {
      if (!panel.backgroundReady) return false
    }
    return true
  }

  function isVideo(path) {
    return Util.isVideoPath(path)
  }

  function imageUrl(path) {
    return Util.fileUrl(path)
  }

  function panelForScreen(screen) {
    if (!screen) return null
    for (var panel of backgrounds.instances) {
      if (panel.screen && (panel.screen === screen || panel.screen.name === screen.name)) return panel
    }
    return null
  }

  // Returns the desktop background's QQuickPixmapCache descriptor for a still
  // wallpaper on screen once that panel's decoded image is ready, or null when
  // another renderer (video), an in-flight transition or decode, an unsized or
  // missing panel, or a newer on-disk file signature means the desktop cache
  // cannot satisfy the request yet.
  function stillCacheEntry(screen, path, signature) {
    if (!screen || !path || !signature || suspended || isVideo(path)) return null
    if (displayedBackground !== path) return null
    var meta = nativeSizes[path]
    if (!meta || !meta.signature || meta.signature !== signature) return null
    var panel = panelForScreen(screen)
    if (!panel || !panel.backgroundReady) return null
    var size = panel.decodeSize(path)
    if (size.width <= 0 || size.height <= 0) return null
    return {
      version: reloadVersion,
      width: size.width,
      height: size.height,
      ready: true
    }
  }

  // True while this screen's desktop panel is actively resolving, probing, or
  // decoding path on its own base image (not during an animated reveal of a
  // different wallpaper). Lets the unlocked lock-service preload wait for the
  // desktop's in-flight decode instead of firing a duplicate startup decode.
  function stillPending(screen, path, signature) {
    if (!screen || !path || suspended || isVideo(path)) return false
    if (displayedBackground !== "" && displayedBackground !== path) return false
    var panel = panelForScreen(screen)
    if (!panel) return false
    if (displayedBackground === "") return readlinkProc.running
    if (panel.backgroundReady || panel.backgroundFailed) return false
    var meta = nativeSizes[path]
    if (meta === undefined) return sizeProbe.running || sizeQueue.indexOf(path) !== -1
    if (signature && (!meta.signature || meta.signature !== signature)) return false
    var size = panel.decodeSize(path)
    return size.width > 0 && size.height > 0
  }

  function refreshBackground() {
    if (!readlinkProc.running) readlinkProc.running = true
  }

  // The desktop must never be left without a wallpaper. A path that stops
  // loading, say one that ran through a theme since replaced, is resolved
  // again from the background link, which a theme switch always repoints.
  // Only a different path is taken, so a file that is there but unreadable
  // cannot loop. Resolving runs out of process, so a background chosen in the
  // meantime wins over what it finds; if that one fails too, it is resolved
  // in turn once the running lookup is done.
  property string failedBackground: ""
  property int recoverVersion: -1

  function recoverBackground(failedPath) {
    if (!failedPath || failedPath !== displayedBackground) return
    failedBackground = failedPath
    if (recoverProc.running) return
    recoverVersion = backgroundVersion
    recoverProc.running = true
  }

  function finishRecovery(path) {
    path = String(path || "").trim()
    var failedPath = failedBackground
    failedBackground = ""
    if (recoverVersion !== backgroundVersion) {
      recoverBackground(failedPath)
      return
    }
    if (!path || path === failedPath) return
    setBackground(path, true)
  }

  function setBackground(path, instant) {
    if (instant) reloadVersion += 1
    transitionBackground("", path, path, instant, instant)
  }

  function transitionBackground(fromPath, path, finalPath, instant, force) {
    path = String(path || "").trim()
    finalPath = String(finalPath || path).trim()
    fromPath = String(fromPath || "").trim()
    if (!path || (!force && finalPath === currentBackground)) return
    if (path !== preparedBackground) preparedBackground = ""
    preparedBackgroundTimer.stop()
    lastTransitionPath = path
    // The incoming frame gates the reveal, so its size is read first.
    requestNativeSize(path)
    requestNativeSize(fromPath || displayedBackground)
    requestNativeSize(finalPath)
    currentBackground = finalPath
    backgroundVersion += 1
    failedBackground = ""
    revealStartedVersion = -1

    // OWE draws a video background and fades the last still into it. That
    // still stays on screen until OWE has the first frame and suspends this
    // layer, so the desktop does not show an empty background meanwhile. A
    // running reveal finishes on its incoming still, which OWE fades from.
    if (!instant && !root.suspended && displayedBackground && isVideo(path) && !isVideo(displayedBackground)) return

    revealAnimation.stop()
    revealGraceTimer.stop()
    finishingTransition = false

    // Video frames are not fed through the image-only reveal stack. Switching
    // instantly also avoids decoding two full videos during a transition.
    if (instant || !displayedBackground || isVideo(path) || isVideo(displayedBackground)) {
      oldBackground = ""
      incomingBackground = ""
      preparedBackground = ""
      displayedBackground = finalPath
      revealProgress = 1
      return
    }

    oldBackground = fromPath || displayedBackground
    incomingBackground = path
    revealProgress = 0
  }

  function setPendingTheme(colorsB64, shellB64) {
    pendingColorsRaw = Util.decodeBase64(colorsB64)
    pendingShellRaw = Util.decodeBase64(shellB64)
    pendingThemeVersion = backgroundVersion
    pendingThemeFallbackTimer.restart()
  }

  function applyPendingTheme() {
    // Background polling can advance backgroundVersion while a theme switch is
    // pending; the latest theme payload should still apply.
    if (pendingThemeVersion < 0) return
    pendingThemeFallbackTimer.stop()
    Commons.Color.loadColors(pendingColorsRaw)
    // Commons.Color.loadShell also refreshes Style so the type scale flips with the
    // background reveal instead of waiting for a separate reload path.
    Commons.Color.loadShell(pendingShellRaw)
    Style.scheduleRefresh()
    pendingThemeVersion = -1
    pendingColorsRaw = ""
    pendingShellRaw = ""
  }

  function transitionBackgroundWithTheme(fromPath, path, finalPath, colorsB64, shellB64) {
    transitionBackground(fromPath, path, finalPath, false, true)
    setPendingTheme(colorsB64, shellB64)
    if (!incomingBackground || revealProgress >= 1) applyPendingTheme()
  }

  // Every screen slides together, so the reveal waits until each one has
  // decoded its incoming frame. A screen that cannot decode in time, or at
  // all, does not hold the others past a short grace; it joins the running
  // reveal once its frame is ready.
  function startReveal(panel) {
    if (!incomingBackground) return
    if (revealStartedVersion === backgroundVersion) {
      panel.maskReady = true
      return
    }
    for (var other of backgrounds.instances) {
      if (!other.incomingReady()) {
        revealGraceTimer.start()
        return
      }
    }
    beginReveal()
  }

  function beginReveal() {
    if (!incomingBackground || revealStartedVersion === backgroundVersion) return
    revealGraceTimer.stop()
    revealStartedVersion = backgroundVersion
    for (var panel of backgrounds.instances) {
      if (panel.incomingReady()) panel.maskReady = true
    }
    applyPendingTheme()
    revealAnimation.restart()
  }

  // The incoming frame stays over the base until the base has drawn the new
  // background on every screen. Ending it when the first screen is ready
  // left a larger screen, still decoding, black for a moment.
  function maybeFinishTransition() {
    if (!finishingTransition || !ready) return
    incomingBackground = ""
    oldBackground = ""
    preparedBackground = ""
    finishingTransition = false
    pruneNativeSizes()
  }

  onReadyChanged: maybeFinishTransition()

  function prepareBackground(path) {
    path = String(path || "").trim()
    // Only a still that is not already on screen is worth decoding ahead.
    if (!path || isVideo(path) || path === lastTransitionPath || path === displayedBackground) return
    requestNativeSize(path)
    preparedBackground = path
    preparedBackgroundTimer.restart()
  }

  function requestNativeSize(path) {
    if (!path || String(path).charAt(0) !== "/" || isVideo(path) || nativeSizes[path] !== undefined || sizeQueue.indexOf(path) !== -1) return
    sizeQueue = sizeQueue.concat([path])
    probeNextSize()
  }

  function probeNextSize() {
    if (sizeProbe.running || sizeQueue.length === 0) return
    sizeProbe.path = sizeQueue[0]
    sizeProbe.command = [
      "bash", "-c",
      "dims=$(magick identify -ping -format '%w %h' -- \"$1\" 2>/dev/null) || dims=''; sig=$(stat -Lc '%y:%s:%i' -- \"$1\" 2>/dev/null) || sig=''; printf '%s\\n%s\\n' \"$dims\" \"$sig\"",
      "_", sizeProbe.path
    ]
    sizeProbe.running = true
  }

  // Each theme switch names fresh snapshot paths, so keep only the sizes of
  // the wallpapers still in play.
  function pruneNativeSizes() {
    var kept = {}
    var paths = [displayedBackground, incomingBackground, oldBackground, preparedBackground]
    for (var id in overrides) {
      var overridePath = overrides[id]
      if (overridePath && paths.indexOf(overridePath) === -1) paths.push(overridePath)
    }
    for (var i = 0; i < paths.length; i++) {
      if (paths[i] && nativeSizes[paths[i]] !== undefined) kept[paths[i]] = nativeSizes[paths[i]]
    }
    nativeSizes = kept
  }

  function loadOverrides(raw) {
    var parsed = null
    try { parsed = JSON.parse(String(raw || "")) } catch (e) {}
    var source = parsed && Util.isPlainObject(parsed.overrides) ? parsed.overrides : ({})
    var next = {}
    for (var id in source) {
      if (typeof source[id] === "string" && source[id].charAt(0) === "/") next[String(id)] = source[id]
    }
    storedGeneration = parsed && typeof parsed.generation === "string" ? parsed.generation : ""
    overrides = next
    overridesLoaded = true
    if (themeGeneration !== "" && storedGeneration !== themeGeneration) clearOverrides()
  }

  function saveOverrides() {
    overridesFile.setText(JSON.stringify({
      version: 1,
      generation: themeGeneration,
      overrides: overrides
    }, null, 2) + "\n")
  }

  function clearOverrides() {
    if (Object.keys(overrides).length === 0) return
    overrides = ({})
    saveOverrides()
  }

  onOverridesChanged: {
    for (var id in overrides) {
      var path = overrides[id]
      if (typeof path === "string" && path) requestNativeSize(path)
    }
  }

  function onThemeGenerationLoaded(raw) {
    var next = String(raw || "").trim()
    var changed = themeGeneration !== "" && next !== themeGeneration
    themeGeneration = next
    if (!overridesLoaded) return
    if (changed || (storedGeneration !== "" && storedGeneration !== next)) {
      if (Object.keys(overrides).length > 0) clearOverrides()
      return
    }
    // A pick made before the first generation read still belongs to this theme.
    if (storedGeneration === "" && Object.keys(overrides).length > 0) saveOverrides()
  }

  function setWallpaper(scope, path, workspace) {
    path = String(path || "").trim()
    if (!path || path.charAt(0) !== "/") return "bad-path"
    scope = String(scope || "all")
    if (scope === "all") {
      if (Object.keys(overrides).length > 0) {
        overrides = ({})
        saveOverrides()
      }
      Util.execArgv(["omarchy-theme-bg-set", path])
      return "ok"
    }
    if (scope !== "current") return "bad-scope"
    var workspaceId = parseInt(String(workspace || ""), 10)
    if (!(workspaceId > 0)) return "bad-workspace"
    var next = Object.assign({}, overrides)
    next[String(workspaceId)] = path
    overrides = next
    saveOverrides()
    return "ok"
  }

  function openSelector() {
    var payload = JSON.stringify({ source: "backgrounds" })

    // A cloned background may not summon the picker in-process, so it takes
    // the IPC route instead.
    if (!root.shell || !root.shell.summon("omarchy.image-picker", payload))
      Util.execArgv(["omarchy-shell", "shell", "summon", "omarchy.image-picker", payload])
  }

  function openThemeSwitcher() {
    var payload = JSON.stringify({ source: "themes" })

    // A cloned background may not summon the picker in-process, so it takes
    // the IPC route instead.
    if (!root.shell || !root.shell.summon("omarchy.image-picker", payload))
      Util.execArgv(["omarchy-shell", "shell", "summon", "omarchy.image-picker", payload])
  }

  Process {
    id: sizeProbe
    property string path: ""
    stdout: StdioCollector { id: sizeProbeOut }
    onExited: function(exitCode) {
      var lines = String(sizeProbeOut.text || "").split("\n")
      var parts = String(lines[0] || "").trim().split(/\s+/)
      var signature = String(lines[1] || "").trim()
      var width = exitCode === 0 ? parseInt(parts[0], 10) : 0
      var height = exitCode === 0 ? parseInt(parts[1], 10) : 0
      var known = Object.assign({}, root.nativeSizes)
      // An unreadable header records 0x0, which decodes at screen size.
      var probedSig = exitCode === 0 ? signature : ""
      if (probedSig && path.indexOf("/background-transitions/") === -1) {
        var prevSig = root.seenPathSignatures[path]
        if (prevSig !== undefined && prevSig !== probedSig) root.reloadVersion += 1
        root.seenPathSignatures[path] = probedSig
      }
      known[path] = {
        width: width > 0 ? width : 0,
        height: height > 0 ? height : 0,
        signature: probedSig
      }
      root.nativeSizes = known
      root.sizeQueue = root.sizeQueue.filter(function(queued) { return queued !== sizeProbe.path })
      root.probeNextSize()
    }
  }

  Process {
    id: readlinkProc
    command: ["readlink", "-f", root.currentBackgroundLink]
    stdout: StdioCollector {
      onStreamFinished: root.setBackground(String(text || "").trim(), false)
    }
  }

  // The link's target when it exists, or else the theme's first background,
  // so a link left dangling still finds a wallpaper.
  Process {
    id: recoverProc
    command: [
      "bash", "-c",
      'target=$(readlink -f "$1"); if [[ -e $target ]]; then echo "$target"; else ' +
      'find "$2" -maxdepth 1 -type f \\( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \\) | sort | head -n 1; fi',
      "resolve", root.currentBackgroundLink, root.currentThemeBackgrounds
    ]
    stdout: StdioCollector {
      onStreamFinished: root.finishRecovery(text)
    }
  }

  ShellIpc {
    target: "background"

    function refresh(): void {
      root.refreshBackground()
    }

    function set(path: string): void {
      root.setBackground(path, false)
    }

    function setInstant(path: string): void {
      root.setBackground(path, true)
    }

    function setSuspended(value: string): void {
      root.suspended = value === "true"
    }

    function transition(fromPath: string, path: string): void {
      root.transitionBackground(fromPath, path, path, false, false)
    }

    function themeTransition(fromPath: string, path: string, finalPath: string, colorsB64: string, shellB64: string): void {
      root.transitionBackgroundWithTheme(fromPath, path, finalPath, colorsB64, shellB64)
    }

    function prepare(path: string): void {
      root.prepareBackground(path)
    }
  }

  ShellIpc {
    target: "funtik.wallpapers"

    function setWallpaper(scope: string, path: string, workspace: string): string {
      return root.setWallpaper(scope, path, workspace)
    }
  }

  FileView {
    id: overridesFile
    path: root.overridesPath
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.loadOverrides(text())
    onLoadFailed: root.loadOverrides("")
    onFileChanged: reload()
  }

  // A theme switch repoints the global background and mints a new generation.
  // Per-workspace picks belong to the old theme and are dropped with it.
  FileView {
    id: generationFile
    path: root.themeGenerationPath
    watchChanges: true
    printErrors: false
    onLoaded: root.onThemeGenerationLoaded(text())
    onFileChanged: reload()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "workspacev2" || name === "moveworkspacev2" || name === "changeworkspaceid"
          || name === "createworkspacev2" || name === "destroyworkspacev2"
          || name === "focusedmonv2" || name === "activespecial") {
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
      }
    }
  }

  // A prepared frame that no transition claims, say from a theme switch that
  // failed after naming it, must not hold its decoded texture indefinitely.
  Timer {
    id: preparedBackgroundTimer
    interval: 5000
    repeat: false
    onTriggered: root.preparedBackground = ""
  }

  Timer {
    id: revealGraceTimer
    interval: 250
    repeat: false
    onTriggered: root.beginReveal()
  }

  Timer {
    id: pendingThemeFallbackTimer
    interval: 300
    repeat: false
    onTriggered: root.applyPendingTheme()
  }

  NumberAnimation {
    id: revealAnimation
    target: root
    property: "revealProgress"
    from: 0
    to: 1
    duration: Style.duration(840)
    easing.type: Easing.OutCubic
    onFinished: {
      if (root.incomingBackground) {
        // After a video was chosen during the reveal, the incoming still
        // stays until OWE takes the background.
        root.displayedBackground = root.currentBackground && !root.isVideo(root.currentBackground)
          ? root.currentBackground : root.incomingBackground
        root.finishingTransition = true
      }
      root.revealProgress = 1
      // A base already holding the new background stays ready, so no
      // change of ready would end the transition.
      Qt.callLater(root.maybeFinishTransition)
    }
  }

  Component.onCompleted: refreshBackground()

  Variants {
    id: backgrounds
    model: Quickshell.screens

    PanelWindow {
      id: panel
      required property var modelData

      readonly property var monitor: Hyprland.monitorFor(screen)
      readonly property int workspaceId: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
      readonly property string overridePath: {
        var id = panel.workspaceId
        if (!(id > 0)) return ""
        var value = root.overrides[String(id)]
        return typeof value === "string" ? value : ""
      }

      // Effective wallpaper for any workspace id, preferring its override.
      function pathForWorkspace(id) {
        if (id > 0) {
          var value = root.overrides[String(id)]
          if (typeof value === "string" && value !== "") return value
        }
        return root.displayedBackground
      }

      // The override rendered underneath the slide. It only lags overridePath
      // while a workspace switch is animating, so the outgoing wallpaper stays
      // visible until the sliding frames are decoded.
      property string shownOverridePath: ""
      property int settledWorkspaceId: -1
      property string settledPath: ""
      property bool workspaceTrackingReady: false

      property bool slideActive: false
      property bool slideAnimating: false
      property string slideOldPath: ""
      property string slideNewPath: ""
      property int slideDirection: 1
      property real slideProgress: 1
      readonly property bool slideFramesReady: slideOld.status === Image.Ready && slideNew.status === Image.Ready

      // Keep every workspace override decoded at screen size for this panel,
      // so a jump to any workspace (Super+1..8) can slide without waiting for
      // a full-screen decode on the key press.
      readonly property var preloadPaths: {
        var list = []
        for (var id in root.overrides) {
          var path = root.overrides[id]
          if (typeof path === "string" && path !== "" && !root.isVideo(path) && list.indexOf(path) === -1) list.push(path)
        }
        return list
      }

      function syncShownOverride() {
        if (panel.slideActive) return
        if (panel.shownOverridePath !== panel.overridePath) panel.shownOverridePath = panel.overridePath
      }

      function stopSlide() {
        slideAnimation.stop()
        slidePrepareTimer.stop()
        slideReleaseTimer.stop()
        panel.slideAnimating = false
        panel.slideActive = false
        panel.slideProgress = 1
        panel.slideOldPath = ""
        panel.slideNewPath = ""
      }

      function startWorkspaceSlide(oldId, newId, oldPath, newPath) {
        slideAnimation.stop()
        slideReleaseTimer.stop()
        panel.slideActive = true
        panel.slideAnimating = false
        panel.slideOldPath = oldPath
        panel.slideNewPath = newPath
        panel.slideDirection = newId > oldId ? 1 : -1
        panel.slideProgress = 0
        slidePrepareTimer.restart()
        Qt.callLater(panel.tryStartSlide)
      }

      function tryStartSlide() {
        if (!panel.slideActive || panel.slideAnimating || panel.slideProgress >= 1) return
        if (!panel.slideFramesReady) return
        slidePrepareTimer.stop()
        panel.slideAnimating = true
        slideAnimation.restart()
      }

      function finishWorkspaceSlide() {
        panel.slideProgress = 1
        panel.slideAnimating = false
        panel.releaseSlideWhenReady()
      }

      function releaseSlideWhenReady() {
        if (!panel.slideActive || panel.slideAnimating || panel.slideProgress < 1) return
        var nextOverride = panel.overridePath
        if (panel.shownOverridePath !== nextOverride) {
          panel.shownOverridePath = nextOverride
          // Let overrideLayer bind to the new path before asking whether it
          // already has the incoming frame ready.
          Qt.callLater(panel.releaseSlideWhenReady)
          return
        }
        var steadyReady = nextOverride !== "" ? overrideLayer.ready : base.ready
        if (!steadyReady) {
          slideReleaseTimer.restart()
          return
        }
        slideReleaseTimer.stop()
        panel.stopSlide()
      }

      function onWorkspaceChanged() {
        var newId = panel.workspaceId
        if (!panel.workspaceTrackingReady) {
          if (!(newId > 0)) return
          panel.workspaceTrackingReady = true
          panel.settledWorkspaceId = newId
          panel.settledPath = panel.pathForWorkspace(newId)
          panel.syncShownOverride()
          return
        }
        if (!(newId > 0)) return
        var oldId = panel.settledWorkspaceId
        var oldPath = panel.settledPath
        var newPath = panel.pathForWorkspace(newId)
        panel.settledWorkspaceId = newId
        panel.settledPath = newPath
        if (newPath) root.requestNativeSize(newPath)
        if (!(oldId > 0) || oldId === newId || oldPath === "" || newPath === "") return
        if (root.isVideo(oldPath) || root.isVideo(newPath) || root.suspended) {
          if (panel.slideActive) {
            panel.stopSlide()
            panel.syncShownOverride()
          }
          return
        }
        panel.startWorkspaceSlide(oldId, newId, oldPath, newPath)
      }

      onWorkspaceIdChanged: panel.onWorkspaceChanged()
      onOverridePathChanged: {
        if (overridePath) root.requestNativeSize(overridePath)
        // Deferred so a workspace change has already decided to slide and can
        // keep the outgoing layer underneath the animation.
        Qt.callLater(panel.syncShownOverride)
      }
      Component.onCompleted: {
        if (overridePath) root.requestNativeSize(overridePath)
        var id = workspaceId
        if (id > 0) {
          panel.workspaceTrackingReady = true
          panel.settledWorkspaceId = id
          panel.settledPath = panel.pathForWorkspace(id)
        }
        panel.syncShownOverride()
      }

      Timer {
        id: slidePrepareTimer
        interval: 1000
        repeat: false
        onTriggered: {
          if (!panel.slideActive || panel.slideAnimating) return
          panel.stopSlide()
          panel.syncShownOverride()
        }
      }

      Timer {
        id: slideReleaseTimer
        interval: 1200
        repeat: false
        onTriggered: {
          if (panel.slideActive && !panel.slideAnimating) panel.stopSlide()
        }
      }

      NumberAnimation {
        id: slideAnimation
        target: panel
        property: "slideProgress"
        from: 0
        to: 1
        duration: Style.duration(340)
        easing.type: Easing.OutCubic
        onFinished: panel.finishWorkspaceSlide()
      }

      screen: modelData
      visible: !root.suspended
      anchors { top: true; bottom: true; left: true; right: true }

      color: "transparent"
      // Keep render updates enabled. The background layer has been observed to
      // lose its committed buffer while parked with updatesEnabled=false,
      // leaving a black desktop until omarchy-shell is restarted. A still
      // wallpaper costs nothing to keep enabled. OWE manages video layers.
      updatesEnabled: true

      property bool maskReady: false
      // A function, not a binding: onStatusChanged can run before a binding
      // on the same status has caught up.
      function incomingReady() {
        return root.incomingBackground !== "" && incomingFrame.status === Image.Ready
      }
      property int readyFrames: 0
      readonly property bool backgroundReady: base.ready && readyFrames >= 2
      readonly property bool backgroundFailed: base.failed

      FrameAnimation {
        running: base.ready && panel.readyFrames < 2
        onTriggered: panel.readyFrames += 1
      }

      // Decode the wallpaper at the size this screen can show, not the size
      // it was shipped at. With PreserveAspectCrop Qt takes sourceSize as the
      // area to cover, so this is the smallest decode that still fills the
      // screen. Stock wallpapers go up to 10456x3455 (144 MB as RGBA); a
      // 1080p laptop paid all of that for the 8 MB it can display, and paid
      // it up to three times over during a transition. The images wait for
      // the window's size and the wallpaper's native size so nothing is ever
      // decoded at native size first, and a wallpaper smaller than the screen
      // is decoded at its own size rather than scaled up to cover the screen.
      readonly property bool sized: width > 0 && height > 0
      readonly property int decodeWidth: sized ? Math.ceil(width * screen.devicePixelRatio) : 0
      readonly property int decodeHeight: sized ? Math.ceil(height * screen.devicePixelRatio) : 0

      function decodeSize(path) {
        if (!sized || !path) return Qt.size(0, 0)
        var native = root.nativeSizes[path]
        if (native === undefined) return Qt.size(0, 0)
        if (native.width > 0 && (native.width < decodeWidth || native.height < decodeHeight)) return Qt.size(native.width, native.height)
        return Qt.size(decodeWidth, decodeHeight)
      }

      function maybeStartReveal() {
        if (!incomingReady() || root.revealProgress >= 1 || maskReady) return
        Qt.callLater(function() {
          if (!incomingReady() || root.revealProgress >= 1 || maskReady) return
          root.startReveal(panel)
        })
      }

      WlrLayershell.namespace: "omarchy-background"
      WlrLayershell.layer: WlrLayer.Background
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore

      // OWE owns video backgrounds. This layer draws stills, and stays empty
      // behind a video so OWE's own layer shows through.
      BackgroundMedia {
        id: base
        anchors.fill: parent
        path: root.displayedBackground
        version: root.reloadVersion
        cached: true
        constrainDecode: true
        decodeSize: panel.decodeSize(root.displayedBackground)
        onFailedChanged: if (failed) root.recoverBackground(path)
        onReadyChanged: {
          panel.readyFrames = 0
          panel.releaseSlideWhenReady()
        }
      }

      Image {
        id: oldFrame
        anchors.fill: parent
        readonly property size decode: panel.decodeSize(root.oldBackground)
        source: decode.width > 0 ? root.imageUrl(root.oldBackground) : ""
        sourceSize.width: decode.width
        sourceSize.height: decode.height
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        smooth: true
        mipmap: true
        visible: root.oldBackground !== "" && root.revealProgress < 1
        onStatusChanged: panel.maybeStartReveal()
      }

      Item {
        id: incomingLayer
        anchors.fill: parent
        visible: root.incomingBackground !== "" && incomingFrame.status === Image.Ready && (root.revealProgress >= 1 || panel.maskReady)
        // The mask stays on until the base takes over: turning the layer off
        // as the reveal ends redraws the frame unmasked mid-transition.
        layer.enabled: root.incomingBackground !== "" && panel.maskReady
        layer.smooth: true
        layer.effect: MultiEffect {
          maskEnabled: true
          maskSource: revealMask
          maskThresholdMin: 0.5
          maskSpreadAtMin: 0.02
        }

        Image {
          id: incomingFrame
          anchors.fill: parent
          // The same URL and size as a prepared frame keeps its decoded
          // image, so a transition to it can reveal at once.
          readonly property string framePath: root.incomingBackground || root.preparedBackground
          readonly property size decode: panel.decodeSize(framePath)
          source: decode.width > 0 ? root.imageUrl(framePath) : ""
          sourceSize.width: decode.width
          sourceSize.height: decode.height
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          cache: false
          smooth: true
          mipmap: true
          onStatusChanged: panel.maybeStartReveal()
        }
      }

      Item {
        id: revealMask
        anchors.fill: parent
        visible: false
        // Only allocate the full-screen mask layer while a transition is active.
        layer.enabled: root.incomingBackground !== ""

        readonly property real slant: -0.18
        readonly property real centerTop: width / 2 - slant * height / 2
        readonly property real centerBottom: width / 2 + slant * height / 2
        readonly property real reach: width / 2 + Math.abs(slant) * height / 2 + 4
        readonly property real spread: reach * root.revealProgress

        Shape {
          anchors.fill: parent
          antialiasing: true
          preferredRendererType: Shape.CurveRenderer
          ShapePath {
            fillColor: "white"
            strokeColor: "transparent"
            startX: revealMask.centerTop - revealMask.spread; startY: 0
            PathLine { x: revealMask.centerTop + revealMask.spread; y: 0 }
            PathLine { x: revealMask.centerBottom + revealMask.spread; y: revealMask.height }
            PathLine { x: revealMask.centerBottom - revealMask.spread; y: revealMask.height }
            PathLine { x: revealMask.centerTop - revealMask.spread; y: 0 }
          }
        }
      }

      // A wallpaper picked for this workspace sits above the shared base and
      // the global reveal, so switching workspaces swaps it immediately while
      // the base keeps showing the global default everywhere else.
      BackgroundMedia {
        id: overrideLayer
        anchors.fill: parent
        visible: panel.shownOverridePath !== ""
        path: panel.shownOverridePath
        cached: true
        constrainDecode: true
        decodeSize: panel.decodeSize(panel.shownOverridePath)
        onReadyChanged: panel.releaseSlideWhenReady()
      }

      // Horizontal workspace slider. The outgoing and incoming wallpapers
      // travel together, so the compositor swap never exposes a stale frame
      // on the new workspace.
      Item {
        id: workspaceSlide
        anchors.fill: parent
        visible: panel.slideActive && panel.slideFramesReady

        Image {
          id: slideOld
          width: parent.width
          height: parent.height
          x: panel.slideDirection > 0
            ? -panel.slideProgress * parent.width
            : panel.slideProgress * parent.width
          readonly property size decode: panel.decodeSize(panel.slideOldPath)
          source: panel.slideOldPath !== "" && decode.width > 0 ? root.imageUrl(panel.slideOldPath) : ""
          sourceSize.width: decode.width
          sourceSize.height: decode.height
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          cache: true
          smooth: true
          mipmap: true
          onStatusChanged: panel.tryStartSlide()
        }

        Image {
          id: slideNew
          width: parent.width
          height: parent.height
          x: panel.slideDirection > 0
            ? (1 - panel.slideProgress) * parent.width
            : -(1 - panel.slideProgress) * parent.width
          readonly property size decode: panel.decodeSize(panel.slideNewPath)
          source: panel.slideNewPath !== "" && decode.width > 0 ? root.imageUrl(panel.slideNewPath) : ""
          sourceSize.width: decode.width
          sourceSize.height: decode.height
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          cache: true
          smooth: true
          mipmap: true
          onStatusChanged: panel.tryStartSlide()
        }
      }

      Repeater {
        model: panel.preloadPaths
        Image {
          required property string modelData
          visible: false
          readonly property size decode: panel.decodeSize(modelData)
          source: decode.width > 0 ? root.imageUrl(modelData) : ""
          sourceSize.width: decode.width
          sourceSize.height: decode.height
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          cache: true
          smooth: true
          mipmap: true
        }
      }

      Connections {
        target: root
        function onIncomingBackgroundChanged() {
          panel.maskReady = false
          panel.maybeStartReveal()
        }
        function onDisplayedBackgroundChanged() {
          if (!panel.workspaceTrackingReady || !(panel.workspaceId > 0)) return
          panel.settledPath = panel.pathForWorkspace(panel.workspaceId)
        }
      }

      DesktopClicks { service: root }
    }
  }

  // OWE's video layer takes no clicks, and this service's own layer is hidden
  // under it while a video plays. A clear layer above the video and below
  // every window keeps the desktop's double-clicks working meanwhile.
  Variants {
    model: Quickshell.screens

    PanelWindow {
      required property var modelData

      screen: modelData
      visible: root.suspended
      color: "transparent"
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "omarchy-background"
      WlrLayershell.layer: WlrLayer.Bottom
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      DesktopClicks { service: root }
    }
  }

  // Inline components do not see this file's ids, so each one is handed the service.
  component DesktopClicks: MouseArea {
    required property var service
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onDoubleClicked: function(mouse) {
      if (mouse.button === Qt.RightButton) service.openThemeSwitcher()
      else service.openSelector()
      mouse.accepted = true
    }
  }
}
