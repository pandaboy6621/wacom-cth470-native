# CTH-470 on macOS 28: can Wacom's current driver be patched?

**Verdict: no.** Wacom driver 6.4.15-2 (Nov 2026) has no code that reads the CTH-470's data format.
Patching its tablet list would not be enough.

## Evidence

- Every binary in 6.4.15-2 is universal (x86_64 + arm64): 16 Mach-O files, all checked.
- `WacomTabletDriver` has its symbols. Device support is gated by `IsSensorSupported(vid, pid)` →
  `GetSensorInfoFromList` → a fixed table `gSensorInfoList` (84 rows × 0x70 bytes at 0x100baac18, arm64 slice).
  The full dump is in `reference/wacom-6.4.15-supported-tablets.txt` (made by `tools/dump_sensors.py`).
- Each row's pen/touch interface is identified by HID usage page **0xFF0D** (Wacom's newer descriptor-driven
  "UD"/GD20 protocol). The oldest consumer tablets left are CTL-472/672 and CTL-4100/6100.
- There's **no** Bamboo (BAMBOO_PT, PID 0x00DE/0x00DF) row and **no** Intuos PT (INTUOSHT, CTH-480 PID 0x0302) row.
  There's no Bamboo/Intuos-HT packet parser either: the `ProcessDataPacket` classes are all CTL4100/CT/UD/GD16/GD20/
  DTx/PTL/Orochi/Cloud, and `HidReport::` only translates GD20↔UD/EMR.
- The CTH-480 shortcut doesn't help. Linux confirms the CTH-470 and CTH-480 share a packet parser (`wacom_bpt_irq`),
  but Wacom dropped the CTH-480 from this driver too.

So "add a table row" would make the driver open the tablet, and then fail to make sense of its
9-byte pen and 64-byte touch packets. Making it work would mean writing a new parser *inside* Wacom's closed
binary. That's Route B's work, done in the hardest possible place.

Code signing would also get in the way. Any patched binary loses Wacom's signature. The privileged helpers
(`Wacom_IOManager`, `com.wacom.DataStoreMgr`) are launched and checked against Wacom's Team ID, so those checks
would need patching too, and macOS 28 is stricter about ad-hoc-signed LaunchDaemons. It would also break on
every Wacom update.

## CTH-470 protocol (from Linux `drivers/hid/wacom_wac.c` / `wacom_sys.c`)

- USB VID 0x056A, PID **0x00DE** ("Bamboo 16FG 4x5" = CTH-470). The CTH-670 is 0x00DF.
  Pen area 14720 × 9200, pressure 0–1023, 100 lines/mm, up to 16 touch contacts.
- **Mode switch** (pen interface): Set Feature report `[0x02, 0x02]`, then read it back until byte 1 == 2.
  Without this the tablet acts as a plain mouse.
- **Pen** (report 0x02, 9 bytes): `d[1]` bits 0x80 = in range, 0x40 = prox, 0x20 = ready, 0x08 = eraser,
  0x04 = side switch 2, 0x02 = side switch 1, 0x01 = tip. X = le16 `d[2..3]`, Y = le16 `d[4..5]`,
  pressure = le16 `d[6..7]`, distance = `d[8]`.
- **Touch** (touch interface, report 0x02, 64 bytes): `count = d[1] & 7`, then 8-byte messages from `d[2]`.
  msg id 2–17 is a finger: touching = `m[1] & 0x80`, X = `(m[2]<<4)|(m[4]>>4)`, Y = `(m[3]<<4)|(m[4]&0xF)`,
  area = `m[5]`. msg id 128 is the pad buttons in `m[1]`: 0x01 right, 0x02 back, 0x04 forward, 0x08 left.
- The parsers are copied in `reference/linux-wacom_wac-bamboo-parsers.c`.

## Route B plan: native Swift driver (`cth470d`)

1. **USB/HID layer**: `IOHIDManager` matching 056A:00DE. Open both interfaces, send the mode switch, and register
   input-report callbacks. This is user space, so it needs no kext/DriverKit and no special entitlement, only the
   Input Monitoring permission.
2. **Pen**: map tablet → screen (whole display or a chosen one, aspect-locked) and post `CGEvent` mouse events
   with tablet subtype data (pressure, tilt 0, pointer type pen/eraser, proximity events), so apps that read
   pressure (Photoshop, Krita, Affinity, Procreate-style apps via NSEvent pressure) see a real tablet.
   Side switches → right-click/middle-click (configurable).
3. **Touch**: a simple gesture engine. One finger = cursor (relative, like a trackpad), tap = click,
   two-finger drag = smooth scroll (`CGEvent` scroll, continuous phase), two-finger tap = right-click,
   pinch = zoom (⌘+scroll, or the magnify gesture where available). Touch is off while the pen is in range
   (palm rejection), as Linux does via `touch_down` / `stylus_in_proximity`.
4. **Pad buttons**: the 4 keys map to configurable shortcuts (defaults: back/forward, left/right click like Wacom's).
5. **Packaging**: a menu-bar app plus a LaunchAgent, a JSON config, and an arm64-only signed (ad-hoc) build
   from source in this folder. It replaces OpenTabletDriver for this tablet.
6. **Testing**: unit tests for the packet decoders using captured/synthetic packets now, then a hardware
   test once the tablet is back. A `--dump` mode logs raw reports so we can check the format.
