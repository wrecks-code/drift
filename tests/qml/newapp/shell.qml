import QtQuick
import Quickshell
import Quickshell.Io
import "kit/qs"

// An app installed while a surface runs shows its icon without a restart (kit/qs/IconFiles): one
// AppIcon as the launcher asks for its picture (`path`) and one as the dock does (`source`) per
// installed app. The home starts with one app, whose icon exists nowhere, and no icon folder at all.
ShellRoot {
    id: t
    readonly property string data: Quickshell.env("HOME") + "/.local/share"
    readonly property string icons: data + "/icons/hicolor"

    TestRun {
        id: run
    }

    FloatingWindow {
        id: win
        visible: true
        Row {
            Repeater {
                id: shown
                model: DesktopEntries.applications.values.filter(a => a.id.startsWith("zz"))
                delegate: Row {
                    id: app
                    required property var modelData
                    readonly property bool there: launcher.hasPicture && dock.hasPicture && ![launcher.source, dock.source].some(s => s.includes("application-x-executable"))
                    AppIcon {
                        id: launcher
                        size: 48
                        name: app.modelData.name
                        source: IconFiles.path(app.modelData.icon)
                    }
                    AppIcon {
                        id: dock
                        size: 48
                        name: app.modelData.name
                        source: IconFiles.source(app.modelData.icon, "application-x-executable")
                    }
                }
            }
        }
    }

    function item(name) {
        for (let i = 0; i < shown.count; i++)
            if (shown.itemAt(i)?.modelData.name === name)
                return shown.itemAt(i);
        return null;
    }
    function sh(script) {
        Quickshell.execDetached(["sh", "-c", 'icon() { mkdir -p "$1" && printf %s "$SVG" > "$1/$2.svg"; }; png() { mkdir -p "$1" && printf %s "$PNG" | base64 -d > "$1/$2.png"; }; '
            + 'app() { printf "[Desktop Entry]\\nType=Application\\nName=%s\\nExec=true\\nIcon=%s\\n" "$1" "$1" > "' + data + '/applications/$1.desktop"; }; '
            + "SVG='<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\"><rect width=\"48\" height=\"48\" fill=\"red\"/></svg>'; "
            + "PNG='iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg=='; cd '" + data + "'; " + script]);
    }

    Component.onCompleted: run.steps([
        [() => IconFiles.known !== null && !!item("zzbroken"), () => {
            run.check("an app here from the start without an icon is not waited for", IconFiles.awaited.length === 0, IconFiles.awaited);
            run.check("and shows its letter", !item("zzbroken").there);
            sh("icon icons/hicolor/scalable/apps zzsvg; png icons/hicolor/48x48/apps zzpng; app zzsvg; app zzpng");
        }],
        [() => item("zzsvg")?.there && item("zzpng")?.there, () => {
            run.check("a new app's svg shows", item("zzsvg")?.there === true, IconFiles.files);
            run.check("a new app's png shows", item("zzpng")?.there === true, IconFiles.files);
            sh("app zzlate; app zzlink");
        }],
        [() => IconFiles.awaited.length === 2, () => {
            run.check("apps whose icon is not there yet are waited for", IconFiles.awaited.slice().sort().join() === "zzlate,zzlink", IconFiles.awaited);
            run.check("and show their letter until then", item("zzlate")?.there === false && item("zzlink")?.there === false);
            // One in a size folder that is not there yet, one as a link.
            sh("png icons/hicolor/64x64/apps zzlate; ln -s zzsvg.svg icons/hicolor/scalable/apps/zzlink.svg");
        }],
        [() => item("zzlate")?.there && item("zzlink")?.there, () => {
            run.check("an icon that comes after its app shows, in a new folder too", item("zzlate")?.there === true, IconFiles.files);
            run.check("and one that is a link", item("zzlink")?.there === true, IconFiles.files);
            run.check("then nothing is waited for", IconFiles.awaited.length === 0, IconFiles.awaited);
        }]
    ])
}
