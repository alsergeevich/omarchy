import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Lives in the indicators' hidden zone (left of the clock on a horizontal
// bar) and toggles the bar's music visualizer. Third-party bar widgets only
// receive the generic bar facade, so this talks to the visualizer through its
// state file: the bar watches the same file and starts/stops cava.
BarIndicator {
  id: root

  property bool visualizerOn: false
  property bool visualizerAvailable: true

  readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/funtik-musicbar-enabled"

  active: false
  activeText: "󰝚"
  inactiveText: visualizerOn ? "󰝚" : "󰝛"
  activeTooltipText: ""

  inactiveTooltipText: {
    if (!visualizerAvailable) return "Светомузыка: cava не запущена — проверьте установку cava"
    return visualizerOn
      ? "Светомузыка: вкл — нажмите, чтобы выключить"
      : "Светомузыка: выкл — нажмите, чтобы включить"
  }

  function toggleVisualizer() {
    Quickshell.execDetached([
      "sh", "-c",
      'p="$1"; mkdir -p "$(dirname "$p")"; if [ "$(tr -d "[:space:]" < "$p" 2>/dev/null)" = "on" ]; then printf "off\\n" > "$p"; else printf "on\\n" > "$p"; fi',
      "sh", root.statePath
    ])
  }

  onPressed: function() {
    root.toggleVisualizer()
  }

  FileView {
    id: stateFile

    path: root.statePath
    watchChanges: true
    printErrors: false
    onLoaded: root.visualizerOn = String(text()).trim() === "on"
    onLoadFailed: root.visualizerOn = false
    onFileChanged: reload()
  }
}
