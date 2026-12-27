import QtQuick
import "../../kit"
import "defaults.js" as D

// Windows: how Hyprland draws windows. Hyprland can't read the settings store, so every change
// runs `drift apply --reload`: it writes ~/.config/drift/hypr-settings.lua (loaded by
// hypr/drift/look.lua) and reloads Hyprland.
DriftPage {
    id: page
    store: "driftHypr"
    hyprOptions: true
    defaults: D.defaults

    readonly property DriftApply applier: DriftApply { page: page }

    DriftCard {
        // Labels, ranges and options: parts/hypr/part.json `settings`.
        DriftSlider { page: page; key: "gapsIn"; minimumLabel: "Off" }
        DriftSlider { page: page; key: "gapsOut"; minimumLabel: "Off" }
        DriftSlider { page: page; key: "border"; minimumLabel: "Off" }
        DriftSegments { page: page; key: "blur"; description: "Stronger blur costs more GPU time" }
        DriftSegments { page: page; key: "layout"; description: "How tiled windows share a workspace" }
        DriftToggle { page: page; key: "centerFloating"; description: "Dialogs and other floating windows open in the middle" }
    }

    DriftCard {
        title: "Animations"

        DriftToggle { page: page; key: "animations"; description: "App windows and workspaces slide and fade; off: they appear at once" }
        DriftSelect { page: page; key: "workspaceSwitch"; visible: page.v("animations") }
    }

    DriftCard {
        title: "Window keys"
        description: "A key you bind yourself stays yours"

        DriftToggle {
            page: page
            key: "basicKeys"
            description: "Close, maximise, fullscreen, float, move and focus; Keys lists them"
        }
        DriftToggle {
            page: page
            key: "moreKeys"
            description: "Resize, split, swap, tabs, pin and the scratchpad; Keys lists them"
        }
        DriftLink { to: "driftDefaultApps"; description: "The terminal and the file manager these keys open" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftStyle" }
        DriftLink { to: "driftWorkspaces"; description: "The wheel and the keys for workspaces" }
        DriftLink { to: "driftInput" }
        DriftLink { to: "driftBar" }
        DriftLink { to: "driftKeys"; description: "Every key, and keys of your own" }
        DriftLink { to: "driftRules"; description: "Float, size, workspace or monitor per app" }
    }
}
