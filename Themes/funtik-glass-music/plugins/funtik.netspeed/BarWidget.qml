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
      + "  ·  ЛКМ — интерфейс, ПКМ — сменить"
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

  function selectInterface(name) {
    var value = String(name || "")
    root.opened = false
    if (value === root.selectedInterface) return

    root.selectedInterface = value
    var entry = { id: root.moduleName || "funtik.netspeed" }
    if (root.settings) {
      for (var key in root.settings) {
        if (key !== "id" && key !== "interface") entry[key] = root.settings[key]
      }
    }
    entry["interface"] = value

    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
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

  // A water droplet resting on the glass bar: no outline at all, just a soft
  // shadow, a translucent glassy body, a diffuse inner sheen and caustic,
  // plus two liquid specular glints. The rate labels float above it.
  component DropletBackdrop: Item {
    id: drop

    readonly property real pad: 0.8
    readonly property color glintColor: "#f4fcff"

    function n(value) {
      return Math.round(value * 100) / 100
    }

    // Horizontal water drop: a round, heavy head on the left that swells
    // above and below the text, tapering into a smaller rounded tail.
    function outline(dy) {
      var w = Math.max(1, drop.width)
      var h = Math.max(1, drop.height)
      var p = drop.pad
      var l = p
      var r = w - p
      var cy = h / 2
      var ty = p + dy
      var by = h - p + dy
      var tx = w * 0.30
      var bx = w * 0.34
      var tailR = h * 0.23
      var tailCy = cy + 0.3 + dy
      var tailX = r - tailR
      var k = 0.5523

      function pt(x, y) {
        return drop.n(x) + " " + drop.n(y)
      }

      // A full head on the left (peak at .30w) that slopes down into a much
      // smaller rounded tail, so the silhouette reads as a horizontal bead,
      // not a capsule.
      return "M " + pt(l, cy)
        + " C " + pt(l, cy - h * 0.32) + " " + pt(w * 0.12, ty) + " " + pt(tx, ty)
        + " C " + pt(w * 0.50, ty) + " " + pt(tailX - tailR * 3.0, tailCy - tailR) + " " + pt(tailX, tailCy - tailR)
        + " C " + pt(tailX + tailR * k, tailCy - tailR) + " " + pt(r, tailCy - tailR * k) + " " + pt(r, tailCy)
        + " C " + pt(r, tailCy + tailR * k) + " " + pt(tailX + tailR * k, tailCy + tailR) + " " + pt(tailX, tailCy + tailR)
        + " C " + pt(w * 0.84, tailCy + tailR) + " " + pt(w * 0.60, by) + " " + pt(bx, by)
        + " C " + pt(w * 0.14, by) + " " + pt(l, cy + h * 0.34) + " " + pt(l, cy)
        + " Z"
    }

    function sheen() {
      var w = Math.max(1, drop.width)
      var h = Math.max(1, drop.height)

      function pt(x, y) {
        return drop.n(x) + " " + drop.n(y)
      }

      return "M " + pt(w * 0.075, h * 0.40)
        + " C " + pt(w * 0.09, h * 0.19) + " " + pt(w * 0.21, h * 0.08) + " " + pt(w * 0.38, h * 0.085)
    }

    // Bright refraction along the upper-left curve, like the white rim in a
    // photographed water bead.
    function topRim() {
      var w = Math.max(1, drop.width)
      var h = Math.max(1, drop.height)

      function pt(x, y) {
        return drop.n(x) + " " + drop.n(y)
      }

      return "M " + pt(w * 0.064, h * 0.55)
        + " C " + pt(w * 0.06, h * 0.28) + " " + pt(w * 0.17, h * 0.095) + " " + pt(w * 0.31, h * 0.072)
        + " C " + pt(w * 0.385, h * 0.064) + " " + pt(w * 0.45, h * 0.115) + " " + pt(w * 0.50, h * 0.19)
    }

    function glint() {
      var w = Math.max(1, drop.width)
      var h = Math.max(1, drop.height)

      function pt(x, y) {
        return drop.n(x) + " " + drop.n(y)
      }

      return "M " + pt(w * 0.08, h * 0.40)
        + " C " + pt(w * 0.105, h * 0.185) + " " + pt(w * 0.21, h * 0.078) + " " + pt(w * 0.33, h * 0.068)
    }

    // Light concentrated along the belly and up around the tail.
    function caustic() {
      var w = Math.max(1, drop.width)
      var h = Math.max(1, drop.height)

      function pt(x, y) {
        return drop.n(x) + " " + drop.n(y)
      }

      return "M " + pt(w * 0.10, h * 0.62)
        + " C " + pt(w * 0.13, h * 0.83) + " " + pt(w * 0.25, h * 0.955) + " " + pt(w * 0.40, h * 0.955)
        + " C " + pt(w * 0.53, h * 0.955) + " " + pt(w * 0.64, h * 0.90) + " " + pt(w * 0.72, h * 0.81)
    }

    function tailRim() {
      var w = Math.max(1, drop.width)
      var h = Math.max(1, drop.height)

      function pt(x, y) {
        return drop.n(x) + " " + drop.n(y)
      }

      return "M " + pt(w * 0.93, h * 0.34)
        + " C " + pt(w * 0.985, h * 0.44) + " " + pt(w * 0.985, h * 0.56) + " " + pt(w * 0.93, h * 0.67)
    }

    // Deep-blue thickness tucked into the lower curve of the drop.
    function innerShade() {
      var w = Math.max(1, drop.width)
      var h = Math.max(1, drop.height)

      function pt(x, y) {
        return drop.n(x) + " " + drop.n(y)
      }

      return "M " + pt(w * 0.075, h * 0.55)
        + " C " + pt(w * 0.09, h * 0.76) + " " + pt(w * 0.20, h * 0.895) + " " + pt(w * 0.36, h * 0.90)
        + " C " + pt(w * 0.49, h * 0.903) + " " + pt(w * 0.60, h * 0.86) + " " + pt(w * 0.69, h * 0.78)
    }

    opacity: root.opened ? 1.0 : (button.tooltipHovered ? 1.0 : 0.94)

    Behavior on opacity {
      NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
    }

    // Soft contact shadow lifts the bead off the glass, weighted down-right.
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      antialiasing: true
      layer.enabled: true
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.72
        blurMax: 14
      }

      ShapePath {
        fillColor: Util.alpha("#02101a", 0.54)
        strokeWidth: 0
        PathSvg { path: drop.outline(1.5) }
      }
    }

    // Bright, clear glass body: light enters at the top, turns cool blue
    // through the middle and deepens into a slate-blue lower rim.
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      antialiasing: true
      layer.enabled: true
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.16
        blurMax: 6
      }

      ShapePath {
        strokeWidth: 0
        fillGradient: LinearGradient {
          x1: 0
          y1: 0
          x2: 0
          y2: drop.height

          GradientStop { position: 0.0; color: Util.alpha("#f4fcff", 0.49) }
          GradientStop { position: 0.16; color: Util.alpha("#b4e4f6", 0.35) }
          GradientStop { position: 0.42; color: Util.alpha(root.accent, 0.14) }
          GradientStop { position: 0.64; color: Util.alpha("#6fb8e3", 0.13) }
          GradientStop { position: 0.84; color: Util.alpha("#3f7ca6", 0.27) }
          GradientStop { position: 0.95; color: Util.alpha("#1a4968", 0.45) }
          GradientStop { position: 1.0; color: Util.alpha("#0c2438", 0.54) }
        }
        PathSvg { path: drop.outline(0) }
      }
    }

    // Deep-blue thickness gathered inside the lower curve.
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      antialiasing: true
      layer.enabled: true
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.36
        blurMax: 8
      }

      ShapePath {
        fillColor: "transparent"
        strokeColor: Util.alpha("#123650", 0.46)
        strokeWidth: 2.8
        capStyle: ShapePath.RoundCap
        PathSvg { path: drop.innerShade() }
      }
    }

    // Diffuse reflections: a broad bloom behind the top rim and belly light.
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      antialiasing: true
      layer.enabled: true
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.55
        blurMax: 12
      }

      ShapePath {
        fillColor: "transparent"
        strokeColor: Util.alpha("#ffffff", 0.32)
        strokeWidth: 5.0
        capStyle: ShapePath.RoundCap
        PathSvg { path: drop.topRim() }
      }

      ShapePath {
        fillColor: "transparent"
        strokeColor: Util.alpha("#b4e4f6", 0.40)
        strokeWidth: 4.6
        capStyle: ShapePath.RoundCap
        PathSvg { path: drop.caustic() }
      }
    }

    // Crisp liquid reflections: white rim, hot glint core, bright belly
    // caustic and a short gleam wrapping the tail.
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      antialiasing: true
      layer.enabled: true
      layer.smooth: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.12
        blurMax: 4
      }

      ShapePath {
        fillColor: "transparent"
        strokeColor: Util.alpha("#ffffff", 0.88)
        strokeWidth: 2.1
        capStyle: ShapePath.RoundCap
        PathSvg { path: drop.topRim() }
      }

      ShapePath {
        fillColor: "transparent"
        strokeColor: Util.alpha("#ffffff", 0.95)
        strokeWidth: 1.6
        capStyle: ShapePath.RoundCap
        PathSvg { path: drop.glint() }
      }

      ShapePath {
        fillColor: "transparent"
        strokeColor: Util.alpha("#f0fbff", 0.82)
        strokeWidth: 1.8
        capStyle: ShapePath.RoundCap
        PathSvg { path: drop.caustic() }
      }

      ShapePath {
        fillColor: "transparent"
        strokeColor: Util.alpha("#eaf8ff", 0.62)
        strokeWidth: 1.45
        capStyle: ShapePath.RoundCap
        PathSvg { path: drop.tailRim() }
      }
    }

    // Glossy specular blobs: the room reflected on the rounded water skin.
    Rectangle {
      x: drop.width * 0.435
      y: drop.height * 0.102
      width: 11.5
      height: 3.2
      radius: height / 2
      rotation: 9
      color: Util.alpha("#ffffff", 0.68)
      antialiasing: true
      layer.enabled: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.16
        blurMax: 4
      }
    }

    Rectangle {
      x: drop.width * 0.055
      y: drop.height * 0.37
      width: 3.4
      height: 5.2
      radius: width / 2
      rotation: -28
      color: Util.alpha("#ffffff", 0.62)
      antialiasing: true
      layer.enabled: true
      layer.effect: MultiEffect {
        blurEnabled: true
        blur: 0.14
        blurMax: 4
      }
    }
  }

  DropletBackdrop {
    id: widgetBackground
    visible: !root.vertical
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
    visible: !root.vertical
    anchors.fill: parent
    layer.enabled: !root.vertical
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

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: "Выбор интерфейса сохраняется в настройках виджета. ПКМ по виджету переключает его без открытия меню."
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
        lineHeight: 1.15
      }
    }
  }
}
