import QtQuick
import AsheronWeb.Core

Rectangle {
    color: Theme.panel
    radius: Theme.radius
    border.color: Theme.border
    Rectangle {     // the light on the upper edge, as on the desktop's glass panels
        x: parent.radius + 1; y: 0; width: parent.width - 2 * x; height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.alpha(Theme.fg, 0.1) }
            GradientStop { position: 0.3; color: Qt.alpha(Theme.fg, 0.45) }
            GradientStop { position: 1; color: Qt.alpha(Theme.fg, 0.04) }
        }
    }
}
