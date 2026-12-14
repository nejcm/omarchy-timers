import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  moduleName: "io.github.nejcm.timers"
  ipcTarget: "io.github.nejcm.timers"

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u{F051B}"
    tooltipText: strings.t("title")
    onPressed: function(mouseButton) { root.toggle() }
  }
}
