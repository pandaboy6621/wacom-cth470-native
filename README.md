# cth470d: native Apple Silicon driver for the Wacom Bamboo CTH-470

A menu-bar driver for the Bamboo CTH-470 (and CTH-670), written from the protocol in Linux's open-source
Wacom driver. It runs as an ordinary user app: no kernel extension, no Rosetta, nothing from Wacom.
It replaces the Intel-only Wacom 5.3.7 driver, which stops working in macOS 28. See `FINDINGS.md` for why
Wacom's current driver can't be patched instead.

**Status:** builds, and 46 unit tests pass against synthetic packets. **It hasn't been tested on the real tablet yet.**

## Features

- **Pen:** absolute positioning with pressure (1024 levels, adjustable curve), eraser detection, and tablet
  proximity events, so drawing apps see a real pen. Side switches default to right-click and middle-click
  (configurable). Double-clicking with the pen works.
- **Touch:** 1 finger moves the pointer, tap = click. 2 fingers scroll (smooth, natural or traditional),
  2-finger tap = right-click, pinch = zoom (sends ⌘= / ⌘-).
- **Palm rejection:** touch is ignored while the pen is near the tablet, and until a resting hand lifts.
- **ExpressKeys:** the 4 pad buttons are configurable (defaults: ⌘[, ⌘], left click, right click).
- **Menu bar:** pick the display, keep proportions, left-handed, touch / tap / scroll direction, and edit settings.

## Build / install

```bash
scripts/build-app.sh       # → build/CTH-470 Driver.app (arm64, ad-hoc signed)
scripts/install.sh         # → /Applications + LaunchAgent (quit OpenTabletDriver first)
scripts/uninstall.sh
```

The first time it runs, allow **CTH-470 Driver** under System Settings → Privacy & Security, in both
**Input Monitoring** and **Accessibility**. Rebuilding changes the ad-hoc signature, so you'll need to allow it again.

## First hardware test (when the tablet is back)

1. Quit OpenTabletDriver (it would take the tablet first).
2. Plug in the tablet and run the protocol check. It only reads, and posts no input:
   ```bash
   "build/CTH-470 Driver.app/Contents/MacOS/cth470d" --dump
   ```
   Expect two "Attached … interface" lines (one pen, one touch) and "switched to Wacom mode".
   Hover, draw, press the side switches, touch with 1 and 2 fingers, and press each ExpressKey. Check:
   - pen `x` runs 0–14720 left→right and `y` runs 0–9200 top→bottom, and `p` reaches about 1023;
   - `tool=eraser` when flipped;
   - each ExpressKey's name (`back/forward/left/right`) against its position, so the defaults can be relabelled.
3. Run it for real: `cth470d --verbose`, or `scripts/install.sh`.

## Settings

`~/Library/Application Support/cth470d/config.json`. The menu writes it; you can also edit it by hand and
choose *Reload Settings*. Keys you leave out keep their defaults. Example:

```json
{
  "pressureCurve": 0.8,
  "penButton1": {"type": "rightClick"},
  "penButton2": {"type": "keystroke", "key": "z", "modifiers": ["cmd"]},
  "padButtons": {"back": {"type": "keystroke", "key": "b"}, "forward": {"type": "doubleClick"}},
  "pointerSpeed": 0.6, "scrollSpeed": 0.35, "naturalScrolling": true
}
```

Action types: `none`, `leftClick`, `rightClick`, `middleClick`, `doubleClick`, and `keystroke`
(`key` is a letter, digit, punctuation, `f1`–`f12`, `space`, `return`, `escape`, `tab`, `delete`,
or an arrow; `modifiers` are `cmd`, `shift`, `option` and `control`).

## Layout

- `Sources/CTH470Core`: pure logic, unit-tested. `PenDecoder` / `TouchDecoder` (ports of Linux
  `wacom_bpt_pen` / `wacom_bpt3_touch`), `AreaMapper`, `PenEventPlanner`, `GestureEngine`, `DriverConfig`.
- `Sources/cth470d`: `HIDTablet` (IOHIDManager, seize, mode switch), `EventPoster` (CGEvents with tablet
  fields), `StatusMenu`, `Driver` (wiring).
- `Tests/CTH470CoreTests`: synthetic packets built byte-for-byte from the Linux layout.
- `reference/`: the Wacom 6.4.15 supported-tablet dump and the Linux parser source.

## Things to verify on hardware

- Whether IOKit's report callback includes the report ID byte. Handled either way by `BambooProtocol.normalize`.
- Whether seizing the device is allowed without root. If not, it falls back to shared access. In Wacom mode the
  tablet stops sending mouse reports, so this should still be fine.
- Telling the pen and touch interfaces apart by maximum report size (<32 = pen). `--dump` prints what each
  interface reports.

## License

GPL-2.0-or-later (see [LICENSE](LICENSE)). The pen and touch decoders are ports of the Bamboo parsers in Linux's
`drivers/hid/wacom_wac.c`, which is GPL-2.0-or-later. Not affiliated with or endorsed by Wacom.
