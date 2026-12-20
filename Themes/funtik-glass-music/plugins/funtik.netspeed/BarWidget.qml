import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

BarWidget {
  id: root
  moduleName: "funtik.netspeed"

  property bool opened: false
  property bool dropEffect: true
  property string selectedInterface: ""
  property string activeIface: ""
  property string routeIface: ""
  property string routeIface6: ""
  property var devStats: ({})
  property var links: []
  property var addrs: ({})
  property var interfaceOptions: []

  property real rxRate: 0
  property real txRate: 0
  property double prevTime: 0
  property var prevSample: null

  readonly property string fontFamily: root.bar && root.bar.fontFamily ? root.bar.fontFamily : Style.font.family
  readonly property color foreground: root.bar && root.bar.barForeground !== undefined ? root.bar.barForeground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color rxColor: "#6cb6ff"
  readonly property color txColor: "#6dd58c"
  readonly property color dim: Qt.darker(root.foreground, 1.4)
  readonly property string activeAddress: root.activeIface !== "" && root.addrs[root.activeIface] ? String(root.addrs[root.activeIface]) : ""
  readonly property bool configuredMissing: root.selectedInterface !== ""
    && root.links.length > 0 && !root.links.some(function(link) { return link.name === root.selectedInterface })
    && !root.devStats[root.selectedInterface]

  FontMetrics {
    id: readoutMetrics
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
  }

  readonly property real maxArrowWidth: Math.ceil(Math.max(
    readoutMetrics.advanceWidth("↓"),
    readoutMetrics.advanceWidth("↑")))
  readonly property real maxRateWidth: Math.ceil(
    readoutMetrics.advanceWidth("999")
    + Math.max(
      readoutMetrics.advanceWidth("Б/с"),
      readoutMetrics.advanceWidth("КБ/с"),
      readoutMetrics.advanceWidth("МБ/с"),
      readoutMetrics.advanceWidth("ГБ/с")))
  // Keep the slot wide enough for the longest readout ("999 КБ/с") so
  // neighbouring bar icons hold still while the numbers change.
  readonly property real fixedWidgetWidth: Math.ceil(
    (maxArrowWidth + maxRateWidth) * 2
    + Style.space(2) * 4
    + Style.space(5)
    + Style.spaceReal(5.5) * 2) + Style.space(1)

  visible: true
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function syncFromSettings() {
    var value = root.setting("interface", "")
    root.selectedInterface = value === undefined || value === null ? "" : String(value)
    var dropValue = root.setting("dropEffect", true)
    root.dropEffect = !(dropValue === false || dropValue === "false" || dropValue === 0 || dropValue === "0")
  }

  function open() {
    root.opened = true
  }

  function close() {
    root.opened = false
  }

  function toggle() {
    root.opened = !root.opened
  }

  function tooltipText() {
    var name = root.activeIface !== "" ? root.activeIface : "нет интерфейса"
    return name + "  ·  ↓ " + Model.formatRateText(root.rxRate) + "  ↑ " + Model.formatRateText(root.txRate)
      + "  ·  ЛКМ — меню, ПКМ — сменить"
  }

  function readFile(file) {
    file.failed = false
    file.reload()
    file.waitForJob()
    return !file.failed
  }

  function sample() {
    if (!root.visible && !root.opened) return

    var route4 = ""
    if (root.readFile(routeFile)) route4 = Model.parseDefaultRoute(routeFile.text())
    var route6 = ""
    if (root.readFile(route6File)) route6 = Model.parseDefaultRoute6(route6File.text())

    var stats = {}
    if (root.readFile(devFile)) stats = Model.parseNetDev(devFile.text())
    root.devStats = stats

    if (route4 !== root.routeIface || route6 !== root.routeIface6) {
      root.routeIface = route4
      root.routeIface6 = route6
      root.rebuildOptions()
    }

    var now = Date.now()
    var iface = Model.resolveInterface(root.selectedInterface, stats, route4, route6)
    if (iface !== root.activeIface) {
      root.activeIface = iface
      root.prevTime = 0
      root.prevSample = null
      root.rxRate = 0
      root.txRate = 0
    }

    var current = iface !== "" && stats[iface] ? stats[iface] : null
    if (!current) {
      root.rxRate = 0
      root.txRate = 0
      root.prevTime = 0
      root.prevSample = null
      return
    }

    if (root.prevTime > 0 && root.prevSample) {
      var seconds = (now - root.prevTime) / 1000
      if (seconds > 0) {
        root.rxRate = Model.rate(root.prevSample.rx, current.rx, seconds)
        root.txRate = Model.rate(root.prevSample.tx, current.tx, seconds)
      }
    }

    root.prevSample = current
    root.prevTime = now
  }

  function rebuildOptions() {
    var route = root.routeIface || root.routeIface6 || ""
    var routeIp = route !== "" && root.addrs[route] ? String(root.addrs[route]) : ""
    var byName = {}
    var names = []
    var seen = {}

    for (var i = 0; i < root.links.length; i++) {
      var link = root.links[i]
      if (!link || !link.name || seen[link.name]) continue
      seen[link.name] = true
      byName[link.name] = link
      names.push(link.name)
    }

    for (var statName in root.devStats) {
      if (!Object.prototype.hasOwnProperty.call(root.devStats, statName)) continue
      if (seen[statName]) continue
      seen[statName] = true
      names.push(statName)
    }

    if (root.selectedInterface !== "" && !seen[root.selectedInterface]) {
      seen[root.selectedInterface] = true
      names.push(root.selectedInterface)
    }

    names.sort(function(a, b) {
      var aDefault = a === route
      var bDefault = b === route
      if (aDefault !== bDefault) return aDefault ? -1 : 1
      var aUp = byName[a] ? byName[a].isUp : true
      var bUp = byName[b] ? byName[b].isUp : true
      if (aUp !== bUp) return aUp ? -1 : 1
      return a.localeCompare(b)
    })

    var options = [{
      value: "",
      name: "Авто",
      detail: route !== ""
        ? "Маршрут по умолчанию: " + route + (routeIp !== "" ? " · " + routeIp : "")
        : "Выбирается автоматически по активному соединению",
      isDefault: false
    }]

    for (var j = 0; j < names.length; j++) {
      var name = names[j]
      var info = byName[name]
      var ip = root.addrs[name] ? String(root.addrs[name]) : ""
      var exists = !!info || !!root.devStats[name]
      var parts = []
      if (!exists) {
        parts.push("интерфейс не найден")
      } else {
        if (ip !== "") parts.push(ip)
        if (info) {
          parts.push(info.isUp ? (info.state === "UP" ? "подключён" : "активен") : "не активен")
        } else {
          parts.push("есть в /proc/net/dev")
        }
      }
      options.push({
        value: name,
        name: name,
        detail: parts.join(" · "),
        isDefault: name === route
      })
    }

    root.interfaceOptions = options
  }

  function refreshInterfaces() {
    if (!linkProc.running) linkProc.running = true
    if (!addrProc.running) addrProc.running = true
  }

  function saveSetting(key, value) {
    var entry = { id: root.moduleName || "funtik.netspeed" }
    if (root.settings) {
      for (var k in root.settings) {
        if (k !== "id" && k !== key) entry[k] = root.settings[k]
      }
    }
    entry[key] = value

    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  function selectInterface(name) {
    var value = String(name || "")
    root.opened = false
    if (value === root.selectedInterface) return

    root.selectedInterface = value
    root.saveSetting("interface", value)
  }

  function setDropEffect(enabled) {
    var value = !!enabled
    if (value === root.dropEffect) return
    root.dropEffect = value
    root.saveSetting("dropEffect", value)
  }

  function cycleInterface() {
    var values = []
    for (var i = 0; i < root.interfaceOptions.length; i++)
      values.push(String(root.interfaceOptions[i].value))

    for (var statName in root.devStats) {
      if (!Object.prototype.hasOwnProperty.call(root.devStats, statName)) continue
      if (values.indexOf(statName) === -1) values.push(statName)
    }
    if (values.length <= 1) {
      root.refreshInterfaces()
      return
    }

    var index = values.indexOf(root.selectedInterface)
    root.selectInterface(values[(index + 1) % values.length])
  }

  function handlePress(mouseButton) {
    if (mouseButton === Qt.RightButton) {
      root.cycleInterface()
    } else if (mouseButton === Qt.LeftButton) {
      root.toggle()
    }
  }

  onSettingsChanged: root.syncFromSettings()
  onOpenedChanged: {
    if (root.opened) {
      root.refreshInterfaces()
      root.rebuildOptions()
    }
  }
  onSelectedInterfaceChanged: {
    root.rxRate = 0
    root.txRate = 0
    root.prevTime = 0
    root.prevSample = null
    root.rebuildOptions()
    root.sample()
  }
  Component.onCompleted: {
    root.syncFromSettings()
    root.rebuildOptions()
    root.refreshInterfaces()
  }

  FileView {
    id: devFile
    property bool failed: false
    path: "/proc/net/dev"
    blockLoading: true
    watchChanges: false
    printErrors: false
    onLoadFailed: failed = true
  }

  FileView {
    id: routeFile
    property bool failed: false
    path: "/proc/net/route"
    blockLoading: true
    watchChanges: false
    printErrors: false
    onLoadFailed: failed = true
  }

  FileView {
    id: route6File
    property bool failed: false
    path: "/proc/net/ipv6_route"
    blockLoading: true
    watchChanges: false
    printErrors: false
    onLoadFailed: failed = true
  }

  Process {
    id: linkProc
    command: ["ip", "-o", "link", "show"]
    stdout: StdioCollector {
      id: linkOut
      waitForEnd: true
      onStreamFinished: {
        var raw = String(linkOut.text || "")
        if (raw.trim() !== "") root.links = Model.parseLinks(raw)
        root.rebuildOptions()
      }
    }
  }

  Process {
    id: addrProc
    command: ["ip", "-o", "-4", "addr", "show"]
    stdout: StdioCollector {
      id: addrOut
      waitForEnd: true
      onStreamFinished: {
        var raw = String(addrOut.text || "")
        if (raw.trim() !== "") root.addrs = Model.parseAddrs(raw)
        root.rebuildOptions()
      }
    }
  }

  Timer {
    id: pollTimer
    interval: 1000
    repeat: true
    running: root.visible
    triggeredOnStart: true
    onTriggered: root.sample()
  }

  Timer {
    id: listTimer
    interval: 4000
    repeat: true
    running: root.opened
    onTriggered: root.refreshInterfaces()
  }

  component RateReadout: Row {
    id: readout
    property string arrow: "↓"
    property real rate: 0
    property color tint: root.foreground
    readonly property var formatted: Model.formatRate(rate)
    spacing: Style.space(2)

    Text {
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: readout.arrow
      color: Util.alpha(readout.tint, 0.8)
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
    }

    Text {
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: readout.formatted.value
      color: readout.tint
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
    }

    Text {
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: readout.formatted.unit
      color: readout.tint
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
    }
  }

  component SpeedCard: BorderSurface {
    id: card
    property string arrowText: "↓"
    property string titleText: "Входящая"
    property real rate: 0
    property color tint: root.foreground
    readonly property var formatted: Model.formatRate(rate)
    height: Style.space(64)
    radius: Style.spacing.labelGap
    color: Style.normalFillFor(root.foreground, root.accent)
    borderSpec: Border.none()

    Column {
      anchors.centerIn: parent
      spacing: Style.space(2)

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: card.arrowText + " " + card.titleText
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        font.letterSpacing: 0.6
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: card.formatted.value + " " + card.formatted.unit
        color: card.tint
        font.family: root.fontFamily
        font.pixelSize: Style.font.title
        font.bold: true
      }
    }
  }

  // A clear water bead resting on the bar, drawn the way glass pebbles are
  // painted: a thin dark rim, an almost transparent body with a faint cool
  // tint, a soft inner reflection along the top, a gentle bounce light at the
  // bottom and a small contact shadow. No neon bloom - just quiet glass.
  component DropletBackdrop: Item {
    id: drop

    readonly property real pad: 1.2

    function n(value) {
      return Math.round(value * 100) / 100
    }

    // Sideways water drop: a round head on the left that tapers smoothly
    // into a small pointed tail on the right, like a bead resting on glass.
    function outline(dy) {
      var w = Math.max(1, drop.width)
      var h = Math.max(1, drop.height)
      var p = drop.pad
      var l = p
      var r = w - p
      var cy = h / 2
      var ty = p + dy
      var by = h - p + dy
      var topX = w * 0.27
      var botX = w * 0.32
      var tailR = h * 0.17
      var tailCy = cy + 0.15 + dy
      var tailX = r - tailR
      var k = 0.5523

      function pt(x, y) {
        return drop.n(x) + " " + drop.n(y)
      }

      return "M " + pt(l, cy)
        + " C " + pt(l, cy - h * 0.36) + " " + pt(w * 0.10, ty) + " " + pt(topX, ty)
        + " C " + pt(w * 0.47, ty) + " " + pt(tailX - tailR * 3.0, tailCy - tailR * 1.25) + " " + pt(tailX, tailCy - tailR)
        + " C " + pt(tailX + tailR * k, tailCy - tailR) + " " + pt(r, tailCy - tailR * k) + " " + pt(r, tailCy)
        + " C " + pt(r, tailCy + tailR * k) + " " + pt(tailX + tailR * k, tailCy + tailR) + " " + pt(tailX, tailCy + tailR)
        + " C " + pt(w * 0.82, tailCy + tailR * 1.3) + " " + pt(w * 0.56, by) + " " + pt(botX, by)
        + " C " + pt(w * 0.13, by) + " " + pt(l, cy + h * 0.38) + " " + pt(l, cy)
        + " Z"
    }

    // Soft reflection riding just inside the upper-left curve.
    function topSheen() {
      var w = Math.max(1, drop.width)
      var h = Math.max(1, drop.height)

      function pt(x, y) {
        return drop.n(x) + " " + drop.n(y)
      }

      return "M " + pt(w * 0.075, h * 0.52)
        + " C " + pt(w * 0.085, h * 0.30) + " " + pt(w * 0.155, h * 0.185) + " " + pt(w * 0.245, h * 0.17)
        + " C " + pt(w * 0.275, h * 0.166) + " " + pt(w * 0.30, h * 0.174) + " " + pt(w * 0.32, h * 0.195)
    }

    // Short bright glint nested inside the broad top reflection.
    function topGlint() {
      var w = Math.max(1, drop.width)
      var h = Math.max(1, drop.height)

      function pt(x, y) {
        return drop.n(x) + " " + drop.n(y)
      }

      return "M " + pt(w * 0.11, h * 0.43)
        + " C " + pt(w * 0.12, h * 0.31) + " " + pt(w * 0.16, h * 0.23) + " " + pt(w * 0.225, h * 0.20)
    }

    // Gentle bounce light gathered along the belly of the bead.
    function lowerSheen() {
      var w = Math.max(1, drop.width)
      var h = Math.max(1, drop.height)

      function pt(x, y) {
        return drop.n(x) + " " + drop.n(y)
      }

      return "M " + pt(w * 0.14, h * 0.69)
        + " C " + pt(w * 0.17, h * 0.81) + " " + pt(w * 0.25, h * 0.86) + " " + pt(w * 0.36, h * 0.86)
        + " C " + pt(w * 0.46, h * 0.86) + " " + pt(w * 0.54, h * 0.83) + " " + pt(w * 0.60, h * 0.78)
    }

    // Slightly heavier glass along the tail, away from the light.
    function tailShade() {
      var w = Math.max(1, drop.width)
      var h = Math.max(1, drop.height)

      function pt(x, y) {
        return drop.n(x) + " " + drop.n(y)
      }

      return "M " + pt(w * 0.72, h * 0.45)
        + " C " + pt(w * 0.86, h * 0.44) + " " + pt(w * 0.915, h * 0.54) + " " + pt(w * 0.91, h * 0.62)
    }

    opacity: root.opened ? 1.0 : (button.tooltipHovered ? 1.0 : 0.94)

    Behavior on opacity {
      NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
    }

    // Small soft contact shadow under the bead, weighted slightly down-right.
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      antialiasing: true
      layer.enabled: true
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.74
        blurMax: 10
      }

      ShapePath {
        fillColor: Util.alpha("#02101a", 0.44)
        strokeWidth: 0
        PathSvg { path: drop.outline(1.45) }
      }
    }

    // Nearly transparent glass body: the bar shows through the clear centre,
    // with a faint frost at the top and cooler, denser glass toward the base.
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      antialiasing: true

      ShapePath {
        strokeWidth: 0
        fillGradient: LinearGradient {
          x1: 0
          y1: 0
          x2: 0
          y2: drop.height

          GradientStop { position: 0.0; color: Util.alpha("#ffffff", 0.24) }
          GradientStop { position: 0.20; color: Util.alpha("#eef8fc", 0.11) }
          GradientStop { position: 0.48; color: Util.alpha("#d4e8f2", 0.035) }
          GradientStop { position: 0.72; color: Util.alpha("#b8d6e4", 0.04) }
          GradientStop { position: 0.88; color: Util.alpha("#31566a", 0.09) }
          GradientStop { position: 1.0; color: Util.alpha("#0c2636", 0.18) }
        }
        PathSvg { path: drop.outline(0) }
      }
    }

    // Soft inner reflection along the top-left curve.
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      antialiasing: true
      layer.enabled: true
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.62
        blurMax: 8
      }

      ShapePath {
        fillColor: "transparent"
        strokeColor: Util.alpha("#ffffff", 0.36)
        strokeWidth: 2.9
        capStyle: ShapePath.RoundCap
        PathSvg { path: drop.topSheen() }
      }

      ShapePath {
        fillColor: "transparent"
        strokeColor: Util.alpha("#ffffff", 0.58)
        strokeWidth: 1.3
        capStyle: ShapePath.RoundCap
        PathSvg { path: drop.topGlint() }
      }
    }

    // Quiet bounce light on the lower inner rim.
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      antialiasing: true
      layer.enabled: true
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.40
        blurMax: 6
      }

      ShapePath {
        fillColor: "transparent"
        strokeColor: Util.alpha("#eef8fc", 0.28)
        strokeWidth: 1.6
        capStyle: ShapePath.RoundCap
        PathSvg { path: drop.lowerSheen() }
      }
    }

    // Denser, darker glass around the tail.
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      antialiasing: true
      layer.enabled: true
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.42
        blurMax: 6
      }

      ShapePath {
        fillColor: "transparent"
        strokeColor: Util.alpha("#071c29", 0.19)
        strokeWidth: 2.0
        capStyle: ShapePath.RoundCap
        PathSvg { path: drop.tailShade() }
      }
    }

    // Soft dark contour that gives the clear bead its shape without a hard
    // black edge against the bar.
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      antialiasing: true
      layer.enabled: true
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.28
        blurMax: 4
      }

      ShapePath {
        fillColor: "transparent"
        strokeColor: Util.alpha("#0d2531", 0.42)
        strokeWidth: 1.05
        PathSvg { path: drop.outline(0) }
      }
    }

    // Two tiny specular dots on the lit flank, like in the reference beads.
    Rectangle {
      x: drop.width * 0.145
      y: drop.height * 0.30
      width: 4.2
      height: 1.7
      radius: height / 2
      rotation: -18
      color: Util.alpha("#ffffff", 0.50)
      antialiasing: true
      layer.enabled: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.22
        blurMax: 3
      }
    }

    Rectangle {
      x: drop.width * 0.082
      y: drop.height * 0.465
      width: 1.8
      height: 1.8
      radius: width / 2
      color: Util.alpha("#ffffff", 0.50)
      antialiasing: true
      layer.enabled: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.15
        blurMax: 2
      }
    }
  }

  DropletBackdrop {
    id: widgetBackground
    visible: !root.vertical && root.dropEffect
    anchors.fill: parent
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    labelVisible: false
    hasVisualContent: true
    fixedWidth: root.vertical ? -1 : root.fixedWidgetWidth
    fixedHeight: root.vertical ? verticalContent.implicitHeight + Style.space(10) : Style.space(30)
    tooltipText: root.tooltipText()

    onPressed: function(mouseButton) {
      root.handlePress(mouseButton)
    }
  }

  // The droplet acts as a convex water lens for the labels inside it: the
  // whole label row is rendered into an offscreen layer and bent through the
  // lens shader, magnified slightly while staying crisp.
  Item {
    id: lensLayer
    visible: !root.vertical && root.dropEffect
    anchors.fill: parent
    layer.enabled: !root.vertical && root.dropEffect
    layer.smooth: true
    layer.effect: ShaderEffect {
      property real magnification: 1.09
      property real refraction: 0.07
      fragmentShader: "lens.frag.qsb"
    }

    Row {
      id: contentRow
      anchors.centerIn: parent
      spacing: Style.space(5)

      RateReadout {
        arrow: "↓"
        rate: root.rxRate
        tint: root.rxColor
        anchors.verticalCenter: parent.verticalCenter
      }

      RateReadout {
        arrow: "↑"
        rate: root.txRate
        tint: root.txColor
        anchors.verticalCenter: parent.verticalCenter
      }
    }
  }

  // No droplet: plain coloured readouts, like the other bar icons.
  Row {
    id: plainContentRow
    visible: !root.vertical && !root.dropEffect
    anchors.centerIn: parent
    spacing: Style.space(5)

    RateReadout {
      arrow: "↓"
      rate: root.rxRate
      tint: root.rxColor
      anchors.verticalCenter: parent.verticalCenter
    }

    RateReadout {
      arrow: "↑"
      rate: root.txRate
      tint: root.txColor
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  Column {
    id: verticalContent
    visible: root.vertical
    anchors.centerIn: parent
    spacing: Style.space(1)

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      text: "↓" + Model.formatShort(root.rxRate)
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      text: "↑" + Model.formatShort(root.txRate)
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  PopupCard {
    id: popup
    anchorItem: button
    bar: root.bar
    owner: root
    open: root.opened
    contentWidth: popup.fittedContentWidth(Style.space(350))
    contentHeight: popup.fittedContentHeight(contentColumn.implicitHeight)

    Column {
      id: contentColumn
      anchors.fill: parent
      spacing: Style.space(10)

      PanelHero {
        width: parent.width
        title: "Скорость сети"
        meta: root.activeIface !== ""
          ? root.activeIface + (root.activeAddress !== "" ? " · " + root.activeAddress : "")
          : "интерфейс не найден"
        detail: root.selectedInterface === "" ? "Авто" : "Вручную"
        foreground: root.foreground
        fontFamily: root.fontFamily
        iconComponent: Component {
          Text {
            textFormat: Text.PlainText
            text: "↓↑"
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.display
            font.bold: true
          }
        }
      }

      PanelSeparator {
        foreground: root.foreground
      }

      Row {
        width: parent.width
        spacing: Style.space(8)

        SpeedCard {
          width: (parent.width - Style.space(8)) / 2
          arrowText: "↓"
          titleText: "Входящая"
          rate: root.rxRate
          tint: root.rxColor
        }

        SpeedCard {
          width: (parent.width - Style.space(8)) / 2
          arrowText: "↑"
          titleText: "Исходящая"
          rate: root.txRate
          tint: root.txColor
        }
      }

      PanelSeparator {
        foreground: root.foreground
      }

      Text {
        textFormat: Text.PlainText
        text: "СЕТЕВОЙ ИНТЕРФЕЙС"
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        font.letterSpacing: 1.2
      }

      Column {
        id: optionsColumn
        width: parent.width
        spacing: Style.space(4)

        Repeater {
          model: root.interfaceOptions

          delegate: BorderSurface {
            id: optionRow
            required property var modelData
            readonly property bool selected: root.selectedInterface === String(modelData.value)

            width: optionsColumn.width
            height: optionInner.implicitHeight + Style.space(10)
            radius: Style.spacing.labelGap
            color: selected
              ? Style.selectedFillFor(root.foreground, root.accent)
              : (optionMouse.containsMouse ? Style.hoverFillFor(root.foreground, root.accent) : "transparent")
            borderSpec: selected ? Border.controlSpec("normal", root.foreground, root.accent) : Border.none()

            Row {
              id: optionInner
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              spacing: Style.space(8)

              Text {
                width: Style.space(14)
                horizontalAlignment: Text.AlignHCenter
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: optionRow.selected ? "✓" : ""
                color: optionRow.selected ? root.accent : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
              }

              Column {
                width: parent.width - Style.space(14) - parent.spacing
                spacing: Style.space(1)
                anchors.verticalCenter: parent.verticalCenter

                Row {
                  spacing: Style.space(6)

                  Text {
                    textFormat: Text.PlainText
                    text: optionRow.modelData.name
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                  }

                  Text {
                    visible: optionRow.modelData.isDefault === true
                    textFormat: Text.PlainText
                    text: "основной"
                    color: root.accent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: optionRow.modelData.detail
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }
            }

            MouseArea {
              id: optionMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.selectInterface(optionRow.modelData.value)
            }
          }
        }
      }

      PanelSeparator {
        foreground: root.foreground
      }

      Text {
        textFormat: Text.PlainText
        text: "ОФОРМЛЕНИЕ"
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        font.letterSpacing: 1.2
      }

      BorderSurface {
        id: dropToggleRow
        readonly property bool selected: root.dropEffect
        width: parent.width
        height: dropToggleInner.implicitHeight + Style.space(10)
        radius: Style.spacing.labelGap
        color: selected
          ? Style.selectedFillFor(root.foreground, root.accent)
          : (dropToggleMouse.containsMouse ? Style.hoverFillFor(root.foreground, root.accent) : "transparent")
        borderSpec: selected ? Border.controlSpec("normal", root.foreground, root.accent) : Border.none()

        Row {
          id: dropToggleInner
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(10)
          spacing: Style.space(8)

          Text {
            width: Style.space(14)
            horizontalAlignment: Text.AlignHCenter
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: dropToggleRow.selected ? "✓" : ""
            color: dropToggleRow.selected ? root.accent : root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            font.bold: true
          }

          Column {
            width: parent.width - Style.space(14) - parent.spacing
            spacing: Style.space(1)
            anchors.verticalCenter: parent.verticalCenter

            Text {
              textFormat: Text.PlainText
              text: "Эффект капли"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: dropToggleRow.selected
                ? "Стеклянный фон и линза для текста. Нажмите, чтобы выключить."
                : "Выключено: виджет без фона, как обычная иконка панели."
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
              lineHeight: 1.15
            }
          }
        }

        MouseArea {
          id: dropToggleMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.setDropEffect(!root.dropEffect)
        }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "Выбор интерфейса и оформления сохраняется в настройках виджета. ПКМ по виджету переключает интерфейс без открытия меню."
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
        lineHeight: 1.15
      }
    }
  }
}
