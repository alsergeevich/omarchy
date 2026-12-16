import QtQuick
import Quickshell
import Quickshell.Io

// Music visualizer engine: runs cava (raw ascii output) and turns its 24
// log-spaced frequency bands into gradient stops for the bar overlay.
//
// Colour map by frequency:
//   bass  (first third)  light red   -> dark red
//   mids  (middle third) light green -> dark green
//   highs (last third)   light cyan  -> dark blue
// The alpha of every stop follows the smoothed energy of its band, so the
// colours mix like the frequencies do in the music.
Item {
  id: root

  visible: false
  width: 0
  height: 0

  readonly property int bandCount: 24
  readonly property real maxOverlayOpacity: 0.84
  readonly property string configPath: String(Qt.resolvedUrl("cava.conf")).replace(/^file:\/\//, "")
  readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/funtik-musicbar-enabled"

  readonly property color bassLight: "#ff7a6e"
  readonly property color bassDark: "#7d0c12"
  readonly property color midLight: "#9bf08c"
  readonly property color midDark: "#0d6524"
  readonly property color highLight: "#72e4ff"
  readonly property color highDark: "#0c2d9c"

  property bool enabled: true
  property bool loaded: false
  property bool available: true
  property real presence: 0
  property var stops: []
  property int frameSerial: 0
  property var smoothed: []
  property real peak: 0.32

  signal frameChanged()

  function clamp01(v) {
    return v < 0 ? 0 : (v > 1 ? 1 : v)
  }

  function mixRgb(a, b, t) {
    var k = clamp01(t)
    return [
      Math.round((a.r + (b.r - a.r) * k) * 255),
      Math.round((a.g + (b.g - a.g) * k) * 255),
      Math.round((a.b + (b.b - a.b) * k) * 255)
    ]
  }

  function bandColor(t) {
    if (t <= 1 / 3) return mixRgb(bassLight, bassDark, t * 3)
    if (t <= 2 / 3) return mixRgb(midLight, midDark, (t - 1 / 3) * 3)
    return mixRgb(highLight, highDark, (t - 2 / 3) * 3)
  }

  function bumpFrame() {
    frameSerial++
    frameChanged()
  }

  function rebuildStops() {
    var out = []
    for (var i = 0; i < bandCount; i++) {
      var t = bandCount > 1 ? i / (bandCount - 1) : 0.5
      var rgb = bandColor(t)
      var level = smoothed[i] || 0
      var alpha = 0.12 + 0.88 * level
      out.push({
        pos: t,
        color: "rgba(" + rgb[0] + "," + rgb[1] + "," + rgb[2] + "," + alpha.toFixed(3) + ")"
      })
    }
    stops = out
  }

  function reset() {
    var zeros = []
    for (var i = 0; i < bandCount; i++) zeros.push(0)
    smoothed = zeros
    stops = []
    presence = 0
    peak = 0.32
    bumpFrame()
  }

  function handleLine(line) {
    if (!enabled) return
    var parts = String(line).trim().split(/\s+/)
    if (parts.length < bandCount) return

    var vals = []
    var maxVal = 0
    for (var i = 0; i < bandCount; i++) {
      var v = Number(parts[i]) / 100
      if (!isFinite(v) || v < 0) v = 0
      if (v > 1) v = 1
      vals.push(v)
      if (v > maxVal) maxVal = v
    }

    // Adaptive gain: loudness drifts, so normalise against a peak that rises
    // at once and relaxes slowly, with a floor that keeps silence silent.
    if (maxVal > peak) peak = maxVal
    else peak = Math.max(0.24, peak * 0.997)
    var gain = 1 / Math.max(peak, 0.24)

    var attack = 0.72
    var release = 0.16
    var next = []
    for (i = 0; i < bandCount; i++) {
      var target = Math.pow(clamp01(vals[i] * gain), 0.85)
      var prev = smoothed[i] || 0
      next.push(prev + (target - prev) * (target > prev ? attack : release))
    }
    smoothed = next

    var targetPresence = maxVal > 0.012 ? 1 : 0
    presence += (targetPresence - presence) * (targetPresence > presence ? 0.32 : 0.07)
    if (presence < 0.002 && targetPresence === 0) presence = 0

    rebuildStops()
    bumpFrame()
  }

  function applyStoredState(text) {
    var on = String(text).trim() !== "off"
    loaded = true
    setEnabled(on, false)
  }

  function setEnabled(on, persist) {
    on = !!on
    if (enabled === on) return
    enabled = on
    if (on) {
      available = true
      cavaProc.running = true
    } else {
      cavaProc.running = false
      reset()
    }
    if (persist !== false && loaded) stateFile.setText(on ? "on\n" : "off\n")
  }

  function toggle() {
    setEnabled(!enabled)
  }

  Component.onCompleted: {
    if (enabled) cavaProc.running = true
  }

  FileView {
    id: stateFile

    path: root.statePath
    atomicWrites: true
    watchChanges: true
    printErrors: false
    onLoaded: root.applyStoredState(text())
    onLoadFailed: root.loaded = true
    onFileChanged: reload()
  }

  Process {
    id: cavaProc

    command: ["cava", "-p", root.configPath]
    running: false
    stdout: SplitParser {
      onRead: function(line) { root.handleLine(line) }
    }
    onExited: function(exitCode) {
      if (!root.enabled) return
      root.available = false
      root.reset()
      retryTimer.restart()
    }
  }

  Timer {
    id: retryTimer

    interval: 10000
    onTriggered: {
      if (!root.enabled) return
      root.available = true
      cavaProc.running = true
    }
  }
}
