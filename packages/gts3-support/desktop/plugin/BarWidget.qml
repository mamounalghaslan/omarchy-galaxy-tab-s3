import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Ui

// Three buttons wide enough for a finger: on-screen keyboard, rotation lock, close window.
BarWidget {
  id: root
  moduleName: "gts3.touch"
  implicitWidth: buttons.implicitWidth
  implicitHeight: buttons.implicitHeight

  // 44 logical pixels, about 8 mm on this screen
  readonly property int target: 44
  readonly property var toplevel: ToplevelManager.activeToplevel
  property bool rotationLocked: false

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/gts3/rotation-locked"
    watchChanges: true
    printErrors: false
    onLoaded: root.rotationLocked = true
    onLoadFailed: root.rotationLocked = false
    onFileChanged: reload()
  }

  Grid {
    id: buttons
    columns: root.vertical ? 1 : 3

    WidgetButton {
      bar: root.bar
      fixedWidth: root.vertical ? -1 : root.target
      fixedHeight: root.vertical ? root.target : -1
      text: "󰌌"
      tooltipText: strings.t("keyboard")
      onPressed: root.bar.run("gts3-osk toggle")
    }
    WidgetButton {
      bar: root.bar
      fixedWidth: root.vertical ? -1 : root.target
      fixedHeight: root.vertical ? root.target : -1
      text: root.rotationLocked ? "󰑸" : "󰑵"
      tooltipText: strings.t(root.rotationLocked ? "rotation.follow" : "rotation.lock")
      onPressed: {
        root.rotationLocked = !root.rotationLocked
        root.bar.run("gts3-rotate toggle-lock")
      }
    }
    WidgetButton {
      bar: root.bar
      fixedWidth: root.vertical ? -1 : root.target
      fixedHeight: root.vertical ? root.target : -1
      text: "󰅖"
      dimmed: !root.toplevel
      pressable: !!root.toplevel
      tooltipText: strings.t("close")
      onPressed: if (root.toplevel) root.toplevel.close()
    }
  }
}
