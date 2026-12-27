import QtQuick
import "../../kit"
import "../../kit/qs"
import "defaults.js" as D
import "fonts.js" as Fonts

DriftPage {
    id: page
    store: "driftStyle"
    // defaults.js matches drift/motion/motion.js DEFAULTS (tested in motion.test.mjs).
    defaults: D.defaults
    // lock-style.conf is read when hyprlock starts; "Reduce motion" also switches Hyprland's
    // animations (parts/hypr/apply.py), which reloads only when that file changed.
    readonly property DriftApply applier: DriftApply { page: page }

    // The fonts offered, each with what sets it apart from the others.
    readonly property var textFonts: [["Manrope", "Round and light"], ["Inter", "Neutral, straight small L"], ["Google Sans Flex", "Narrow and geometric"], ["Adwaita Sans", "Inter with a curved small L"], ["Cantarell", "Soft, small letters"], ["Noto Sans", "Plain, capital I with bars"], ["Open Sans", "Like Noto, looped small G"]]
    readonly property var codeFonts: [["JetBrains Mono", "Tall, joins signs like !="], ["Fira Code", "Round, joins signs like !="], ["Source Code Pro", "Light and open"], ["Noto Sans Mono", "Plain, 0 with a slash"], ["DejaVu Sans Mono", "Wide and sturdy"], ["Ubuntu Mono", "Small and curved"], ["Cascadia Code", "Heavy, joins signs like !="]]

    // Named steps for the stored percentage; one that is none of them (an older slider value, a hand
    // edit) is a step of its own, so it shows as it is and stays.
    readonly property var speeds: {
        const steps = [{ value: 75, label: "Slow" }, { value: 100, label: "Normal" }, { value: 150, label: "Fast" }, { value: 200, label: "Very fast" }];
        const own = page.v("speed");
        return steps.some(s => s.value === own) ? steps : steps.concat([{ value: own, label: own + "%" }]).sort((a, b) => a.value - b.value);
    }

    DriftCard {
        title: "Font"

        DriftPicker {
            page: page
            key: "font"
            text: "Interface font"
            description: "Drift, the lock screen, GTK and Qt apps"
            options: Fonts.options(page.textFonts, page.v("font"), Qt.fontFamilies())
            sample: Component {
                FontSample {
                    family: parent?.option?.family ?? ""
                }
            }
        }

        DriftSegments {
            page: page
            key: "textSize"
            text: "Text size in apps"
            description: "GTK and Qt apps; Drift's own parts keep their own sizes"
            options: [{ value: "small", label: "Small" }, { value: "normal", label: "Normal" }, { value: "large", label: "Large" }, { value: "larger", label: "Larger" }]
        }

        DriftNote {
            text: "Chromium, Electron apps and some browsers keep their own zoom: set it there."
        }
    }

    DriftCard {
        title: "Motion"
        description: "How every Drift part moves; changes apply everywhere at once"

        DriftToggle {
            page: page
            key: "reduceMotion"
            description: "Everything only fades, windows too"
        }

        DriftPicker {
            id: styles
            visible: !page.v("reduceMotion")
            page: page
            key: "style"
            description: "Point at a style to play it once"
            onPeeked: option => sampleItem.stage.play(option.value, false, 120)
            onPicked: option => sampleItem.stage.play(option.value)
            onPeekChanged: if (peek < 0) sampleItem?.stage.cancel()
            sample: Component {
                Item {
                    id: demo
                    readonly property alias stage: stage
                    readonly property string shown: parent?.option?.value ?? page.v("style")

                    MotionStage {
                        id: stage
                        width: parent.width
                        height: parent.height - buttons.height - Ui.spaceS
                        style: page.v("style")
                        speed: page.v("speed")
                        cascade: page.v("cascade")
                    }
                    Row {
                        id: buttons
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Ui.spaceS

                        PillButton {
                            text: "Replay"
                            iconName: "replay"
                            onClicked: stage.play(demo.shown)
                        }
                        PillButton {
                            text: "Slow motion"
                            iconName: "slow_motion_video"
                            onClicked: stage.play(demo.shown, true)
                        }
                    }
                }
            }
        }

        DriftSelect {
            visible: !page.v("reduceMotion")
            page: page
            key: "speed"
            options: page.speeds
            onEdited: styles.sampleItem.stage.play(page.v("style"))
        }

        DriftToggle {
            visible: !page.v("reduceMotion")
            page: page
            key: "cascade"
            description: "Icons come in one after another; leaving is always together"
        }
    }

    DriftCard {
        title: "Panels"
        description: "Every popup, popout, menu and panel"

        PanelStage {
            height: 260
        }

        DriftSegments { page: page; key: "panelColor" }
        DriftSlider { page: page; key: "panelOpacity" }
        DriftSlider { page: page; key: "cornerRounding"; description: "Windows and buttons too; 0% is square" }
        DriftSlider { page: page; key: "dim"; description: "Launcher, overview, clipboard, power menu and password prompts"; minimumLabel: "Off" }
        DriftToggle { page: page; key: "shadow"; description: "The dock's icons too" }
    }

    DriftCard {
        title: "Advanced"
        collapsible: true
        expanded: false

        DriftPicker {
            page: page
            key: "monoFont"
            description: "Every digit the same width, for PINs, codes and counters"
            options: Fonts.options(page.codeFonts, page.v("monoFont"), Qt.fontFamilies())
            sample: Component {
                FontSample {
                    family: parent?.option?.family ?? ""
                    mono: true
                }
            }
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftHypr" }
    }
}
