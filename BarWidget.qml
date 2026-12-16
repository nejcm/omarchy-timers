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
  property string busyUnit: ""
  property string actionError: ""
  property var pendingCommands: []

  property var seenFailures: ({})

  readonly property int failedCount: jobs.filter(function(j) { return j.failed }).length
  readonly property bool unseenFailure: jobs.some(function(j) { return j.failed && seenFailures[j.unit] !== j.exited })
  readonly property bool anyRunning: jobs.some(function(j) { return j.running })
  readonly property bool anyStale: jobs.some(function(j) { return j.stale })
  readonly property int offCount: jobs.filter(function(j) { return !j.enabled }).length
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function refresh() {
    if (listProc.running || showProc.running || actionProc.running) return
    listProc.running = true
  }

  function act(action, unit) {
    var argv = Model.command(action, unit, jobs, home)
    if (argv) runCommands([argv], unit)
  }

  function applyChanges() {
    runCommands([Model.command("reload", "", jobs, home), Model.command("restart", "", jobs, home)].filter(Boolean), "")
  }

  function runCommands(commands, unit) {
    if (actionProc.running || commands.length === 0) return
    busyUnit = unit
    actionError = ""
    pendingCommands = commands.slice(1)
    actionProc.command = commands[0]
    actionProc.running = true
  }

  function launch(action, unit) {
    var argv = Model.command(action, unit, jobs, home)
    if (!argv) return
    Quickshell.execDetached(argv)
    close()
  }

  function toggleJob(job) {
    act(job.enabled ? "disable" : "enable", job.unit)
  }

  function cursorJob() {
    return cursor >= 0 && cursor < jobs.length ? jobs[cursor] : null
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
    if (job.stale) return strings.t("stale")
    if (!job.enabled) return strings.t("off")
    if (!job.active) return strings.t("stopped")
    return ""
  }

  function markSeen() {
    var seen = {}
    jobs.forEach(function(j) { if (j.failed) seen[j.unit] = j.exited })
    seenFailures = seen
  }

  onJobsChanged: if (opened) markSeen()

  onOpenedChanged: if (opened) {
    cursor = -1
    markSeen()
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

  Process {
    id: actionProc
    stderr: StdioCollector { id: actionStderr }
    onExited: function(exitCode) {
      if (exitCode !== 0) root.actionError = actionStderr.text.trim().split("\n")[0] || strings.t("actionFailed")
      if (exitCode === 0 && root.pendingCommands.length > 0) {
        actionProc.command = root.pendingCommands.shift()
        actionProc.running = true
        return
      }
      root.pendingCommands = []
      root.busyUnit = ""
      root.refresh()
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u{F051B}"
    active: root.unseenFailure || root.anyRunning || root.offCount > 0
    activeColor: root.unseenFailure ? (root.bar ? root.bar.urgent : Commons.Color.urgent)
               : root.anyRunning ? Commons.Color.warning
               : Commons.Color.accent
    tooltipText: [
      strings.tn("summary.timers", root.jobs.length).arg(root.jobs.length),
      root.offCount ? strings.tn("summary.off", root.offCount).arg(root.offCount) : "",
      root.failedCount ? strings.tn("summary.failed", root.failedCount).arg(root.failedCount) : ""
    ].filter(Boolean).join(" · ")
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
    contentWidth: panel.fittedContentWidth(Style.space(460))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(560))

    content: PanelKeyCatcher {
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onMoveRequested: function(dx, dy) { root.moveCursor(dy) }
      onActivateRequested: if (root.cursorJob()) root.toggleJob(root.cursorJob())
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "r" || t === "R") root.refresh()
        else if ((t === "s" || t === "S") && root.cursorJob() && !root.cursorJob().running) root.act("run", root.cursorJob().unit)
        else if ((t === "l" || t === "L") && root.cursorJob()) root.launch("logs", root.cursorJob().unit)
        else if ((t === "e" || t === "E") && root.cursorJob()) root.launch("edit", root.cursorJob().unit)
      }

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
              fontSize: Style.font.title
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Button {
              visible: root.anyStale
              text: strings.t("apply")
              iconText: "\u{F0453}"
              bordered: true
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              enabled: !actionProc.running
              onClicked: root.applyChanges()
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
            visible: root.actionError !== ""
            width: parent.width
            text: root.actionError
            color: Commons.Color.urgent
            font.pixelSize: Style.font.caption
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
    readonly property bool busy: root.busyUnit === job.unit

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

      Rectangle {
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: Style.space(8)
        implicitHeight: implicitWidth
        radius: width / 2
        color: row.job.failed ? Commons.Color.urgent
             : row.job.running ? Commons.Color.warning
             : row.job.enabled ? Commons.Color.accent
             : Commons.Color.muted
      }

      ColumnLayout {
        id: rowContent
        Layout.fillWidth: true
        Layout.preferredWidth: 0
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

      PanelActionButton {
        Layout.alignment: Qt.AlignVCenter
        iconText: "\u{F03EB}"
        tooltipText: strings.t("edit")
        foreground: root.foreground
        fontFamily: root.fontFamily
        onClicked: root.launch("edit", row.job.unit)
      }

      PanelActionButton {
        Layout.alignment: Qt.AlignVCenter
        iconText: "\u{F09ED}"
        tooltipText: strings.t("logs")
        foreground: root.foreground
        fontFamily: root.fontFamily
        onClicked: root.launch("logs", row.job.unit)
      }

      PanelActionButton {
        Layout.alignment: Qt.AlignVCenter
        iconText: "\u{F040A}"
        tooltipText: strings.t("runNow")
        foreground: root.foreground
        fontFamily: root.fontFamily
        enabled: !row.job.running && !row.busy
        opacity: enabled ? 1 : 0.4
        onClicked: root.act("run", row.job.unit)
      }

      ToggleSwitch {
        Layout.alignment: Qt.AlignVCenter
        checked: row.job.enabled
        busy: row.busy
        foreground: root.foreground
        onToggled: if (!row.busy) root.toggleJob(row.job)
      }
    }
  }
}
