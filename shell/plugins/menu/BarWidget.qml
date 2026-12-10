import QtQuick
import qs.Ui

BarWidget {
  id: root
  moduleName: "nomarchy.menu"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\ue900"
    fontFamily: "nomarchy"
    onPressed: function(button) {
      if (!root.bar) return
      if (button === Qt.RightButton) root.bar.run("xdg-terminal-exec")
      else root.bar.run("nomarchy-shell shell toggle nomarchy.menu '{\"menu\":\"root\"}'")
    }
  }
}
