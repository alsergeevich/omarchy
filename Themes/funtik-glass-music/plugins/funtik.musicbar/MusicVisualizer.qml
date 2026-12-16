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
// that breathe out from the centre and back, drifting slightly across the
// bar. Cloud width, colour and opacity follow the smoothed energy, so quiet
// passages stay slim and transparent while loud moments swell, overlap and
// blend into yellows, cyans, magentas and oranges.
//
// Every blended colour is stripped of its white component (chroma-only, so
// there is never a pale/white patch) and capped by WCAG luminance to 0.12.
// Against the bar's foreground (#d6e2ee) that keeps the contrast at roughly
// 5:1 or better, so clock, workspace numbers and every other widget stay
// readable on top of the visualizer at any loudness.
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

  // Peak relative luminance of any visualizer pixel. The theme foreground
  // #d6e2ee has luminance ~0.749, so 0.12 gives (0.749 + 0.05) / (0.12 + 0.05)
  // ~ 4.7:1 even before the outer opacity is applied.
  readonly property real maxLuminance: 0.12
  // Dark halves keep the same hue but sit at this fraction of the luminance.
  readonly property real darkLevel: 0.46
  // Maximum alpha of an opaque frame (multiplied by Canvas opacity ~0.96).
  readonly property real overlayAlpha: 0.94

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

  // sRGB <-> linear-light helpers for the luminance ceiling.
  function srgbToLinear(v) {
    return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
  }

  function linearToSrgb(v) {
    v = clamp01(v)
    return v <= 0.0031308 ? 12.92 * v : 1.055 * Math.pow(v, 1 / 2.4) - 0.055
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
  // two clouds (its lighter and darker half): amplitude, width and colour
  // follow the smoothed bands, while the phase makes each cloud breathe out
  // from the centre and back. Cloud colours are summed per pixel, so red+green
  // reads as yellow/orange, green+blue as cyan and red+blue as violet.
  //
  // To keep the bar text readable the field is never allowed to wash out:
  //   1. subtract the smallest channel completely (chroma-only colour), which
  //      removes every trace of white from even a three-way overlap;
  //   2. cap relative luminance at maxLuminance (0.12) in linear light, scaled
  //      by the weighted lightness of the clouds present at that pixel.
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
        var side = h === 0 ? 1 : -1
        // One breath (out to the edge and back to the centre) takes 4.8 s;
        // the registers are phase-shifted so bass, mids and highs alternate.
        var phase = 2 * Math.PI * flowTime / 4.8 + g * 2.1 + h * 0.22
        var spread = 0.5 - 0.5 * Math.cos(phase)
        var reach = 0.40 * (h === 0 ? 1.0 : 0.93) + 0.03 * amp
        var center = 0.5 + side * spread * reach
          + 0.012 * Math.sin(flowTime * 0.9 + idx * 1.7)
        var sigma = 0.068 + 0.066 * amp + 0.009 * Math.sin(flowTime * 0.85 + idx * 1.9)
        if (sigma < 0.04) sigma = 0.04
        clouds.push({
          center: center,
          sigma: sigma,
          amp: amp,
          level: h === 0 ? 1.0 : darkLevel,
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
    for (var s = 0; s < stopCount; s++) {
      var x = s / (stopCount - 1)
      var R = 0
      var G = 0
      var B = 0
      var weight = 0
      var levelSum = 0
      for (var c = 0; c < clouds.length; c++) {
        var cl = clouds[c]
        var d = x - cl.center
        if (d < 0) d = -d
        var q = d / cl.sigma
        var k = cl.amp * Math.exp(-0.5 * q * q)
        R += k * cl.r
        G += k * cl.g
        B += k * cl.b
        weight += k
        levelSum += k * cl.level
      }

      // Tiny moving bias only matters when all three channels are identical:
      // it deterministically picks a hue instead of dividing 0 by 0.
      R += 0.0006 * (0.5 + 0.5 * Math.sin(x * 4.1 + flowTime * 0.35))
      G += 0.0006 * (0.5 + 0.5 * Math.sin(x * 3.3 + 2.1 + flowTime * 0.27))
      B += 0.0006 * (0.3 + 0.5 * Math.sin(x * 2.7 + 4.2 + flowTime * 0.31))

      var M = Math.max(R, Math.max(G, B))
      if (M < 0.00001 || weight < 0.000001) {
        out.push({ pos: x, color: "rgba(0,0,0,0)" })
        continue
      }

      // Chroma-only colour: drop the common (white) component, normalise by
      // the largest remaining channel. At least one channel is always 0, so
      // the hue is fully saturated and no blend can turn white or pastel.
      var mn = Math.min(R, Math.min(G, B))
      var rr = R - mn
      var gg = G - mn
      var bb = B - mn
      var cm = Math.max(rr, Math.max(gg, bb))
      if (cm < 0.0000001) {
        rr = 1.0
        gg = 0.72
        bb = 0.12
      } else {
        rr /= cm
        gg /= cm
        bb /= cm
      }

      // Luminance ceiling in linear light. The lighter cloud half may reach
      // maxLuminance, the darker half only darkLevel of it; a pixel where
      // both overlap lands in between.
      var lr = srgbToLinear(rr)
      var lg = srgbToLinear(gg)
      var lb = srgbToLinear(bb)
      var Y = 0.2126 * lr + 0.7152 * lg + 0.0722 * lb
      var Ycap = maxLuminance * (weight > 0 ? levelSum / weight : 1)
      if (Y > Ycap) {
        var scale = Ycap / Y
        lr *= scale
        lg *= scale
        lb *= scale
      }

      // Absolute energy drives brightness and opacity: quiet passages are
      // dim and transparent, loud ones fill the bar with colour.
      var bright = 1 - Math.exp(-tonemapK * M * gain)
      var alpha = overlayAlpha * Math.pow(Math.pow(bright, 0.72), 0.9)
      if (alpha < 0.012) {
        out.push({ pos: x, color: "rgba(0,0,0,0)" })
      } else {
        out.push({
          pos: x,
          color: "rgba(" + Math.round(clamp01(linearToSrgb(lr)) * 255)
            + "," + Math.round(clamp01(linearToSrgb(lg)) * 255)
            + "," + Math.round(clamp01(linearToSrgb(lb)) * 255)
            + "," + alpha.toFixed(3) + ")"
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
