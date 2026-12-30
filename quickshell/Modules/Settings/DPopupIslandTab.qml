import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: root

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    readonly property var paletteValues: ["default", "bright", "dim"]

    readonly property IslandSettingsStore popup: IslandSettingsStore {
        barId: SettingsData.popupIslandBarConfig?.id ?? ""
    }

    readonly property bool highContrast: popup.setting("islandHighContrast")
    readonly property bool paletteTinted: ["bright", "dim"].includes(popup.setting("islandPalette"))

    SettingsPage {
        SettingsDeferred {
            SettingsCard {
                iconName: "vertical_align_center"
                title: I18n.tr("Position")
                settingKey: "popupIslandPosition"
                tags: ["popup", "island", "position", "edge", "top", "bottom", "notch", "gap", "offset"]

                SettingsButtonGroupRow {
                    settingKey: "popupIslandEdge"
                    tags: ["popup", "island", "position", "top", "bottom"]
                    text: I18n.tr("Position")
                    model: [I18n.tr("Top"), I18n.tr("Bottom")]
                    values: ["top", "bottom"]
                    value: (popup.config?.position ?? SettingsData.Position.Top) === SettingsData.Position.Bottom ? "bottom" : "top"
                    fallbackValue: "top"
                    onValueSelected: value => {
                        if (!popup.config)
                            return;
                        SettingsData.updateBarConfig(popup.config.id, {
                            position: value === "bottom" ? SettingsData.Position.Bottom : SettingsData.Position.Top
                        });
                    }
                }

                SettingsRow {
                    settingKey: "popupIslandNotch"
                    tags: ["popup", "island", "notch", "pill", "shape", "style"]
                    title: I18n.tr("Style")
                    resetStore: popup
                    resetKeys: ["islandNotch"]

                    body: SettingsLayoutPicker {
                        islandShape: true
                        choices: [
                            {
                                key: "pill",
                                label: I18n.tr("Pill")
                            },
                            {
                                key: "notch",
                                label: I18n.tr("Notch", "island style option, the island is fused to the screen edge like a notch")
                            }
                        ]
                        selectedKey: popup.setting("islandNotch") ? "notch" : "pill"
                        onSelected: key => popup.apply("islandNotch", key === "notch")
                    }
                }

                SettingsSliderRow {
                    settingKey: "popupIslandOuterGap"
                    tags: ["popup", "island", "gap", "margin", "edge"]
                    visible: !popup.setting("islandNotch")
                    resetStore: popup
                    resetKeys: ["islandOuterGap"]
                    text: I18n.tr("Outer gap", "island settings: gap between screen edge and island")
                    unit: "px"
                    minimum: 0
                    maximum: 48
                    step: 1
                    value: popup.setting("islandOuterGap")
                    onSliderDragFinished: value => popup.apply("islandOuterGap", value)
                }

                SettingsSliderRow {
                    settingKey: "popupIslandAlongOffset"
                    tags: ["popup", "island", "horizontal", "offset", "center"]
                    resetStore: popup
                    resetKeys: ["islandAlongOffset"]
                    text: I18n.tr("Horizontal offset", "island settings: horizontal offset slider")
                    unit: "px"
                    minimum: -600
                    maximum: 600
                    step: 1
                    value: popup.setting("islandAlongOffset")
                    onSliderDragFinished: value => popup.apply("islandAlongOffset", value)
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                iconName: "palette"
                title: I18n.tr("Surface")
                settingKey: "popupIslandSurface"
                tags: ["popup", "island", "background", "color", "opacity", "palette", "contrast"]

                SurfaceColorRow {
                    settingKey: "popupIslandSurfaceColor"
                    tags: ["popup", "island", "background", "color", "surface"]
                    resetStore: popup
                    resetKeys: ["surfaceColor", "surfaceCustomColor"]
                    text: I18n.tr("Background")
                    enabled: !root.highContrast && !root.paletteTinted
                    defaultColor: Theme.hostSurface
                    currentMode: popup.config?.surfaceColor ?? "default"
                    customColor: popup.config?.surfaceCustomColor ?? SettingsData.barConfigDefault("surfaceCustomColor")
                    pickerTitle: I18n.tr("Background")
                    onModeSelected: mode => popup.apply("surfaceColor", mode)
                    onCustomColorSelected: selectedColor => popup.apply("surfaceCustomColor", selectedColor.toString())
                }

                SettingsSliderRow {
                    settingKey: "popupIslandOpacity"
                    tags: ["popup", "island", "opacity", "transparency", "background"]
                    resetStore: popup
                    resetKeys: ["transparency"]
                    text: I18n.tr("Opacity")
                    enabled: !root.highContrast
                    minimum: 0
                    maximum: 100
                    step: 1
                    value: Math.round(SettingsData.barTransparency(popup.config) * 100)
                    onSliderDragFinished: finalValue => {
                        if (!popup.config)
                            return;
                        SettingsData.updateBarConfig(popup.config.id, {
                            followInterfaceStyle: false,
                            transparency: finalValue / 100
                        });
                    }
                }

                SettingsButtonGroupRow {
                    settingKey: "popupIslandPalette"
                    tags: ["popup", "island", "palette", "surface", "bright", "dim"]
                    resetStore: popup
                    resetKeys: ["islandPalette"]
                    text: I18n.tr("Palette", "island settings: surface tone choice")
                    model: [I18n.tr("Default", "island settings: default surface tone"), I18n.tr("Bright", "island settings: bright surface tone"), I18n.tr("Dim", "island settings: dim surface tone")]
                    values: root.paletteValues
                    enabled: !root.highContrast
                    value: popup.setting("islandPalette")
                    fallbackValue: "default"
                    onValueSelected: value => popup.apply("islandPalette", value)
                }

                SettingsToggleRow {
                    settingKey: "popupIslandHighContrast"
                    tags: ["popup", "island", "contrast", "accessibility", "outline"]
                    resetStore: root.popup
                    resetKeys: ["islandHighContrast"]
                    text: I18n.tr("High contrast", "island settings: high contrast toggle")
                    checked: popup.setting("islandHighContrast")
                    onToggled: checked => popup.apply("islandHighContrast", checked)
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                iconName: "display_settings"
                title: I18n.tr("Displays")
                settingKey: "popupIslandDisplays"
                tags: ["popup", "island", "display", "monitor", "screen"]

                SettingsDisplayPicker {
                    displayPreferences: popup.config?.screenPreferences || ["all"]
                    emptyMeansAll: false
                    allowEmpty: true
                    showLastDisplay: true
                    showOnLastDisplay: popup.config?.showOnLastDisplay ?? true
                    preferencesHandler: prefs => popup.apply("screenPreferences", prefs)
                    onLastDisplayToggled: checked => popup.apply("showOnLastDisplay", checked)
                }
            }
        }

        SettingsDeferred {
            IslandBehaviorCard {
                store: popup
                keyPrefix: "popupIsland"
                docked: true
                isDot: true
            }
        }

        SettingsDeferred {
            IslandAppearanceCard {
                store: popup
                keyPrefix: "popupIsland"
            }
        }

        SettingsDeferred {
            IslandActivitiesCard {
                store: popup
                keyPrefix: "popupIsland"
            }
        }

        SettingsDeferred {
            IslandNotificationsCard {
                store: popup
                keyPrefix: "popupIsland"
                badgeGated: false
            }
        }

        SettingsDeferred {
            IslandMotionCard {
                store: popup
                keyPrefix: "popupIsland"
            }
        }
    }
}
