import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "io.github.nejcm.timers"
  ipcTarget: "io.github.nejcm.timers"

  readonly property string home: Quickshell.env("HOME") || ""
  property var timers: []
  property var jobs: []
  property real now: Date.now()
  property int cursor: -1

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function refresh() {
    if (listProc.running || showProc.running) return
    listProc.running = true
  }

  function moveCursor(dy) {
    if (jobs.length === 0) return
    cursor = Math.max(0, Math.min(jobs.length - 1, cursor + dy))
  }

  function whenText(job) {
    var parts = []
    if (job.schedule) parts.push(job.schedule)
    if (job.next) parts.push(strings.t("next").arg(Model.relTime(job.next - now)))
    if (job.last) parts.push(strings.t("last").arg(Model.relTime(now - job.last)))
    if (job.duration) parts.push(strings.t("took").arg(Model.relTime(job.duration)))
    return parts.join(" · ")
  }

  function statusText(job) {
    if (job.running) return strings.t("running")
    if (job.failed) return strings.t("failed").arg(job.failure)
    if (!job.enabled) return strings.t("off")
    if (!job.active) return strings.t("stopped")
    return ""
  }

  onOpenedChanged: if (opened) {
    cursor = -1
    refresh()
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Timer {
    interval: root.opened ? 5000 : 60000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Process {
    id: listProc
    command: Model.LIST_COMMAND
    stdout: StdioCollector {
      onStreamFinished: {
        if (text.trim() === "") return
        root.timers = Model.parseList(text)
        if (root.timers.length === 0) {
          root.jobs = []
          return
        }
        showProc.command = Model.showCommand(root.timers, root.jobs)
        showProc.running = true
      }
    }
  }

  Process {
    id: showProc
    stdout: StdioCollector {
      onStreamFinished: {
        if (text.trim() === "") return
        root.now = Date.now()
        root.jobs = Model.jobs(root.timers, Model.parseShow(text), root.home)
      }
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u{F051B}"
    tooltipText: strings.t("title")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.refresh()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(560))

    content: PanelKeyCatcher {
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onMoveRequested: function(dx, dy) { root.moveCursor(dy) }
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) { if (t === "r" || t === "R") root.refresh() }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: flick.width
          spacing: Style.space(8)

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            PanelSectionHeader {
              Layout.fillWidth: true
              text: strings.t("title")
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            PanelActionButton {
              iconText: "\u{F0450}"
              tooltipText: strings.t("refresh")
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.refresh()
            }
          }

          PlainLabel {
            visible: root.jobs.length === 0
            width: parent.width
            text: strings.t("empty")
            color: root.dim
            horizontalAlignment: Text.AlignHCenter
          }

          Repeater {
            model: root.jobs
            JobRow {
              required property var modelData
              required property int index
              width: column.width
              job: modelData
              rowIndex: index
            }
          }
        }
      }
    }
  }

  component PlainLabel: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component JobRow: CursorSurface {
    id: row
    property var job: ({})
    property int rowIndex: 0
    readonly property string status: root.statusText(job)

    hasCursor: root.cursor === rowIndex
    foreground: root.foreground
    implicitHeight: rowContent.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onEntered: root.cursor = row.rowIndex
    }

    RowLayout {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(8)

      ColumnLayout {
        id: rowContent
        Layout.fillWidth: true
        spacing: Style.space(1)

        PlainLabel {
          Layout.fillWidth: true
          text: row.job.description
        }

        PlainLabel {
          Layout.fillWidth: true
          text: root.whenText(row.job)
          color: root.dim
          font.pixelSize: Style.font.caption
        }

        PlainLabel {
          Layout.fillWidth: true
          visible: row.status !== ""
          text: row.status
          color: row.job.failed ? Commons.Color.urgent : root.dim
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
