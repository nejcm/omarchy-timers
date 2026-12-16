import QtQuick
import QtTest
import "../Model.js" as Model

TestCase {
  name: "Model"

  readonly property string home: "/home/u"
  readonly property string show: [
    "Id=a.timer",
    "Triggers=a.service",
    "Description=<img src=\"https://example.invalid/x\">",
    "UnitFileState=enabled",
    "ActiveState=active",
    "FragmentPath=/home/u/.config/systemd/user/a.timer",
    "NeedDaemonReload=no",
    "TimersCalendar={ OnCalendar=*-*-* 08:00:00 ; next_elapse=@1797292800 }",
    "TimersCalendar={ OnCalendar=Mon *-*-* 10:00:00 ; next_elapse=@1797292900 }",
    "TimersMonotonic={ OnBootUSec=5min ; next_elapse=0 }",
    "NextElapseUSecRealtime=@1797292800",
    "LastTriggerUSec=",
    "",
    "Id=a.service",
    "ActiveState=failed",
    "FragmentPath=/home/u/.config/systemd/user/a.service",
    "Result=exit-code",
    "ExecMainStatus=3",
    "ExecMainStartTimestamp=@100",
    "ExecMainExitTimestamp=@160",
    "",
    "Id=b.timer",
    "UnitFileState=disabled",
    "ActiveState=inactive",
    "FragmentPath=/usr/lib/systemd/user/b.timer",
    "",
    "Id=b.service",
    "LoadState=not-found",
    "Result=success",
    "ExecMainStartTimestamp=",
    ""
  ].join("\n")

  function test_parseList() {
    var json = JSON.stringify([
      { unit_file: "z.timer" }, { unit_file: "a.timer" }, { unit_file: "x@.timer" },
      { unit_file: "-x.timer" }, { unit_file: "x.service" }, {}
    ])
    compare(Model.parseList(json), ["a.timer", "z.timer"])
    compare(Model.parseList("not json"), [])
    var many = []
    for (var i = 0; i < 300; i++) many.push({ unit_file: "t" + i + ".timer" })
    compare(Model.parseList(JSON.stringify(many)).length, 200)
  }

  function test_parseShow() {
    var units = Model.parseShow(show)
    compare(Object.keys(units).sort(), ["a.service", "a.timer", "b.service", "b.timer"])
    compare(units["a.timer"].TimersCalendar.length, 2)
    compare(units["a.timer"].LastTriggerUSec, "")
    compare(units["b.service"].LoadState, "not-found")
    compare(Model.unixMs(""), 0)
    compare(Model.unixMs("@5"), 5000)
  }

  function test_jobs() {
    var jobs = Model.jobs(["a.timer", "b.timer", "gone.timer"], Model.parseShow(show), home)
    compare(jobs.length, 1)
    var job = jobs[0]
    compare(job.service, "a.service")
    verify(job.enabled)
    verify(job.failed)
    verify(!job.running)
    verify(!job.stale)
    verify(job.serviceOwned)
    compare(job.failure, "exit 3")
    compare(job.last, 100000)
    compare(job.duration, 60000)
    compare(job.exited, 160000)
    compare(job.description, "<img src=\"https://example.invalid/x\">")
  }

  function test_schedule() {
    compare(Model.schedule(Model.parseShow(show)["a.timer"]), "*-*-* 08:00:00, Mon *-*-* 10:00:00, OnBootSec=5min")
    compare(Model.schedule({ TimersMonotonic: ["{ OnUnitActiveUSec=1h ; next_elapse=0 }"] }), "OnUnitActiveSec=1h")
    compare(Model.schedule({}), "")
  }

  function test_relTime() {
    compare(Model.relTime(-45000), "45s")
    compare(Model.relTime(5 * 60000), "5m")
    compare(Model.relTime((2 * 60 + 49) * 60000), "2h 49m")
    compare(Model.relTime((3 * 24 + 1) * 3600000), "3d 1h")
  }

  function test_failText() {
    compare(Model.failText({ Result: "success" }), "")
    compare(Model.failText({}), "")
    compare(Model.failText({ Result: "exit-code", ExecMainStatus: "1" }), "exit 1")
    compare(Model.failText({ Result: "signal", ExecMainStatus: "9" }), "signal 9")
    compare(Model.failText({ Result: "timeout" }), "timeout")
  }

  function test_descriptionRendersInert() {
    var label = Qt.createQmlObject('import QtQuick; Text { textFormat: Text.PlainText }', this)
    label.text = Model.jobs(["a.timer"], Model.parseShow(show), home)[0].description
    compare(label.text, "<img src=\"https://example.invalid/x\">")
    verify(label.lineCount === 1 && label.implicitWidth > 100)
    label.destroy()
  }

  function test_rejectsUnsafeNames() {
    var bad = ["-x.timer", "a b.timer", "a;b.timer", "../x.timer", "x/y.timer", "x@.timer", "x.service", "<b>.timer", "", ".timer"]
    for (var i = 0; i < bad.length; i++) verify(!Model.isTimer(bad[i]), bad[i])
    verify(Model.isTimer("feed-digest.timer"))
    verify(Model.isService("feed-digest.service"))
    verify(!Model.isService("-x.service"))
  }

  function test_command() {
    var jobs = Model.jobs(["a.timer"], Model.parseShow(show), home)
    compare(Model.command("enable", "a.timer", jobs, home), ["systemctl", "--user", "enable", "--now", "--", "a.timer"])
    compare(Model.command("disable", "a.timer", jobs, home), ["systemctl", "--user", "disable", "--now", "--", "a.timer"])
    compare(Model.command("run", "a.timer", jobs, home), ["systemctl", "--user", "start", "--no-block", "--", "a.service"])
    compare(Model.command("logs", "a.timer", jobs, home),
      ["omarchy-launch-tui", "--app-id=io.github.nejcm.timers.logs", "env", "SYSTEMD_LESS=RSXMK", "journalctl", "--user", "-u", "a.service", "-n", "500", "-e"])
    compare(Model.command("edit", "a.timer", jobs, home),
      ["omarchy-launch-editor", "/home/u/.config/systemd/user/a.timer", "/home/u/.config/systemd/user/a.service"])
    compare(Model.command("reload", "", jobs, home), ["systemctl", "--user", "daemon-reload"])
    compare(Model.command("restart", "", jobs, home), null)
    jobs[0].stale = true
    compare(Model.command("restart", "", jobs, home), ["systemctl", "--user", "try-restart", "--", "a.timer"])
  }

  function test_commandRefuses() {
    var jobs = Model.jobs(["a.timer"], Model.parseShow(show), home)
    compare(Model.command("enable", "b.timer", jobs, home), null)
    compare(Model.command("enable", "-x.timer", [{ unit: "-x.timer", service: "x.service", owned: true }], home), null)
    compare(Model.command("run", "c.timer", [{ unit: "c.timer", service: "-c.service", owned: true }], home), null)
    compare(Model.command("run", "c.timer", [{ unit: "c.timer", service: "c.service", owned: false }], home), null)
    compare(Model.command("edit", "a.timer", jobs, ""), null)
    compare(Model.command("bogus", "a.timer", jobs, home), null)
  }

  function test_showCommand() {
    var jobs = [{ unit: "a.timer", service: "custom.service" }]
    var argv = Model.showCommand(["a.timer", "b.timer"], jobs)
    compare(argv.slice(-5), ["--", "a.timer", "b.timer", "custom.service", "b.service"])
  }
}
