# Disk Space

Reference for `parts/diskSpace/`.

The bar widget for drives that are filling up. No service, helper or file of its own; `needs` is `xdg-utils` (a click in the list runs `xdg-open <mount>`). Quick Settings has its own drive line that reads the same lsblk data ([parts/quickSettings](../quickSettings/README.md)).

- **Pill:** `DiskPill.qml`, one drive icon per drive (`DriveIcon.qml`, kinds `ssd`, `hdd`, `usb`); name and value fold away with `display` (`part.json` `"display": true`, see [WIDGETS.md → The contract](../../docs/WIDGETS.md#the-contract)). A dot separates drives only when one before it is on screen. The value has a fixed slot so a changing number does not shift the bar.
- **Popout** (`Popout.qml`, 380 px): a card per drive except a boot partition switched off; a drive over the threshold is bold, so it reads without colour; a click opens the mount in the file manager through `bar.launch`, which starts it once the popout has closed. A drive that is not mounted cannot be opened.

## Settings

- **Settings** (`driftDiskSpace`, `defaults.js`): `drives` is a JSON list, one entry per drive (`id`, `name`, `show`, and enough of mount, label, model, kind and size to list an unplugged drive; saved order first, new drives after it); `threshold` (percent), `style`, `unit` (`percent` or `free`), `labels`. A drive's `show` is `always`, `full` or `off`; the default (`defaultShow`) is the system drive `always`, boot, EFI and tiny partitions `off`, every other drive `full`.
- **"When full":** in at the threshold, out only 2 points below it, so a drive sitting at the line does not come and go with every download (`updateFull`). The slot list changes only with the settings, so the pill's `Repeater` keeps its items and their motion across the minutely refresh.

## Files and units

- **Data:** `Disks.qml` takes the mounted filesystems from the kit's `DriveScan` (`kit/bar/DriveScan.qml`: one `lsblk` call with size, used and free from statvfs, like `df`) and merges them with the saved list through `kit/bar/drives.js`. It reads once a minute and again when the popout opens (`refresh()`).

## Tests

**Tests:** `tests/unit/disk.test.mjs` (`kit/bar/drives.js`: naming, showing, keeping an unplugged drive); `tests/qml/bar/shell.qml`, `barhost/shell.qml` and `baseline.qml` draw it in the bar and check the popout.
