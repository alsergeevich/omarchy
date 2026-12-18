import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Workspaces overview: every workspace of this monitor as a tile, with its
// windows as chips. Click a tile (or press its number) to switch to it,
// click a chip to focus that window, or drag a chip onto another tile to
// move the window there.
BarWidget {
  id: root
  moduleName: "funtik.overview"

  property bool opened: false

  function open() { root.opened = true }
  function close() { root.opened = false }
  function togglePanel() { root.opened = !root.opened }

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // --- monitor / workspace ids (same block logic as funtik.workspaces) ----

  readonly property int slots: 10
  readonly property var monitor: {
    var window = root.QsWindow.window
    var screen = window ? window.screen : null
    return screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor
  }
  readonly property string monitorName: root.monitor ? root.monitor.name : ""

  property var blocks: ({})

  function readBlocks(text) {
    var next = {}
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      if (fields.length >= 3 && fields[1] !== "") next[fields[1]] = parseInt(fields[0], 10)
    }
    root.blocks = next
  }

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/monitors/workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readBlocks(text())
    onLoadFailed: root.readBlocks("")
  }

  function blockOf(id) { return Math.floor((id - 1) / root.slots) }
  function slotOf(id) { return (id - 1) % root.slots + 1 }

  function activeWorkspaceId() {
    return root.monitor && root.monitor.activeWorkspace ? root.monitor.activeWorkspace.id : -1
  }

  readonly property int block: {
    var block = root.blocks[root.monitorName]
    if (block !== undefined) return block
    var active = root.activeWorkspaceId()
    return active > 0 ? root.blockOf(active) : 0
  }

  function workspaceIds() {
    var base = root.block * root.slots
    var ids = [base + 1, base + 2, base + 3, base + 4, base + 5]
    var guests = []
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) {
      if (values[i].id <= 0) continue
      if (root.blockOf(values[i].id) === root.block) {
        if (ids.indexOf(values[i].id) === -1) ids.push(values[i].id)
      } else if (values[i].monitor && values[i].monitor.name === root.monitorName) {
        guests.push(values[i].id)
      }
    }
    ids.sort(function(a, b) { return a - b })
    guests.sort(function(a, b) { return a - b })
    return ids.concat(guests)
  }

  function focusWorkspace(id) {
    if (root.blockOf(id) === root.block)
      Hyprland.dispatch("o.workspaces.focus(" + root.slotOf(id) + ", \"" + root.monitorName + "\")")
    else
      Hyprland.dispatch("hl.dsp.focus({ workspace = \"" + id + "\" })")
  }

  // --- windows -------------------------------------------------------------

  function windowsOn(workspaceId) {
    var out = []
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var ws = toplevels[i].workspace
      var tl = toplevels[i].wayland
      if (!tl || !ws || ws.id !== workspaceId || tl.parent) continue
      out.push({
        address: String(toplevels[i].address || ""),
        appId: String(tl.appId || ""),
        title: String(tl.title || tl.appId || "")
      })
    }
    return out
  }

  function iconFor(appId) {
    var entry = appId ? DesktopEntries.heuristicLookup(appId) : null
    var candidates = entry && entry.icon ? [entry.icon] : [appId]
    for (var i = 0; i < candidates.length; i++) {
      var path = candidates[i] ? Quickshell.iconPath(candidates[i], true) : ""
      if (path) return path
    }
    return Quickshell.iconPath("application-x-executable", true)
  }

  function normalizeAddress(address) {
    var a = String(address || "").trim()
    if (a && a.indexOf("0x") !== 0) a = "0x" + a
    return /^0x[0-9a-f]+$/i.test(a) ? a : ""
  }

  function focusWindow(win) {
    if (!win) return
    root.close()
    var address = root.normalizeAddress(win.address)
    if (address) {
      Hyprland.dispatch("hl.dsp.focus({ window = \"address:" + address + "\" })")
      Hyprland.dispatch("hl.dsp.window.alter_zorder({ mode = \"top\", window = \"address:" + address + "\" })")
    }
  }

  function moveWindow(win, targetWorkspaceId) {
    var address = root.normalizeAddress(win && win.address)
    if (!address || !(targetWorkspaceId >= 1)) return
    Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + targetWorkspaceId + "\", window = \"address:" + address + "\" })")
  }

  // --- drag state ------------------------------------------------------------

  property var dragWin: null
  property point dragPoint: Qt.point(0, 0)
  property bool dragging: false
  property int hoverTile: -1

  function tileIdAt(point) {
    var count = tileRepeater.count
    for (var i = 0; i < count; i++) {
      var tile = tileRepeater.itemAt(i)
      if (!tile) continue
      var origin = tile.mapToItem(panel.contentItem, 0, 0)
      if (point.x >= origin.x && point.x <= origin.x + tile.width
          && point.y >= origin.y && point.y <= origin.y + tile.height)
        return tile.wsId
    }
    return -1
  }

  onOpenedChanged: {
    if (opened) {
      root.dragging = false
      root.dragWin = null
      root.hoverTile = -1
      Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    }
  }

  implicitWidth: root.barSize
  implicitHeight: root.barSize

  // The button: four squares, like the dock's apps button.
  Item {
    id: buttonFace
    anchors.centerIn: parent
    width: root.barSize
    height: root.barSize
    scale: buttonMouse.pressed ? 0.9 : 1

    Behavior on scale {
      NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
    }

    Grid {
      anchors.centerIn: parent
      columns: 2
      spacing: Style.space(3)

      Repeater {
        model: 4

        Rectangle {
          readonly property real sq: Style.space(6)
          width: sq
          height: sq
          radius: Math.max(1, sq * 0.25)
          color: root.opened ? Commons.Color.accent : root.foreground
          opacity: root.opened ? 1 : 0.75
        }
      }
    }

    MouseArea {
      id: buttonMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (root.bar) root.bar.showTooltip(buttonFace, Commons.I18n.language.indexOf("ru") === 0 ? "Обзор рабочих столов" : "Workspaces overview")
      onExited: if (root.bar) root.bar.hideTooltip(buttonFace)
      onClicked: root.togglePanel()
    }
  }

  // --- overview overlay ------------------------------------------------------

  OverlayWindow {
    id: panel
    shown: root.opened

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: root.close()
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true

      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
          root.close()
          event.accepted = true
        } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
          var ids = root.workspaceIds()
          var index = event.key - Qt.Key_1
          if (index < ids.length) {
            root.focusWorkspace(ids[index])
            root.close()
          }
          event.accepted = true
        }
      }
    }

    BorderSurface {
      id: card

      readonly property int cols: Math.min(3, Math.max(1, root.workspaceIds().length))
      readonly property int rows: Math.max(1, Math.ceil(root.workspaceIds().length / cols))
      readonly property int tileH: Style.space(250)
      readonly property int tileGap: Style.space(16)

      anchors.centerIn: parent
      width: Math.max(Style.space(360), Math.min(panel.width - Style.space(120), Style.space(1600)))
      height: header.implicitHeight + Style.space(14)
        + rows * tileH + (rows - 1) * tileGap + padding * 2
      radius: Style.cornerRadius
      color: Util.alpha(Commons.Color.popups.background, 0.78)
      border.color: Util.alpha(Commons.Color.foreground, 0.28)
      border.width: Math.max(1, Style.normalBorderWidth)
      padding: Style.spacing.popupPadding

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: root.close()
      }

      Column {
        x: card.contentLeftInset
        y: card.contentTopInset
        width: card.width - card.contentLeftInset - card.contentRightInset
        spacing: Style.space(14)

        Item {
          id: header
          width: parent.width
          implicitHeight: titleText.implicitHeight

          Text {
            id: titleText
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: Commons.I18n.language.indexOf("ru") === 0 ? "Рабочие столы" : "Workspaces"
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.bold: true
          }

          Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: Commons.I18n.language.indexOf("ru") === 0
              ? "Клик — перейти · перетаскивайте окна между столами · 1–9 — быстрый переход"
              : "Click to switch · drag windows between workspaces · 1–9 quick switch"
            color: Qt.darker(Commons.Color.popups.text, 1.4)
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }

        Grid {
          width: parent.width
          columns: card.cols
          spacing: card.tileGap

          Repeater {
            id: tileRepeater
            model: root.workspaceIds()

            Item {
              id: tile
              required property int modelData
              required property int index
              readonly property int wsId: modelData
              readonly property bool active: wsId === root.activeWorkspaceId()
              readonly property var wins: root.windowsOn(wsId)
              readonly property bool dropTarget: root.dragging && root.hoverTile === wsId

              width: (card.width - card.contentLeftInset - card.contentRightInset - (card.cols - 1) * card.tileGap) / card.cols
              height: card.tileH

              Rectangle {
                anchors.fill: parent
                radius: Style.cornerRadius
                color: Util.alpha(Commons.Color.popups.background, tile.active ? 0.95 : 0.55)
                border.color: tile.dropTarget ? Commons.Color.accent
                  : tile.active ? Util.alpha(Commons.Color.accent, 0.85)
                  : Util.alpha(Commons.Color.foreground, 0.28)
                border.width: tile.dropTarget || tile.active ? Math.max(2, Style.normalBorderWidth * 2) : Math.max(1, Style.normalBorderWidth)

                Behavior on border.color {
                  ColorAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic }
                }
              }

              MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (root.dragging) return
                  root.focusWorkspace(tile.wsId)
                  root.close()
                }
              }

              Column {
                anchors.fill: parent
                anchors.margins: Style.space(14)
                spacing: Style.space(10)

                Row {
                  width: parent.width
                  spacing: Style.space(8)

                  Text {
                    textFormat: Text.PlainText
                    text: String(root.slotOf(tile.wsId))
                    color: tile.active ? Commons.Color.accent : Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.title
                    font.bold: true
                  }

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: tile.active
                    textFormat: Text.PlainText
                    text: "●"
                    color: Commons.Color.accent
                    font.pixelSize: Style.font.caption
                  }

                  Item { width: 1; height: 1 }

                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: tile.wins.length > 0 ? Commons.I18n.formatNumber(tile.wins.length) : ""
                    color: Qt.darker(Commons.Color.popups.text, 1.4)
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                  }
                }

                Item {
                  id: listArea
                  width: parent.width
                  height: parent.height - y

                  Flickable {
                    id: flick
                    anchors.fill: parent
                    anchors.rightMargin: flick.contentHeight > flick.height ? Style.space(10) : 0
                    contentWidth: width
                    contentHeight: chipsColumn.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    interactive: false

                    Column {
                      id: chipsColumn
                      width: flick.width
                      spacing: Style.space(6)

                      Repeater {
                        model: tile.wins

                        Item {
                          id: chip
                          required property var modelData
                          property point pressPoint
                          property bool moved: false

                          width: parent.width
                          height: Style.space(36)

                          Rectangle {
                            anchors.fill: parent
                            radius: Style.cornerRadius
                            color: Util.alpha(Commons.Color.foreground, chipMouse.containsMouse ? 0.14 : 0.07)
                          }

                          Image {
                            anchors.left: parent.left
                            anchors.leftMargin: Style.space(8)
                            anchors.verticalCenter: parent.verticalCenter
                            width: Style.space(22)
                            height: Style.space(22)
                            sourceSize: Qt.size(44, 44)
                            source: root.iconFor(modelData.appId)
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                          }

                          Text {
                            anchors.left: parent.left
                            anchors.leftMargin: Style.space(38)
                            anchors.right: parent.right
                            anchors.rightMargin: Style.space(8)
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: modelData.title
                            color: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                            elide: Text.ElideRight
                          }

                          MouseArea {
                            id: chipMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            preventStealing: true
                            acceptedButtons: Qt.LeftButton
                            onPressed: function(event) {
                              chip.moved = false
                              chip.pressPoint = Qt.point(event.x, event.y)
                              root.dragWin = chip.modelData
                            }
                            onPositionChanged: function(event) {
                              if (!chipMouse.pressedButtons) return
                              var at = chip.mapToItem(panel.contentItem, event.x, event.y)
                              root.dragPoint = at
                              if (!root.dragging && Math.hypot(event.x - chip.pressPoint.x, event.y - chip.pressPoint.y) > Style.space(6)) {
                                root.dragging = true
                                chip.moved = true
                              }
                              if (root.dragging) root.hoverTile = root.tileIdAt(at)
                            }
                            onReleased: function(event) {
                              if (root.dragging) {
                                var target = root.tileIdAt(chip.mapToItem(panel.contentItem, event.x, event.y))
                                root.dragging = false
                                root.hoverTile = -1
                                if (target >= 1 && target !== tile.wsId)
                                  root.moveWindow(chip.modelData, target)
                              }
                              root.dragWin = null
                            }
                            onCanceled: {
                              root.dragging = false
                              root.hoverTile = -1
                              root.dragWin = null
                            }
                            onClicked: {
                              if (chip.moved) return
                              root.focusWindow(chip.modelData)
                            }
                          }
                        }
                      }
                    }
                  }

                  WheelHandler {
                    target: flick
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: function(event) {
                      var maxY = Math.max(0, flick.contentHeight - flick.height)
                      if (maxY <= 0) return
                      var delta = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y * 0.65
                      flick.contentY = Math.max(0, Math.min(maxY, flick.contentY - delta))
                    }
                  }

                  // Thin scrollbar shown only when the windows do not fit.
                  Item {
                    id: scrollbar
                    visible: flick.contentHeight > flick.height
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Style.space(4)

                    readonly property real maxY: Math.max(0, flick.contentHeight - flick.height)
                    readonly property real thumbH: Math.max(Style.space(24), height * flick.height / Math.max(flick.height, flick.contentHeight))

                    Rectangle {
                      anchors.fill: parent
                      radius: width / 2
                      color: Util.alpha(Commons.Color.foreground, 0.14)
                    }

                    Rectangle {
                      width: parent.width
                      height: scrollbar.thumbH
                      radius: width / 2
                      color: Util.alpha(Commons.Color.foreground, scrollMouse.containsMouse ? 0.55 : 0.35)
                      y: scrollbar.maxY > 0 ? (flick.contentY / scrollbar.maxY) * (scrollbar.height - height) : 0
                    }

                    MouseArea {
                      id: scrollMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      preventStealing: true
                      property real pressY: 0
                      property real startContentY: 0
                      onPressed: function(event) {
                        scrollMouse.pressY = event.y
                        scrollMouse.startContentY = flick.contentY
                      }
                      onPositionChanged: function(event) {
                        if (!scrollMouse.pressed) return
                        var maxY = Math.max(0, flick.contentHeight - flick.height)
                        var track = Math.max(1, scrollbar.height - scrollbar.thumbH)
                        flick.contentY = Math.max(0, Math.min(maxY, scrollMouse.startContentY + (event.y - scrollMouse.pressY) / track * maxY))
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }

    // The window being dragged, following the pointer.
    Item {
      visible: root.dragging && !!root.dragWin
      x: root.dragPoint.x - width / 2
      y: root.dragPoint.y - height / 2
      width: Style.space(180)
      height: Style.space(30)
      z: 100

      Rectangle {
        anchors.fill: parent
        radius: Style.cornerRadius
        color: Util.alpha(Commons.Color.popups.background, 0.92)
        border.color: Util.alpha(Commons.Color.accent, 0.85)
        border.width: Math.max(1, Style.normalBorderWidth)
      }

      Image {
        anchors.left: parent.left
        anchors.leftMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(18)
        height: Style.space(18)
        sourceSize: Qt.size(36, 36)
        source: root.dragWin ? root.iconFor(root.dragWin.appId) : ""
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
      }

      Text {
        anchors.left: parent.left
        anchors.leftMargin: Style.space(34)
        anchors.right: parent.right
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.dragWin ? root.dragWin.title : ""
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }
    }
  }
}
