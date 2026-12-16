import QtQuick
import Quickshell
import Quickshell.Io

// Music visualizer engine: runs cava (raw ascii output) and turns its 24
// log-spaced frequency bands into a flowing, frequency-coloured light field.
//
// Colour map by frequency:
//   bass  (first third)  light red   -> dark red
//   mids  (middle third) light green -> dark green
//   highs (last third)   light cyan  -> dark blue
// Each register owns two soft colour clouds (its lighter and darker half)
// that drift across the whole bar. Cloud width, brightness and drift follow
// the smoothed energy, so quiet passages stay slim and dim while loud moments
// swell, overlap and blend into yellows, cyans, magentas and bright accents.
Item {
  id: root

  visible: false
  width: 0
  height: 0

  readonly property int bandCount: 24
  readonly property int stopCount: 64
  readonly property string configPath: String(Qt.resolvedUrl("cava.conf")).replace(/^file:\/\//, "")
  readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/funtik-musicbar-enabled"

  readonly property color bassLight: "#ff2d1f"
  readonly property color bassDark: "#8a0610"
  readonly property color midLight: "#2df25a"
  readonly property color midDark: "#057a22"
  readonly property color highLight: "#14b8ff"
  readonly property color highDark: "#0a2aa0"

  property bool enabled: true
  property bool loaded: false
  property bool available: true
  property real presence: 0
  property var stops: []
  property int frameSerial: 0
  property var smoothed: []
  property real peak: 0.32
  property real flowTime: 0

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

  // Builds the mixed colour field across the bar. Every register contributes
  // two clouds (its lighter and darker half); a cloud takes its hue from the
  // energy-weighted bands it covers, and its amplitude, width and position
  // follow the music. Cloud colours are summed per pixel, the resulting hue is
  // kept saturated and brightness follows the summed intensity. Overlapping
  // clouds therefore blend red+green into yellow/orange, green+blue into cyan,
  // red+blue into violet, while pure registers stay red, green and blue.
  function rebuildStops() {
    var colors = []
    for (var i = 0; i < bandCount; i++) {
      colors.push(bandColor(bandCount > 1 ? i / (bandCount - 1) : 0.5))
    }

    var clouds = []
    for (var g = 0; g < 3; g++) {
      for (var h = 0; h < 2; h++) {
        var start = g * 8 + h * 4
        var maxE = 0
        var sumE = 0
        var cr = 0
        var cg = 0
        var cb = 0
        for (var j = 0; j < 4; j++) {
          var e = smoothed[start + j] || 0
          if (e > maxE) maxE = e
          sumE += e
          cr += colors[start + j][0] * e
          cg += colors[start + j][1] * e
          cb += colors[start + j][2] * e
        }
        var amp = 0.55 * maxE + 0.45 * (sumE / 4)
        if (sumE > 0.00001) {
          cr /= sumE
          cg /= sumE
          cb /= sumE
        } else {
          var fallback = colors[start + 2]
          cr = fallback[0]
          cg = fallback[1]
          cb = fallback[2]
        }
        if (amp < 0.004) continue

        var idx = g * 2 + h
        var dir = idx % 2 === 0 ? 1 : -1
        var speed = 0.24 + 0.12 * (((idx * 3) % 4) / 3)
        var phase = dir * speed * flowTime
          + idx * 2.39996
          + 0.5 * Math.sin(flowTime * 0.33 + idx * 1.7)
          + 0.22 * amp * Math.sin(flowTime * 1.05 + idx * 2.3)
        var center = 0.5 + 0.43 * Math.sin(phase + 0.25 * Math.sin(phase * 1.5 + idx))
        var sigma = 0.068 + 0.066 * amp + 0.012 * Math.sin(flowTime * 0.85 + idx * 1.9)
        if (sigma < 0.04) sigma = 0.04
        clouds.push({
          center: center,
          sigma: sigma,
          amp: Math.pow(amp, 1.1),
          r: cr,
          g: cg,
          b: cb
        })
      }
    }

    var out = []
    if (clouds.length === 0) {
      stops = out
      return
    }

    var gain = 1.9
    var tonemapK = 1.6
    var saturation = 1.35
    for (var s = 0; s < stopCount; s++) {
      var x = s / (stopCount - 1)
      var R = 0
      var G = 0
      var B = 0
      for (var c = 0; c < clouds.length; c++) {
        var cl = clouds[c]
        var d = x - cl.center
        if (d < 0) d = -d
        var q = d / cl.sigma
        var k = cl.amp * Math.exp(-0.5 * q * q)
        R += k * cl.r
        G += k * cl.g
        B += k * cl.b
      }

      var M = Math.max(R, Math.max(G, B))
      if (M < 0.00001) {
        out.push({ pos: x, color: "rgba(0,0,0,0)" })
        continue
      }

      // Hue from the relative cloud strengths (max channel = 1), pushed away
      // from white so even loud overlaps stay vivid instead of washing out.
      R = clamp01(1 - (1 - R / M) * saturation)
      G = clamp01(1 - (1 - G / M) * saturation)
      B = clamp01(1 - (1 - B / M) * saturation)

      // Brightness and opacity follow the absolute energy, so quiet passages
      // are dim and transparent while loud ones fill the bar.
      var bright = 1 - Math.exp(-tonemapK * M * gain)
      var alpha = Math.pow(bright, 0.82)
      if (alpha < 0.012) {
        out.push({ pos: x, color: "rgba(0,0,0,0)" })
      } else {
        out.push({
          pos: x,
          color: "rgba(" + Math.round(R * 255) + "," + Math.round(G * 255) + "," + Math.round(B * 255) + "," + alpha.toFixed(3) + ")"
        })
      }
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
    flowTime = 0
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

    // cava runs at 30 fps (see cava.conf), so each frame advances the flow.
    flowTime += 1 / 30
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
