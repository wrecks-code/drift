import QtQuick
import Quickshell
import "kit/qs/settings.js" as DS
import "kit/qs/look.js" as L
import "kit/services"
import "parts/time"
import "parts/date"
import "parts/diskSpace"
import "parts/diskSpace" as DiskPart
import "parts/windowTitle"
import "parts/updateNews"
import "parts/updateNews" as NewsPart
import "parts/networkTraffic"
import "parts/networkTraffic" as NetPart
import "parts/privacyIndicator"
import "parts/privacyIndicator" as PrivPart
import "parts/nightLight"
import "parts/quickSettings"
import "parts/performanceMonitor"
import "parts/weatherMoon"
import "parts/nextMeeting" as NextMeetingPart
import "parts/notificationBell"
import "parts/workTime" as WorkTimePart
import "parts/allDayEvents" as AllDayPart
import "parts/workTime/worktime.js" as WT
import "kit/services"
import "kit/qs" as Kit
import "parts/time/defaults.js" as TimeD
import "parts/date/defaults.js" as DateD
import "parts/diskSpace/defaults.js" as DiskD
import "parts/windowTitle/defaults.js" as TitleD
import "parts/updateNews/defaults.js" as NewsD
import "parts/networkTraffic/defaults.js" as NetD
import "parts/privacyIndicator/defaults.js" as PrivD
import "parts/quickSettings/defaults.js" as QuickD
import "parts/performanceMonitor/defaults.js" as LoadD
import "parts/weatherMoon/defaults.js" as SkyD
import "parts/nextMeeting/defaults.js" as MeetD
import "parts/workTime/defaults.js" as WorkD
import "parts/allDayEvents/defaults.js" as AllDayD
import "parts/notificationBell/defaults.js" as BellD

