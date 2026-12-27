# Memory

What `drift mem` (`bin/drift_lib/memory.py`) measures, the normals `drift doctor` compares against, and what was measured.

`drift mem` reads each running drift-* unit's cgroup (the number `systemctl --user show -p MemoryCurrent`
gives) and splits it: **heap** (anonymous memory: QML objects, JavaScript, decoded images, Qt), **gpu**
(shared memory: on an integrated GPU the window buffers and textures live there, charged to the unit;
on a dedicated GPU they sit in VRAM and are not counted) and the rest (kernel, page cache). A young
process reads low; compare units that have been up a while (the `up` column). `drift doctor` shows the
total and warns about a unit at more than twice its normal (and 150 MiB above it): a cache that keeps
growing or a leak. The normals are in `bin/drift_lib/memory.py`, one set per GPU kind; `drift doctor`
names the set it used. The kind comes from the kernel driver of each card with a connected monitor in
`/sys/class/drm` (any user can read it, no GL context or extra tool): `i915` or `xe` is **integrated**
(Mesa, buffers counted as gpu), only `nvidia` is **nvidia** (the proprietary driver, buffers in VRAM).
A loaded `nvidia` module alone does not count: a laptop with both GPUs renders on the integrated one.
Anything else (amdgpu, nouveau, a mix, no monitor) is unknown and uses the integrated set.

- **integrated** (`NORMAL`): measured with Intel graphics (Mesa) and three 2560 px monitors.
- **nvidia** (`NORMAL_NVIDIA`): measured with an NVIDIA card (table below): each unit's total after
  30 minutes of normal use, rounded to 5 MiB, checked again after 3 hours without a restart. Five units
  were clearly larger after the hours (bar, dock, notifications, launcher, OSD: growth);
  they keep their 30-minute size, so a unit that keeps growing warns. drift-settings runs only
  while the app is open: measured with the app open and every page visited three times.

What it costs, measured there: an empty Quickshell process is about 31 MiB (22 heap, 8 gpu), one
small window adds about 27 MiB (its own GL context and buffers), a full-screen window per monitor about
45 MiB while shown (three or four 2560×1440 buffers). Most of what the launcher, clipboard, power menu
and overview held while closed was those buffers: Mesa's Intel driver keeps freed buffers cached for
reuse and empties the cache only when the process frees another one later, which a closed surface never
does. `Environment=bo_reuse=0` in a surface's unit turns that cache off (`drift lint` checks every
Quickshell surface has it, the bar excepted: it draws every few seconds, so Mesa empties its cache
anyway, and the setting saved it nothing). Its cost is a few kernel calls per frame: render time per
frame stayed at 0-5 ms at 60 Hz, no frame dropped. Destroying a surface's windows on close
(`LazyLoader`) saved another 5 MiB at most and made opening a few ms slower, so the windows stay.

The bar keeps three windows (one per monitor) up all the time, about 40 MiB each, most of it the GL
context Mesa sets up per window (nested Hyprland, three 2560 px outputs). Its unit sets
`QSG_ATLAS_WIDTH=512 QSG_ATLAS_HEIGHT=512`: Qt Quick packs small images (icons, `Canvas` items) into
one texture atlas per window, by default sized to the monitor. The 512 px atlas holds 25 MiB less
(237 → 211 MiB, three rounds each, ±3 MiB); screenshots stay byte-identical and frame times the same
(sync and render 0-3 ms, every frame of a popout opening at 60 fps). Tried there and left out: a
256 px atlas (5 MiB more saved, less room for tray and popout icons), `mesa_glthread=false` (nothing),
`QSG_RENDER_LOOP=basic` (8 MiB, but three windows rendered on one thread), Vulkan (130 MiB more), and
the layer effects (only on while a pill is dimmed or blurred, or in a popout, whose window is unmapped
and freed when closed). With an NVIDIA card the atlas sits in VRAM and is not counted
(not measured there).

The dock keeps its windows mapped and shrinks them to 1×1 while hidden. Its shadow layer is on
only while the dock is shown or moving (a layer keeps a dock-sized texture in a 1×1 window), and its
unit sets the same 512 px atlas. Nested Hyprland, three 2560 px outputs, ten pinned apps, hidden after
a few reveals, GEM in MiB (two rounds each): 131 → 121–125 (layer) → 110–114 (atlas); with one icon per
dock both vanish in the noise (±4). It asks Hyprland for the windows after an event, and every 750 ms
only while a dock in hide mode "smart" has a floating window on its workspace (dragging one raises no
event): idle with a tiled window, its CPU went from 2.0 s an hour to none (nested).

## The normal sizes

Measured on two machines, a laptop with Intel graphics (Mesa: buffers count as **gpu**) and a desktop PC with an
NVIDIA card (buffers sit in VRAM, not counted), each with three 2560×1440 monitors. "Laptop" and "desktop" below mean
these two. What `drift mem` and doctor compare each unit with, in MiB (`bin/drift_lib/memory.py`):

<!-- normals:begin (generated by `drift docs`) -->
| Unit | Laptop (Intel, `NORMAL`) | Desktop (NVIDIA, `NORMAL_NVIDIA`) |
|---|---:|---:|
| drift-bar | 275 | 335 |
| drift-dock | 130 | 145 |
| drift-settings | 150 | 130 |
| drift-launcher | 100 | 110 |
| drift-notifications | 90 | 135 |
| drift-overview | 70 | 60 |
| drift-clipboard | 50 | 65 |
| drift-osd | 50 | 90 |
| drift-power | 50 | 75 |
| drift-switcher | 40 | 60 |
| drift-polkit | 40 | 80 |
| drift-wallpaper | – | 105 |
| drift-drives | – | 95 |
<!-- normals:end -->

