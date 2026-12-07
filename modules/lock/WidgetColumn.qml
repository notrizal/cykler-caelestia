pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// One side column: whichever widgets are enabled and assigned to `side`, in the order the
// settings editor (Nexus > Lock screen > Widgets) put them in. The flexible widgets (weather,
// media, notifications) claim a share of the column's height proportional to their weight
// among the other flexible widgets in it; the fixed ones (fetch, resources, battery) keep
// their original natural content height from before the customisation system, and the
// flexible widgets only share out whatever height is left over - see Config.lock.widgets
// (modules/nexus/pages/panels/LockWidgetsPanel.qml writes it).
//
// Pulled out of Content.qml so the settings page's live preview (LockScreenPreview.qml) can
// reuse the exact same rendering/share math instead of a second, divergent copy of it.
ColumnLayout {
    id: col

    required property string side
    required property real rootHeight
    required property var lock

    // Ids this column knows how to render - anything else in the config (a widget removed
    // from the code, say) is skipped rather than falling through the DelegateChooser below
    readonly property var knownIds: [...col.autoSized, "weather", "media", "notifs"]

    // Every entry's enabled/column/weight is read here so this is worked out again
    // whenever one changes, same as the desktop widgets' own placements property
    readonly property var items: {
        const entries = Config.lock.widgets.values;
        for (const e of entries)
            void [e.enabled, e.column, e.weight];
        return entries.filter(e => e.enabled && e.column === col.side && col.knownIds.includes(e.id));
    }

    // Ids of the widgets whose size is fixed to their natural content height rather than a
    // weight share - their weights are ignored. Audio and network read live service state whose
    // card height doesn't depend on it, so they size naturally too
    readonly property var autoSized: ["fetch", "resources", "battery", "network", "audio", "events", "day"]

    // Every delegate's modelData is its config entry, so visible delegates are counted from
    // the actual children rather than `items` - an invisible one (battery on a desktop, say)
    // can't be seen in the config alone, and mustn't reserve a share or a spacing gap
    readonly property int visibleCount: {
        let n = 0;
        for (const child of col.children) {
            const it = child as Item;
            if (it && it.visible && it.modelData !== undefined)
                ++n;
        }
        return n;
    }

    // Total height already claimed by the visible fixed-size widgets (their natural implicit
    // heights, resolved once the delegates exist), which the flexible shares come out of
    readonly property real autoHeight: {
        const auto = col.autoSized;
        let sum = 0;
        for (const child of col.children) {
            const it = child as Item;
            if (it && it.visible && it.modelData !== undefined && auto.includes(it.modelData.id))
                sum += it.implicitHeight;
        }
        return sum;
    }

    // Guard against no (or all-zero) flexible widgets so the share below never divides by
    // zero - the fixed widgets' weights don't count, they don't use a share
    readonly property bool hasFlexible: col.items.some(e => !col.autoSized.includes(e.id))
    readonly property real flexTotalWeight: col.items.filter(e => !col.autoSized.includes(e.id)).reduce((sum, e) => sum + e.weight, 0) || 1

    // The column's own spacing between items eats into the available height too - left out
    // of this, shares would sum to more than col.rootHeight once spacing is added on top,
    // pushing the last widget slightly past the bottom of the lock screen
    readonly property real budget: Math.max(0, col.rootHeight - Math.max(0, col.visibleCount - 1) * col.spacing)

    // When fixed-size widgets alone exceed the column budget (e.g. many auto-sized cards
    // enabled or a shorter/scaled screen), scale their allocated heights proportionally so
    // the column never overflows the main lock frame
    readonly property real autoScale: col.autoHeight > col.budget && col.autoHeight > 0 ? col.budget / col.autoHeight : 1

    function autoHeightOf(naturalHeight: real): real {
        return Math.floor(naturalHeight * col.autoScale);
    }

    // A flexible entry's share: the weight-slice of whatever budget is left after the
    // fixed-size widgets have taken their allocated heights
    function shareOf(weight: real): real {
        return Math.max(0, col.budget - col.autoHeight * col.autoScale) / col.flexTotalWeight * weight;
    }

    Layout.fillWidth: true
    Layout.preferredWidth: 0
    Layout.minimumWidth: 0
    Layout.fillHeight: true
    Layout.preferredHeight: col.rootHeight
    Layout.maximumHeight: col.rootHeight
    Layout.minimumHeight: 0
    spacing: Tokens.spacing.medium
    // Safety net: if some widget's own minimum content still doesn't fit its share (a very
    // low weight, or a screen too short for anything else), clip rather than spill past the
    // lock screen's own edge
    clip: true

    Repeater {
        model: col.items

        DelegateChooser {
            role: "id"

            DelegateChoice {
                roleValue: "weather"
                delegate: WeatherInfo {
                    id: weatherWidget

                    required property var modelData
                    // WeatherInfo decides whether to show the forecast by comparing this
                    // against Tokens.sizes.lock.showForecastHeight - it needs its own actual
                    // share, not the whole column's budget, or it grows past its lane
                    readonly property real share: col.shareOf(modelData.weight)

                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    // No Math.max against implicitHeight here - that let a widget whose
                    // content wants more room than its share force the whole column past the
                    // lock screen's edge. A fixed share plus clip (on this widget and the
                    // column) means content that doesn't fit gets clipped, never overflowed
                    Layout.preferredHeight: weatherWidget.share
                    Layout.maximumHeight: weatherWidget.share
                    Layout.minimumHeight: 0
                    rootHeight: weatherWidget.share
                }
            }

            DelegateChoice {
                roleValue: "fetch"
                delegate: Fetch {
                    id: fetchWidget

                    required property var modelData
                    readonly property real allocatedHeight: col.autoHeightOf(fetchWidget.implicitHeight)

                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: fetchWidget.allocatedHeight
                    Layout.maximumHeight: fetchWidget.allocatedHeight
                    Layout.minimumHeight: 0
                    rootHeight: col.rootHeight
                }
            }

            DelegateChoice {
                roleValue: "network"
                delegate: NetworkCard {
                    id: networkWidget

                    required property var modelData
                    readonly property real allocatedHeight: col.autoHeightOf(networkWidget.implicitHeight)

                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: networkWidget.allocatedHeight
                    Layout.maximumHeight: networkWidget.allocatedHeight
                    Layout.minimumHeight: 0
                }
            }

            DelegateChoice {
                roleValue: "media"
                delegate: Media {
                    id: mediaWidget

                    required property var modelData
                    readonly property real share: col.shareOf(modelData.weight)

                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: mediaWidget.share
                    Layout.maximumHeight: mediaWidget.share
                    Layout.minimumHeight: 0
                    lock: col.lock
                }
            }

            DelegateChoice {
                roleValue: "resources"
                delegate: Resources {
                    id: resourcesWidget

                    required property var modelData
                    readonly property real allocatedHeight: col.autoHeightOf(resourcesWidget.implicitHeight)

                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: resourcesWidget.allocatedHeight
                    Layout.maximumHeight: resourcesWidget.allocatedHeight
                    Layout.minimumHeight: 0
                }
            }

            DelegateChoice {
                roleValue: "battery"
                delegate: Battery {
                    id: batteryWidget

                    required property var modelData
                    readonly property real allocatedHeight: col.autoHeightOf(batteryWidget.implicitHeight)

                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    // When there's nothing to show at all (no laptop battery) it's invisible
                    // and takes no height, which the shares above recompute around via col.autoHeight
                    Layout.preferredHeight: batteryWidget.allocatedHeight
                    Layout.maximumHeight: batteryWidget.allocatedHeight
                    Layout.minimumHeight: 0
                }
            }

            DelegateChoice {
                roleValue: "audio"
                delegate: AudioCard {
                    id: audioWidget

                    required property var modelData
                    readonly property real allocatedHeight: col.autoHeightOf(audioWidget.implicitHeight)

                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: audioWidget.allocatedHeight
                    Layout.maximumHeight: audioWidget.allocatedHeight
                    Layout.minimumHeight: 0
                }
            }

            DelegateChoice {
                roleValue: "day"
                delegate: DayCard {
                    id: dayWidget

                    required property var modelData
                    readonly property real allocatedHeight: col.autoHeightOf(dayWidget.implicitHeight)

                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: dayWidget.allocatedHeight
                    Layout.maximumHeight: dayWidget.allocatedHeight
                    Layout.minimumHeight: 0
                }
            }

            DelegateChoice {
                roleValue: "events"
                delegate: EventsCard {
                    id: eventsWidget

                    required property var modelData
                    readonly property real allocatedHeight: col.autoHeightOf(eventsWidget.implicitHeight)

                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: eventsWidget.allocatedHeight
                    Layout.maximumHeight: eventsWidget.allocatedHeight
                    Layout.minimumHeight: 0
                }
            }

            DelegateChoice {
                roleValue: "notifs"
                delegate: NotifCard {
                    id: notifWidget

                    required property var modelData
                    readonly property real share: col.shareOf(modelData.weight)

                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredHeight: notifWidget.share
                    Layout.maximumHeight: notifWidget.share
                    Layout.minimumHeight: 0
                    lock: col.lock
                }
            }
        }
    }

    // Keep auto-only columns packed at normal spacing instead of stretching gaps when
    // there is leftover vertical room
    Item {
        Layout.fillHeight: true
        visible: !col.hasFlexible && col.autoHeight < col.budget
    }
}
