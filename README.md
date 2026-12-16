# Timers

Omarchy bar widget for systemd user timers in `~/.config/systemd/user`. No helper scripts, no dependencies: QML `Process` calls plus one JavaScript file.

## Features

- On/off switch per timer (`enable --now` / `disable --now`)
- Run now (`start --no-block` on the triggered service), disabled while it runs
- Edit the `.timer` (and its `.service` when it lives in `~/.config`) with `omarchy-launch-editor`
- Logs: last 500 journal lines in a terminal
- Each row: description, schedule, next and last run, last run duration, running, failed (exit code or signal), off, enabled but stopped, changed but not applied
- "Apply changes" when a unit file changed on disk: `daemon-reload`, then `try-restart` on the changed timers
- Bar icon turns red when a service failed since you last opened the panel, orange while a timer's service is running, and accent when a timer is off (in that priority); the tooltip counts off and failed
- Refreshes every 5 s while open and every 60 s while closed; right-click the icon or press `r` to refresh

Keys in the panel: arrows move, Enter switches on/off, `s` runs, `l` opens logs, `e` edits, `r` refreshes.

## Install

```bash
omarchy plugin add https://github.com/nejcm/omarchy-timers.git --enable
omarchy bar put io.github.nejcm.timers --section right
```

For development, symlink the checkout to `~/.config/omarchy/plugins/io.github.nejcm.timers`, then `omarchy-shell shell rescanPlugins` and `omarchy plugin enable io.github.nejcm.timers`. QML edits reach the bar after `omarchy restart shell`.

## Security model

- Only timers whose unit file is `~/.config/systemd/user/<name>.timer` are listed or acted on; shipped and system timers are left alone.
- Every command is an argument array built in `Model.command`, never a shell string. It returns nothing unless the unit name matches `^[A-Za-z0-9][A-Za-z0-9_.:-]*\.timer$`, the timer is in the latest listing and owned, and its service name passes the same check. Unit names follow `--`.
- Edit paths are `$HOME/.config/systemd/user/` plus the checked name, never read from systemd output.
- All text is rendered as plain text; descriptions never reach tooltips.
- Only `systemctl --user`, `journalctl --user`, `omarchy-launch-editor` and `omarchy-launch-tui` run. No sudo, network or file writes. `daemon-reload` runs only when you press Apply.
- `systemctl` is found through `PATH`.

## Checks

```bash
QT_QPA_PLATFORM=offscreen ${QMLTESTRUNNER:-/usr/lib/qt6/bin/qmltestrunner} -input tests/tst_model.qml
omarchy plugin validate .
omarchy agent look plugin .
git diff --check
```

`/usr/bin/qmltestrunner` is Qt 5 and cannot run the tests.

## License

MIT
