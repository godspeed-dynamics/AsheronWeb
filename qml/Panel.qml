import QtQuick
import QtQuick.Controls.Basic
import AsheronWeb.Core

// The panels that drop down from the toolbar.
Popup {
    id: p
    padding: 12
    margins: 6
    enter: Transition { enabled: !Theme.calm; NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 90 } }
    exit: Transition { enabled: !Theme.calm; NumberAnimation { property: "opacity"; to: 0; duration: 70 } }
    background: PanelBack {}
}