// Headless test: every kit widget in a bare host, as the Drift bar runs them. This folder has
// no qs.* modules, so a widget that imports one fails to load.
// `drift test` copies it to a temp dir with kit and parts linked in, as every surface has them.
ShellRoot {
    TestRun {
        id: run
    }
    Item {
        id: t

        function check(name, ok, info) {
            run.check(name, ok, info);
        }
        // What the widgets read at their start, by file or process, before verify() can look:
        // Update News' two files and the processes Procs lists.
        function firstReads() {
            return newsData.unread === 3 && newsData.systemPending === 75 && Procs.procs.length > 0;
        }

        // The host's own look: the plain defaults (the Drift bar's with an empty theme).
        property string family: "drawn"
        readonly property var look: Object.assign({}, L.defaults, { timeFormat: "HH:mm", locale: Qt.locale("en_GB"), iconFamily: family })
        readonly property var apps: ({
                app: id => ({ name: id === "org.gnome.Nautilus" ? "Files" : id, icon: "" })
            })

        // The drive rows sit in the popout's KeyedColumn.
        function diskRows() {
            let out = [];
            for (const c of diskList.children)
                out = out.concat(c.rowItems ? c.rowItems() : [c]);
            return out;
        }

        function verify() {
            // One faked clock for both pills (kit/services/Now.qml).
            Now.fake = new Date(2026, 11, 7, 9, 5);
            t.check("time: host format, drawn", time.text === "09:05" && time.implicitWidth > 0, time.text);
            t.check("date: default format (short) in the host's locale", date.dateText === "Mon 7 Dec" && date.dateFont === "Manrope", date.dateText);
            Now.fake = new Date(2026, 11, 8, 0, 0);
            t.check("time and date: the next minute reaches both pills at once", time.text === "00:00" && date.dateText === "Tue 8 Dec" && Now.today === "2026-12-08", time.text + " " + date.dateText + " " + Now.today);
            Now.fake = null;
            time.now = new Date(2026, 11, 7, 9, 5);
            date.now = new Date(2026, 11, 7, 9, 5);

            const drive = (id, mount, fraction) => ({ id: id, mount: mount, fstype: "ext4", label: "", model: "", kind: "ssd", size: 1e12, used: fraction * 1e12, avail: (1 - fraction) * 1e12, fraction: fraction });
            diskData.found = [drive("a", "/", 0.4), drive("b", "/data", 0.97)];
            t.check("disk space: data and pill", diskData.anyVisible && diskPill.shown && diskData.valueText(diskData.byId.b) === "97%");
            t.check("disk space: the list builds a row per drive (DriveRow), the full one bold", diskRows().filter(c => c.drive !== undefined).length === 2 && diskRows().some(c => c.drive?.id === "b" && c.percent >= c.threshold), diskRows().length);

            focusedData.appId = "org.gnome.Nautilus";
            focusedData.title = "Downloads";
            t.check("window title: names from the host's apps, no window -> hidden", focusedData.appName === "Files" && !titlePill.shown);

            focusedData.allToplevels = [
                { address: "0xa", title: "Other", lastIpcObject: { workspace: { name: "50" }, focusHistoryID: 0 } },
                { address: "0xb", title: "Skipped", lastIpcObject: { workspace: { name: "30" }, tags: ["drift-skip*"], focusHistoryID: 0 } },
                { address: "0xc", title: "Older", lastIpcObject: { workspace: { name: "30" }, focusHistoryID: 4 } },
                { address: "0xd", title: "Newer", lastIpcObject: { workspace: { name: "30" }, focusHistoryID: 2 } }
            ];
            focusedData.workspace = { name: "30", toplevels: { values: [] } };
            t.check("window title: a workspace Quickshell has not tracked falls back to the global list, newest focus, no drift-skip", focusedData.shownWindow?.address === "0xd", focusedData.shownWindow?.address);
            focusedData.rev++;
            focusedData.workspace = { name: "70", toplevels: { values: [] } };
            t.check("window title: untracked and empty workspace shows nothing", focusedData.shownWindow === null);

            // Brave opened while Quickshell had not tracked workspace 30. Its toplevel came
            // from an activewindowv2 alone (no title, no workspace, no JSON); Hyprland's answer has it.
            const braveAddr = "5adf7847cba0";
            focusedData.allToplevels = [{ address: braveAddr, title: "", lastIpcObject: {} }];
            focusedData.workspace = { name: "30", toplevels: { values: [] } };
            t.check("window title: no Hyprland answer yet, an untracked window shows nothing", focusedData.shownWindow === null);
            focusedData.hypr = {
                monitors: [{ name: "DP-4", activeWorkspace: { name: "11" } }, { name: "DP-6", activeWorkspace: { name: "30" } }, { name: "DP-5", activeWorkspace: { name: "51" } }],
                clients: [{ address: "0x" + braveAddr, mapped: true, hidden: false, workspace: { name: "30" }, class: "brave-browser", title: "Example - A page with a longer title - Brave", focusHistoryID: 1 },
                    { address: "0x77", mapped: true, hidden: false, workspace: { name: "51" }, class: "mpv", title: "Holiday video", focusHistoryID: 0 }]
            };
            t.check("window title: a window Quickshell has on no workspace comes from Hyprland's clients as its own toplevel", focusedData.shownWindow?.address === braveAddr, focusedData.shownWindow?.address);
            t.check("window title: its class and title from Hyprland's answer", focusedData.liveAppId === "brave-browser" && focusedData.windowTitle.startsWith("Example - A page with a longer title"), focusedData.liveAppId + " | " + focusedData.windowTitle);
            focusedData.hypr = Object.assign({}, focusedData.hypr, { clients: [Object.assign({}, focusedData.hypr.clients[0], { title: "Drift - Brave" }), focusedData.hypr.clients[1]] });
            t.check("window title: a new answer moves the title along without a restart", focusedData.windowTitle.startsWith("Drift"), focusedData.windowTitle);
            focusedData.workspace = null;
            focusedData.allToplevels = [];
            focusedData.monitorName = "DP-6";
            t.check("window title: Quickshell lost the monitor's workspace, Hyprland's monitors name it; a window only Hyprland knows", focusedData.shownWindow?.address === braveAddr && focusedData.windowTitle.startsWith("Drift"), focusedData.shownWindow?.address + " | " + focusedData.windowTitle);
            focusedData.monitorName = "DP-4";
            t.check("window title: an empty workspace in Hyprland's answer shows nothing", focusedData.shownWindow === null);
            focusedData.hypr = null;
            focusedData.monitorName = "";

            t.check("update news: read from the file (2 news + 1 attention, never opened), shown", newsData.unread === 3 && newsPill.shown, newsData.unread);
            t.check("update news: system updates from drift-sysupdates's state counted too", newsData.systemPending === 75 && newsData.count === 78, newsData.count);
            t.check("update news: the cards, the footer with Update in terminal last", newsList.children.map(c => c.visible).join() === "true,false,true", newsList.children.map(c => c.visible).join());
            const newsRows = [];
            const findRows = item => {
                if (item.descriptionLines !== undefined && item.visible)
                    newsRows.push(item.text);
                for (const c of item.children ?? [])
                    findRows(c);
            };
            findRows(newsList);
            t.check("update news: what needs the user, the updates, then the news", newsRows.join("|") === "Merge pacnew for /etc/pacman.conf|75 updates waiting|Ghostty 1.3|Firefox 146", newsRows.join("|"));
            // One sign at a time, a number only beside the box.
            const signs = [];
            const revealIn = item => Array.from(item.children ?? []).reduce((r, c) => r ?? (c.leaveScale !== undefined && c.children !== undefined && c.toString().startsWith("DriftReveal") ? c : revealIn(c)), null);
            const count = revealIn(newsPill);
            const note = () => signs.push(newsPill.sign + (count.shown ? " with number" : ""));
            note();
            newsData.news = Object.assign({}, newsData.news, { attention: [] });
            note();
            newsData.bootTime = 1;
            newsData.news = Object.assign({}, newsData.news, { rebootRecommendedAt: new Date().toISOString() });
            note();
            t.check("update news: the pill shows one sign, the most pressing", signs.join() === "attention,box with number,restart", signs.join());

            t.check("next meeting: no meeting -> hidden, the agenda says today", !meetingPill.shown && meetingPill.conf.agendaDays === 1);

            const at = Date.now() + 60000;
            for (let i = 0; i < 9; i++) {
                Traffic.downMbps = 80;
                Traffic.sampledAt = at + i * 1000;
                netData.step();
            }
            t.check("network traffic: rates from the Traffic service, shown after the dwell, in MB/s", netData.active && netPill.shown && netData.fmt(80) === "10" && netData.unitText === "MB/s");
            Traffic.apps = [{ pid: 1, name: "systemd", up: 0, down: 2048 }];
            Traffic.appBlocks = 2;
            t.check("network traffic: no top-app icon while the setting is off", netData.topApp === null);
            netData.conf = DS.read({ showTopApp: true }, NetD.defaults);
            Traffic.apps = [{ pid: 1, name: "firefox", up: 0, down: 2048 }];
            const top = netData.topApp;
            t.check("network traffic: top app's icon is the list's first row, same name and icon", top === null ? netApps.list.rows.length === 0 || !netApps.list.rows[0].icon : top.name === netApps.list.rows[0].name && top.icon === netApps.list.rows[0].icon, JSON.stringify(top));
            Traffic.apps = [{ pid: 1, name: "systemd", up: 0, down: 2048 }];
            netData.conf = DS.read({}, NetD.defaults);
            recData.source = { screen: [""], camera: [], mic: ["obs"] };
            t.check("privacy: capsule and list", recData.items.join() === "screen,mic" && privPill.shown && privApps.list.rows.length === 2 && privApps.list.rows[0].name === "Unknown app", JSON.stringify(privApps.list.rows));
            t.check("privacy: someone else's screen capture is Live", recData.word === "Live" && !recData.ownRecording && !recData.stopRecording(), recData.word);
            recData.recorderPid = 999999;
            t.check("privacy: Drift's own recording is Rec, a click stops it", recData.word === "Rec" && recData.ownRecording && recData.stopRecording(), recData.word);
            recData.recorderPid = 0;
            const glyphs = [];
            const collect = item => {
                if (item.kind !== undefined && item.litColor !== undefined)
                    glyphs.push(item);
                for (const c of item.children ?? [])
                    collect(c);
            };
            collect(quickPill);
            t.check("quick settings: drawn glyphs, the volume always there", quickData.visibleGroups.indexOf("audio") !== -1 && glyphs.some(g => g.visible && ["speaker", "headset", "headphones", "display"].indexOf(g.kind) !== -1), quickData.visibleGroups);
            const lookKeys = Object.keys(L.defaults).filter(k => k !== "motion" && k !== "locale");
            const barLook = L.drift({}, "Manrope", {});
            const differs = lookKeys.filter(k => String(barLook[k]) !== String(L.defaults[k]));
            t.check("look: the defaults are the Drift bar's with an empty theme", differs.length === 0, differs.map(k => k + "=" + barLook[k] + "/" + L.defaults[k]).join());
            // One icon family for the whole bar: every pill follows look.iconFamily, none mixes.
            const iconPills = [quickPill, diskPill, netPill, loadPill, bellPill, newsPill, weatherPill];
            const survey = family => {
                t.family = family;
                const seen = { family: 0, drawn: 0, material: 0, strayDrawn: [], strayMaterial: [], emptyMaterial: [] };
                const walk = item => {
                    if (item.materialName !== undefined && item.visible)
                        seen.family++;
                    // A drawn icon: a Canvas with a litColor (the privacy capsule is a shape, not an icon).
                    if (item.litColor !== undefined && item.requestPaint !== undefined && item.items === undefined && item.visible) {
                        seen.drawn++;
                        if (family === "material")
                            seen.strayDrawn.push(item.toString());
                    }
                    // A Material icon: BarIcon (a name and a bar slot; a BarText has the slot only).
                    if (item.barSlot !== undefined && item.name !== undefined && item.visible) {
                        seen.material++;
                        if (family === "drawn")
                            seen.strayMaterial.push(item.name);
                        else if (item.name === "" || item.implicitWidth <= 0)
                            seen.emptyMaterial.push(item.name);
                    }
                    for (const c of item.children ?? [])
                        walk(c);
                };
                iconPills.forEach(walk);
                return seen;
            };
            const drawnSurvey = survey("drawn");
            t.check("icon family drawn: the pills draw, no Material icon shows", drawnSurvey.drawn >= 6 && drawnSurvey.material === 0 && drawnSurvey.family >= 6, JSON.stringify(drawnSurvey));
            const materialSurvey = survey("material");
            t.check("icon family Material: the pills show their symbols, no drawn icon is left", materialSurvey.material >= 6 && materialSurvey.material === materialSurvey.family && materialSurvey.strayDrawn.length === 0 && materialSurvey.emptyMaterial.length === 0, JSON.stringify(materialSurvey));
            t.family = "drawn";
            // The widgets that were Material only draw too: each declares both families.
            const familyIcons = [];
            const findFamily = item => {
                if (item.materialName !== undefined)
                    familyIcons.push(item);
                for (const c of item.children ?? [])
                    findFamily(c);
            };
            [meetingPill, workPill, allDayPill].forEach(findFamily);
            t.check("next meeting, work time, all-day events: an icon in both families", familyIcons.length === 3 && familyIcons.every(f => f.materialName !== "" && f.drawn.length > 0), familyIcons.map(f => f.materialName).join());
            t.check("night light: tile state", typeof night.active === "boolean" && typeof night.toggle === "function");
            SystemLoad.cpuPercent = 37;
            t.check("performance: data and pill", loadData.cpuVisible && loadPill.shown && loadData.cpuText === "37%", loadData.cpuText);
            const dotsOf = (item, out) => { for (const c of item.children) { if (c.text === "\u2022") out.push(c); dotsOf(c, out); } return out; };
            const dotsOn = dotsOf(loadPill, []), dotsOff = dotsOf(loadPillNoDots, []);
            t.check("performance: dots on by default, off hides them and keeps the room (the groups keep their spacing)", loadData.conf.dots === true && dotsOn.some(d => d.visible) && dotsOn.filter(d => d.parent.visible).every(d => d.visible) && dotsOff.length === dotsOn.length && dotsOff.every(d => !d.visible) && loadPillNoDots.implicitWidth === loadPill.implicitWidth, [dotsOn.length, dotsOff.length, loadPill.implicitWidth, loadPillNoDots.implicitWidth]);
            // Synchronous, so a real nvidia-smi on the desktop cannot report in between.
            SystemLoad.clearGpu();
            SystemLoad.cpuCelsius = NaN;
            t.check("performance, no GPU and no CPU sensor: no GPU group, no GPU tab, no temperature (never \"0°\")", !loadData.hasGpu && !loadData.gpuVisible && !loadData.showVram && !loadData.tabs.includes("gpu") && loadData.cpuTempText === "" && loadData.gpuTempText === "", JSON.stringify([loadData.gpuVisible, loadData.tabs, loadData.cpuTempText, loadData.gpuTempText]));
            loadData.hoverTab = "gpu";
            loadData.open();
            t.check("performance, no GPU: a hovered GPU group opens the CPU tab", loadData.tab === "cpu", loadData.tab);
            SystemLoad.cpuCelsius = 54.6;
            Object.assign(SystemLoad, { gpuAvailable: true, gpuPercent: 40, gpuCelsius: 61, vramUsedMB: 2048, vramTotalMB: 8192 });
            t.check("performance, an NVIDIA card: GPU group and tab, temperatures in the Region unit", loadData.gpuVisible && loadData.showVram && loadData.tabs.join() === "cpu,gpu,ram" && loadData.cpuTempText === (loadData.fahrenheit ? "130°" : "55°") && loadData.gpuTempText === (loadData.fahrenheit ? "142°" : "61°") && loadData.fahrenheit === ServiceSettings.useFahrenheit, JSON.stringify([loadData.tabs, loadData.cpuTempText, loadData.gpuTempText]));
            loadData.open();
            SystemLoad.clearGpu();
            t.check("performance, the nvidia-smi watch ended: the values are gone, the GPU tab falls back to CPU", !loadData.gpuVisible && loadData.gpuLoadText === "0%" && loadData.gpuTempText === "" && !loadData.showVram && loadData.tab === "cpu", JSON.stringify([loadData.gpuVisible, loadData.gpuLoadText, loadData.gpuTempText, loadData.tab]));
            loadData.hoverTab = "ram";
            loadData.open();
            t.check("performance: the RAM tab lists apps named by Procs", loadApps.rows.length > 0 && loadApps.rows[0].name.length > 0 && loadApps.rows[0].values[0].endsWith("B"), JSON.stringify(loadApps.rows));
            // The top app's icon: processes are read only with the setting on and the group in the pill.
            const before = JSON.stringify(Procs.moduleRefs);
            const refs = () => [Procs.moduleRefs.list - JSON.parse(before).list, Procs.moduleRefs.gpu - JSON.parse(before).gpu].join();
            const busy = { cpuShow: "busy", gpuShow: "busy", ramShow: "busy", vramShow: "off" };
            SystemLoad.clearGpu();
            Object.assign(SystemLoad, { cpuPercent: 5, memoryPercent: 5 });
            const polls = [];
            const poll = (conf, act) => {
                topData.conf = DS.read(conf, LoadD.defaults);
                act?.();
                polls.push(refs());
            };
            poll({});
            poll({ showTopApp: true });
            poll({ showTopApp: true, cpuShow: "off", ramShow: "off" });
            poll(Object.assign({ showTopApp: true }, busy));
            poll(Object.assign({ showTopApp: true }, busy), () => { SystemLoad.cpuPercent = 90; topData.tick(); topData.tick(); });
            poll(busy);
            poll(Object.assign({ showTopApp: true }, busy), () => { topData.dwell = { cpu: null, gpu: null, ram: null, vram: null }; });
            poll(Object.assign({ showTopApp: true }, busy), () => { Object.assign(SystemLoad, { gpuAvailable: true, gpuPercent: 90, cpuPercent: 5 }); topData.tick(); topData.tick(); });
            poll({ showTopApp: true }, () => { topData.running = false; });
            topData.running = true;
            t.check("performance, top app's icon: off, every group off, calm on-demand groups and a dropped widget read no process; a CPU or RAM group the list, a GPU group the GPU's too", polls.join(" ") === "0,0 1,0 0,0 0,0 1,0 0,0 0,0 1,1 0,0", polls.join(" "));
            SystemLoad.clearGpu();
            topData.conf = DS.read({ showTopApp: true }, LoadD.defaults);
            run.layOut(topPill);
            const width = topPill.item.implicitWidth;
            Kit.ProcPaths.paths = Object.assign({}, Kit.ProcPaths.paths, { 1: ["/usr/lib/systemd/systemd"], 999991: ["/usr/bin/firefox"], 999992: ["/usr/bin/steam"] });
            const feed = (a, b) => {
                Procs.procs = [{ pid: 999991, ppid: 1, name: "firefox", cpu: a, memKB: 9000 }, { pid: 999992, ppid: 1, name: "steam", cpu: b, memKB: 100 }];
                Procs.samples = Math.max(2, Procs.samples + 1);
                return LoadApps.top.cpu.pick?.key ?? "none";
            };
            LoadApps.top.cpu.pick = null;
            const picks = [feed(0, 0), feed(20, 5), feed(5, 60), feed(20, 5), feed(5, 20), feed(5, 20), feed(5, 20)];
            t.check("performance, top app's icon: none without a load, a spike does not change it, a lasting change does", picks.join() === "none,firefox,firefox,firefox,firefox,firefox,steam", picks.join());
            t.check("performance, top app's icon: each group its own, the app and icon of the popout's first row", LoadApps.top.ram.pick.key === "firefox" && ["ram", "cpu"].every(k => LoadApps.top[k].app.icon === LoadApps.apps(k, 5)[0].icon && LoadApps.top[k].app.name === LoadApps.apps(k, 5)[0].name), JSON.stringify([LoadApps.top.ram.pick, LoadApps.top.ram.app]));
            // a Windows program by its whole name; without an icon a letter on a tile; while its program is not read yet, what was there.
            const letters = (item, out) => { for (const c of item?.children ?? []) { if (c.objectName === "appIconLetter") out.push(c); letters(c, out); } return out; };
            LoadApps.top.cpu.pick = null;
            const tiles = () => letters(topPill, []).filter(l => l.visible && l.parent.visible).map(l => l.text).join();
            const empty = LoadApps.top.cpu.app === null;
            const feedOne = (pid, name) => {
                Procs.procs = [{ pid: pid, ppid: 1, name: name, cpu: 50, memKB: 10 }];
                Procs.samples++;
                return LoadApps.top.cpu.app?.name ?? "none";
            };
            const unread = feedOne(999993, "ZebraCardTracke");
            Kit.ProcPaths.paths = Object.assign({}, Kit.ProcPaths.paths, { 999993: ["/opt/wine/bin/wine64", "S:\\Games\\ZebraCardTracker.exe"] });
            t.check("performance, top app's icon: a Windows program's whole name, its letter on a tile without an icon, nothing before its program is read", empty && unread === "none" && LoadApps.top.cpu.app?.name === "ZebraCardTracker" && LoadApps.top.cpu.app.icon === "" && tiles().split(",")[0] === "Z", [empty, unread, JSON.stringify(LoadApps.top.cpu.app), tiles()]);
            // Two programs of one app count together, in the list and for the icon.
            LoadApps.top.cpu.pick = null;
            Kit.ProcPaths.paths = Object.assign({}, Kit.ProcPaths.paths, { 999994: ["S:\\Games\\ZebraCardTracker.exe"] });
            Procs.procs = [{ pid: 999991, ppid: 1, name: "firefox", cpu: 40, memKB: 10 }, { pid: 999993, ppid: 1, name: "ZebraCardTracke", cpu: 30, memKB: 10 }, { pid: 999994, ppid: 1, name: "ZebraCardTracker", cpu: 25, memKB: 10 }];
            Procs.samples++;
            const merged = LoadApps.apps("cpu", 5);
            t.check("performance: two programs of one app are one row with the sum, and the pill shows the same top app", merged.length === 2 && merged[0].name === "ZebraCardTracker" && merged[0].cpu === 55 && LoadApps.top.cpu.app?.name === merged[0].name, JSON.stringify([merged.map(m => [m.name, m.cpu]), LoadApps.top.cpu.app]));
            run.layOut(topPill);
            t.check("performance, top app's icon: a change of app keeps the pill's width", width > 50 && topPill.item.implicitWidth === width, [width, topPill.item.implicitWidth].join());
            topData.conf = DS.read({}, LoadD.defaults);
            Weather.weather = { available: true, temp: 4, tempF: 39, feelsLike: 1, feelsLikeF: 34, wCode: 3, isDay: true, hourlyForecast: [] };
            t.check("one location: weather, sky and ISS read Region & Location's", ServiceSettings.location?.lat === 52.52 && Weather.coords === ServiceSettings.location && weatherData.coords === Weather.coords && weatherData.elevation === 300 && !Weather.autoLocation, JSON.stringify([Weather.coords, weatherData.coords, weatherData.elevation]));
            t.check("weather & moon: data, pill and sky", weatherData.tempText === "4°C" && weatherData.sky !== null && !weatherData.showMoon && weatherPill.implicitWidth > 0 && skyPopout.implicitHeight > 64, weatherData.tempText);
            bellData.conf = DS.read({ hideWhenEmpty: true }, BellD.defaults);
            const bellStates = [[0, 0, false], [2, 2, false], [0, 2, false], [0, 0, false], [0, 0, true]].map(s => {
                bellData.session = { notifications: s[0], total: s[1], doNotDisturb: s[2] };
                return (bellPill.shown ? "shown" : "hidden") + (bellData.hasUnread ? "+dot" : "");
            }).join();
            t.check("notification bell, hide when empty: new with a dot, read stays without, cleared hides, do not disturb shows", bellStates === "hidden,shown+dot,shown,hidden,shown", bellStates);
            bellData.conf = DS.read({}, BellD.defaults);
            bellData.session = { notifications: 2, total: 2, doNotDisturb: false };
            t.check("notification bell: drawn from the host's session", bellPill.shown && bellData.hasUnread && bellPill.anchor.implicitWidth > 0);
            // DriftReveal takes its width from its first child: a hidden probe there leaves the pill
            // 0 px wide in a host and draws it over its neighbours. A part inside that is still
            // growing in (its own DriftReveal) counts by the width it grows to.
            [diskPill, netPill, loadPill, privPill, bellPill].forEach(run.layOut);
            const growing = item => Array.from(item.children).some(c => c.shown === true && c.natW > 0);
            const sized = [diskPill, netPill, loadPill, privPill, bellPill].filter(p => !p.item || !p.item.visible || (p.item.implicitWidth <= 0 && !growing(p.item)));
            t.check("pills: each DriftReveal sizes itself by its visible content", sized.length === 0, sized.map(p => p.toString()).join());
            t.check("network traffic: down and up look the same, a list that doesn't ask keeps the quiet second column", netApps.list.columnRole(0) === netApps.list.columnRole(1) && privApps.list.columnRole(1) === "quiet");
            t.check("network traffic: the app list named by Procs,", netApps.list.rows.length === 1 && netApps.list.rows[0].name.length > 0, JSON.stringify(netApps.list.rows));

            // Work Time's popout on a fixed clock (2026-12-09 13:25, target 8 h): the lines as drawn, top to bottom.
            const clock = (h, m) => new Date(2026, 11, 9, h, m).getTime() / 1000;
            const drawn = (hours, extra, pause) => {
                workDay.v = WT.view(Object.assign({ day: "2026-12-09", hours: hours, at: workDay.nowSec, checked_in: true }, extra), pause, workDay.nowSec, 8, "2026-12-09", false);
                workDay.forceLayout();
                const head = workDay.children[0].children;
                return [head[0].text + " | " + head[1].text].concat(workDay.children.find(c => c.objectName === "rows").rowItems().filter(c => c.visible && c.height > 0).map(r => r.label + ": " + r.value)).join("; ");
            };
            const work = [
                ["before the break, no optional fields", drawn(3, {}, 0), "5 h left | done at 18:25; Break: by 16:25 · in 3 h; Worked today: 3 h"],
                ["break due soon", drawn(5.75, {}, 0), "2 h 15 min left | done at 15:40; Break: by 13:40 · in 15 min; Worked today: 5 h 45 min"],
                ["in the break", drawn(4, { checked_in: false }, clock(13, 45)), "4 h left | done at 17:45; Break: until 13:45 · 20 min left; Worked today: 4 h"],
                ["after the break", drawn(4.5, { since: clock(8, 0), break_minutes: 31, last_in: clock(12, 56) }, 0), "3 h 30 min left | done at 16:55; Break: 31 min taken; Worked today: 4 h 30 min since 08:00"],
                ["overtime", drawn(8.25, { break_minutes: 45 }, 0), "15 min overtime | since 13:10; Break: 45 min taken; Worked today: 8 h 15 min"],
                ["not checked in", drawn(0, { checked_in: false }, 0), "8 h left | ; Status: Not checked in"],
                ["old data", drawn(3, { at: clock(13, 0) }, 0), "4 h 35 min left | done at 18:00; Break: by 16:00 · in 2 h 35 min; Worked today: 3 h 25 min; Status: Not updated since 13:00"]
            ];
            for (const w of work)
                t.check("work time popout: " + w[0], w[1] === w[2], w[1]);
            // Refresh with changed data: the status row fades out instead of popping (KeyedColumn).
            const workRows = workDay.children.find(c => c.objectName === "rows");
            drawn(3, { at: clock(13, 0) }, 0);
            drawn(3, {}, 0);
            t.check("work time popout: a row that goes fades out", workRows.children.filter(c => c.leaving === true).length === 1 && workRows.live === 2, workRows.live);
        }

        TimePill {
            id: time
            conf: DS.read({}, TimeD.defaults)
            look: t.look
        }
        DatePill {
            id: date
            conf: DS.read({}, DateD.defaults)
            look: t.look
        }
        Disks {
            id: diskData
            conf: DS.read({}, DiskD.defaults)
        }
        DiskPill {
            id: diskPill
            conf: diskData.conf
            look: t.look
            disks: diskData
        }
        DiskPart.Popout {
            id: diskList
            width: 380
            look: t.look
            disks: diskData
        }
        Focused {
            id: focusedData
            conf: DS.read({}, TitleD.defaults)
            apps: t.apps
        }
        TitlePill {
            id: titlePill
            conf: focusedData.conf
            look: t.look
            focused: focusedData
        }
        News {
            id: newsData
            conf: DS.read({ trigger: "all" }, NewsD.defaults)
            newsPath: Qt.resolvedUrl("news.json").toString().replace("file://", "")
            systemPath: Qt.resolvedUrl("system.json").toString().replace("file://", "")
        }
        NewsPill {
            id: newsPill
            conf: newsData.conf
            look: t.look
            news: newsData
        }
        NewsPart.Popout {
            id: newsList
            width: 340
            conf: newsData.conf
            look: t.look
            news: newsData
        }

        Net {
            id: netData
            conf: DS.read({}, NetD.defaults)
        }
        NetPill {
            id: netPill
            conf: netData.conf
            look: t.look
            net: netData
        }
        NetPart.Popout {
            id: netApps
            width: 480
            look: t.look
            net: netData
            active: true
        }

        Recording {
            id: recData
            recorderPid: 0
        }
        PrivacyPill {
            id: privPill
            conf: DS.read({}, PrivD.defaults)
            look: t.look
            recording: recData
        }
        PrivPart.Popout {
            id: privApps
            width: 340
            look: t.look
            recording: recData
        }

        NightLight {
            id: night
        }
        Status {
            id: quickData
            conf: DS.read({}, QuickD.defaults)
        }
        QuickPill {
            id: quickPill
            conf: quickData.conf
            look: t.look
            status: quickData
        }

        Load {
            id: loadData
            conf: DS.read({}, LoadD.defaults)
            tab: "ram"
        }
        LoadPill {
            id: loadPill
            conf: loadData.conf
            look: t.look
            load: loadData
        }
        // The same data with "Dots between values" off.
        LoadPill {
            id: loadPillNoDots
            conf: Object.assign({}, loadData.conf, { dots: false })
            look: t.look
            load: loadData
        }
        // The top app's icon.
        Load {
            id: topData
            conf: DS.read({}, LoadD.defaults)
        }
        LoadPill {
            id: topPill
            conf: topData.conf
            look: t.look
            load: topData
        }
        TopApps {
            id: loadApps
            width: 380
            look: t.look
            load: loadData
            active: true
        }

        WeatherMoon {
            id: weatherData
            // No ISS download in a test.
            conf: DS.read({ issEnabled: false }, SkyD.defaults)
        }
        WeatherPill {
            id: weatherPill
            conf: weatherData.conf
            look: t.look
            weather: weatherData
        }
        SkyPopout {
            id: skyPopout
            width: 340
            look: t.look
            weather: weatherData
        }

        // No calendar feed: the widget stays hidden and must not warn while it loads.
        NextMeetingPart.Widget {
            id: meetingPill
            look: t.look
            conf: DS.read({}, MeetD.defaults)
        }

        // No work file and no feed: both stay hidden; their icons exist all the same.
        WorkTimePart.Widget {
            id: workPill
            look: t.look
            conf: DS.read({}, WorkD.defaults)
        }
        AllDayPart.Widget {
            id: allDayPill
            look: t.look
            conf: DS.read({}, AllDayD.defaults)
        }

        WorkTimePart.Popout {
            id: workDay
            width: 340
            look: t.look
            nowSec: new Date(2026, 11, 9, 13, 25).getTime() / 1000
        }

        Bell {
            id: bellData
            conf: DS.read({}, BellD.defaults)
        }
        BellPill {
            id: bellPill
            conf: bellData.conf
            look: t.look
            bell: bellData
        }
        // Made before the host has a bell (and kept while it takes it back on a reload): it must
        // not warn. The journal check of this suite fails on "Unable to assign" and TypeError.
        BellPill {
            id: bellPillNoData
            conf: bellData.conf
            look: t.look
            bell: null
        }

        Component.onCompleted: run.steps([[() => t.firstReads(), () => t.verify()]])
    }
}
