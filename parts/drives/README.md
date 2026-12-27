# Drives

Reference for `parts/drives/`.

`udiskie` in `drift-drives.service` mounts removable drives without a password (udisks' default for the active session), with a notification, and shows a tray icon to eject them only while one is mounted. A drive that needs root (a loop device another user set up) brings up the password dialog.