The measurement behind the desktop's column, in MiB: one run of every unit without a restart, in
normal use: the total after 30 minutes and after 3 hours, heap and gpu of the later reading (total =
heap + gpu + other).
drift-wallpaper and drift-drives were not restarted with the rest: up 4.0 and 6.5 hours.

| Unit | Desktop 30 min | Desktop 3 h | Heap (3 h) | Gpu (3 h) |
|---|---:|---:|---:|---:|
| drift-bar | 335 | 509 | 310 | 43 |
| drift-notifications | 133 | 263 | 182 | 10 |
| drift-launcher | 110 | 218 | 155 | 19 |
| drift-dock | 144 | 195 | 145 | 4 |
| drift-osd | 90 | 142 | 92 | 14 |
| drift-wallpaper | 106 | 117 | 6 | 84 |
| drift-drives | 96 | 97 | 67 | 3 |
| drift-polkit | 81 | 82 | 78 | 1 |
| drift-power | 76 | 76 | 72 | 2 |
| drift-clipboard | 66 | 66 | 62 | 1 |
| drift-switcher | 62 | 62 | 58 | 1 |
| drift-overview | 60 | 60 | 56 | 1 |
| drift-settings | 128 (open 4 min, every page three times) | – | 113 | 6 |
| together | 1381 | 1907 | 1298 | 184 |

The units that do not grow sit 0–3 % apart after the hours: their 30-minute size is a base size. Most
of the bar's, dock's and OSD's growth is "other" (kernel, page cache), the notifications' and
launcher's is heap. Another reading 31 minutes after a restart, after
heavier use, had the launcher at 374, notifications 240 and OSD 193 MiB: how much these hold depends
on use more than on time. On the desktop the heap is larger although the buffers are not counted,
probably the NVIDIA driver's own allocations in anonymous memory (not looked into further).

**Transparent huge pages**. Where `/sys/kernel/mm/transparent_hugepage/enabled` is `always`
(CachyOS; Ubuntu has `madvise`), the heap is handed out in 2 MiB pages.
When Qt frees part of one, the page stays whole and charged to the unit until the kernel splits it
under memory pressure, which a machine with much RAM rarely has. `drift mem` shows that as growing heap and
"other": `memory.stat` has `active_anon` well above `anon` (drift-notifications after 3.4 hours: 253
against 169 MiB, total 260). `echo 40M > memory.reclaim` in the unit's cgroup took it to 122 MiB without
a restart, and it stayed there: reclaimable, not a leak. drift-notifications gets `MemoryTHP=disable`
from a drop-in, `systemd/drift-notifications.service.d/memory-thp.conf`, which `drift install` links only
where systemd is 260 or newer (the version that added the key; 259 logs "Unknown key" at every
daemon-reload) and takes away again on an older one. What a machine gets:

- **THP `always`, systemd 260 or newer** (CachyOS): the drop-in, and the saving in the table.
  Check with `systemctl --version` and `systemctl --user show -p MemoryTHP drift-notifications`.
- **THP `madvise`** (Ubuntu 26.04, systemd 259): no drop-in, no warning, and nothing lost:
  with `madvise` Qt's heap never gets huge pages, so the table does not apply there.

Measured with the real surface on a private D-Bus, its popups on the desktop, 600 rounds of two notifications (one with a picture and a stack tag), cgroup total
in MiB:

| | start | 100 rounds | 300 | 600 |
|---|---:|---:|---:|---:|
| huge pages (system default) | 73 | 127 | 135 | 141 |
| `MemoryTHP=disable` | 40 | 79 | 81 | 84 |

Both level off after the first popups (about 1 MiB per 100 rounds after that, the same without
windows).

The bar, dock, launcher and OSD showed the same `active_anon` gap and have the same drop-in
(every `systemd/*.service.d/memory-thp.conf`, linked by `bin/drift_lib/install.py`). On the desktop 1.3 hours after a login, before it, MiB:

| Unit | total | heap (`anon`) | `anon_thp` | `active_anon` |
|---|---:|---:|---:|---:|
| drift-bar | 455 | 290 | 118 | 370 |
| drift-launcher | 240 | 135 | 58 | 166 |
| drift-dock | 239 | 154 | 62 | 192 |
| drift-osd | 142 | 102 | 50 | 131 |

**jemalloc**. The growth was not a leak: 600 open–type–close rounds of the launcher stayed flat.
Quickshell is linked against jemalloc, which hands freed pages back only during later allocations, so an
idle surface keeps its peak. `MALLOC_CONF=background_thread:true` was tried against that and left out.
The launcher in a headless sway (software rendering), 60 open–type–close rounds, then 45 s idle, two
runs each, cgroup total in MiB:

| | huge pages | `MemoryTHP=disable` |
|---|---:|---:|
| default | 122, 117 | 46, 46 |
| `background_thread:true` | 119, 122 | 45, 46 |

It makes no difference there that stands out from the noise. An earlier run on the NVIDIA card with
huge pages had found 5–19 MiB for it.
