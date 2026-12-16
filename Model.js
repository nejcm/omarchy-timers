.pragma library

var MAX_TIMERS = 200
var PROPS = "Id,Description,LoadState,UnitFileState,ActiveState,FragmentPath,Triggers,TimersCalendar,TimersMonotonic,NextElapseUSecRealtime,LastTriggerUSec,NeedDaemonReload,Result,ExecMainCode,ExecMainStatus,ExecMainStartTimestamp,ExecMainExitTimestamp"
var LIST_COMMAND = ["systemctl", "--user", "list-unit-files", "--type=timer", "--output=json", "--no-pager"]
var REPEATED_KEYS = ["TimersCalendar", "TimersMonotonic"]
var TIMER_RE = /^[A-Za-z0-9][A-Za-z0-9_.:-]*\.timer$/
var SERVICE_RE = /^[A-Za-z0-9][A-Za-z0-9_.:-]*\.service$/
var LOGS_APP_ID = "io.github.nejcm.timers.logs"

function isTimer(name) {
  return typeof name === "string" && name.length <= 255 && TIMER_RE.test(name)
}

function isService(name) {
  return typeof name === "string" && name.length <= 255 && SERVICE_RE.test(name)
}

function parseList(text) {
  var entries
  try { entries = JSON.parse(text) } catch (e) { return [] }
  if (!Array.isArray(entries)) return []
  var names = []
  for (var i = 0; i < entries.length && names.length < MAX_TIMERS; i++) {
    var name = entries[i] && entries[i].unit_file
    if (isTimer(name)) names.push(name)
  }
  return names.sort()
}

function parseShow(text) {
  var units = {}
  var blocks = String(text || "").split(/\n\s*\n/)
  for (var b = 0; b < blocks.length; b++) {
    var unit = {}
    for (var k = 0; k < REPEATED_KEYS.length; k++) unit[REPEATED_KEYS[k]] = []
    var lines = blocks[b].split("\n")
    for (var i = 0; i < lines.length; i++) {
      var eq = lines[i].indexOf("=")
      if (eq <= 0) continue
      var key = lines[i].slice(0, eq)
      var value = lines[i].slice(eq + 1)
      if (REPEATED_KEYS.indexOf(key) >= 0) unit[key].push(value)
      else unit[key] = value
    }
    if (unit.Id) units[unit.Id] = unit
  }
  return units
}

function showCommand(timers, previousJobs) {
  var services = []
  for (var i = 0; i < timers.length; i++) services.push(serviceFor(timers[i], previousJobs))
  return ["systemctl", "--user", "show", "--timestamp=unix", "-p", PROPS, "--"].concat(timers, services)
}

function serviceFor(timer, jobList) {
  var job = findJob(jobList, timer)
  return job && isService(job.service) ? job.service : timer.slice(0, -".timer".length) + ".service"
}

function findJob(jobList, unit) {
  for (var i = 0; i < (jobList || []).length; i++) if (jobList[i].unit === unit) return jobList[i]
  return null
}

function unixMs(value) {
  var match = /^@(\d+)$/.exec(String(value || ""))
  return match ? Number(match[1]) * 1000 : 0
}

function userUnitPath(home, unit) {
  return home + "/.config/systemd/user/" + unit
}

function jobs(timers, units, home) {
  var result = []
  for (var i = 0; i < timers.length; i++) {
    var name = timers[i]
    var timer = units[name]
    if (!timer || timer.FragmentPath !== userUnitPath(home, name)) continue
    var triggered = String(timer.Triggers || "").split(" ")[0]
    var service = triggered || name.slice(0, -".timer".length) + ".service"
    var svc = units[service] || {}
    var serviceState = svc.ActiveState || ""
    var started = unixMs(svc.ExecMainStartTimestamp)
    var exited = unixMs(svc.ExecMainExitTimestamp)
    result.push({
      unit: name,
      service: service,
      description: String(timer.Description || name),
      enabled: timer.UnitFileState === "enabled",
      active: timer.ActiveState === "active",
      running: ["active", "activating", "deactivating", "reloading"].indexOf(serviceState) >= 0,
      failed: !!svc.Result && svc.Result !== "success",
      failure: failText(svc),
      stale: timer.NeedDaemonReload === "yes" || svc.NeedDaemonReload === "yes",
      serviceOwned: svc.FragmentPath === userUnitPath(home, service),
      owned: true,
      schedule: schedule(timer),
      next: unixMs(timer.NextElapseUSecRealtime),
      last: unixMs(timer.LastTriggerUSec) || started,
      exited: exited,
      duration: started && exited >= started ? exited - started : 0
    })
  }
  return result
}

function schedule(timer) {
  var parts = []
  var calendars = timer.TimersCalendar || []
  for (var i = 0; i < calendars.length; i++) {
    var calendar = /OnCalendar=(.*?) ;/.exec(calendars[i])
    if (calendar) parts.push(calendar[1])
  }
  var monotonic = timer.TimersMonotonic || []
  for (var j = 0; j < monotonic.length; j++) {
    var spec = /\{ (On\w+)USec=(.*?) ;/.exec(monotonic[j])
    if (spec) parts.push(spec[1] + "Sec=" + spec[2])
  }
  return parts.join(", ")
}

function relTime(ms) {
  var seconds = Math.round(Math.abs(ms) / 1000)
  if (seconds < 60) return seconds + "s"
  var minutes = Math.floor(seconds / 60)
  if (minutes < 60) return minutes + "m"
  var hours = Math.floor(minutes / 60)
  if (hours < 24) return hours + "h " + (minutes % 60) + "m"
  return Math.floor(hours / 24) + "d " + (hours % 24) + "h"
}

function failText(svc) {
  var result = svc && svc.Result
  if (!result || result === "success") return ""
  if (result === "exit-code") return "exit " + svc.ExecMainStatus
  if (result === "signal" || result === "core-dump") return result + " " + svc.ExecMainStatus
  return result
}

function isActionable(job) {
  return !!job && job.owned === true && isTimer(job.unit) && isService(job.service)
}

// The only place argv for an action is built; null means refuse.
function command(action, unit, jobList, home) {
  if (action === "reload") return ["systemctl", "--user", "daemon-reload"]
  if (action === "restart") {
    var stale = (jobList || []).filter(function(j) { return j.stale && isActionable(j) }).map(function(j) { return j.unit })
    return stale.length ? ["systemctl", "--user", "try-restart", "--"].concat(stale) : null
  }
  if (!isTimer(unit)) return null
  var job = findJob(jobList, unit)
  if (!isActionable(job)) return null
  switch (action) {
  case "enable": return ["systemctl", "--user", "enable", "--now", "--", unit]
  case "disable": return ["systemctl", "--user", "disable", "--now", "--", unit]
  case "run": return ["systemctl", "--user", "start", "--no-block", "--", job.service]
  // Default SYSTEMD_LESS has F, which quits on a short log and closes the window.
  case "logs": return ["omarchy-launch-tui", "--app-id=" + LOGS_APP_ID, "env", "SYSTEMD_LESS=RSXMK", "journalctl", "--user", "-u", job.service, "-n", "500", "-e"]
  case "edit":
    if (!/^\/./.test(String(home || ""))) return null
    var paths = [userUnitPath(home, unit)]
    if (job.serviceOwned) paths.push(userUnitPath(home, job.service))
    return ["omarchy-launch-editor"].concat(paths)
  }
  return null
}
