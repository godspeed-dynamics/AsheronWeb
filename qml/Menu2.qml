import QtQuick
import QtQuick.Controls.Basic
import AsheronWeb.Core

Menu {
    id: m
    padding: 5
    margins: 4
    implicitWidth: {
        let w = Theme.px(200)
        for (let i = 0; i < count; i++) { const it = itemAt(i); if (it && it.visible) w = Math.max(w, it.implicitWidth) }
        return Math.min(w, Theme.px(420)) + 2 * padding
    }
    background: PanelBack {}
    delegate: Row2 {}
    enter: Transition { enabled: !Theme.calm; NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 80 } }
    exit: Transition {}
}
