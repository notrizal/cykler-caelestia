pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.Models
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property int columns: Math.max(1, Config.nexus.wallpapersPerRow)
    readonly property int colSpacing: Tokens.spacing.large
    readonly property int rowSpacing: Tokens.spacing.medium
    readonly property real cellWidth: Math.max(80, (root.cappedWidth - (root.columns - 1) * root.colSpacing) / root.columns)
    readonly property real cellHeight: root.cellWidth + Tokens.spacing.small + Math.ceil(Tokens.font.label.small.pointSize * 2.2) + Tokens.padding.small
    readonly property var categoryWalls: Wallpapers.list.filter(w => Wallpapers.getCategoryFor(w) === root.nState.selectedWallpaperCategory).sort((a, b) => a.name.localeCompare(b.name))
    readonly property int rows: Math.max(1, Math.ceil(root.categoryWalls.length / root.columns))

    title: {
        const c = nState.selectedWallpaperCategory;
        return c.slice(0, 1).toUpperCase() + c.slice(1);
    }
    isSubPage: true

    Item {
        id: gridContainer

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        implicitWidth: root.cappedWidth
        implicitHeight: root.rows * root.cellHeight + Math.max(0, root.rows - 1) * root.rowSpacing

        Repeater {
            model: root.categoryWalls

            Item {
                id: slot

                required property FileSystemEntry modelData
                required property int index

                readonly property int row: Math.floor(index / root.columns)
                readonly property int col: index % root.columns
                readonly property bool inViewport: {
                    const viewTop = root.flickable.contentY - root.flickable.height * 0.5;
                    const viewBottom = root.flickable.contentY + root.flickable.height * 1.5;
                    return (y + height) >= viewTop && y <= viewBottom;
                }

                x: col * (root.cellWidth + root.colSpacing)
                y: row * (root.cellHeight + root.rowSpacing)
                width: root.cellWidth
                height: root.cellHeight

                Loader {
                    anchors.fill: parent
                    asynchronous: true
                    active: slot.inViewport

                    sourceComponent: WallItem {
                        source: String(slot.modelData?.path ?? "")
                        text: slot.modelData?.name ?? ""
                        onClicked: {
                            Wallpapers.setWallpaper(slot.modelData.path);
                            root.nState.closeSubPage();
                            root.nState.closeSubPage();
                        }
                    }
                }
            }
        }
    }
}
