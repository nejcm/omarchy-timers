# Agent notes

- `Model.js` holds parsing, name validation and every command array. Add new commands only to `Model.command`, with tests for the exact array and the `null` cases.
- `BarWidget.qml` holds UI and processes only. Every `Text` uses `textFormat: Text.PlainText` (the `PlainLabel` component).
- Act only on owned timers (`~/.config/systemd/user`). Never build shell strings; never pass `FragmentPath` to a command.
- The repo must contain no symlinks.

Before committing, run:

```bash
QT_QPA_PLATFORM=offscreen ${QMLTESTRUNNER:-/usr/lib/qt6/bin/qmltestrunner} -input tests/tst_model.qml
omarchy plugin validate .
omarchy agent look plugin .
git diff --check
```

`omarchy agent look plugin` runs the widget's processes, so `--set jobs=...` is overwritten by real state within a second. To see the off or failed bar states, use a real timer.
