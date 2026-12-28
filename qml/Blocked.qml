import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import AsheronWeb.Core

// Shown instead of the browser when this system does not let it use its sandbox (src/portable.cpp).
ApplicationWindow {
    id: w
    required property bool askable          // a permission can be given here
    required property var gate              // allow(): true when it was given
    property bool failed: false
    title: "AsheronWeb"; visible: true; color: Theme.bg
    width: Theme.px(560); height: column.implicitHeight + 64; minimumWidth: Theme.px(420)
    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 32 } spacing: 14
        Words { Layout.fillWidth: true; size: 24; font.weight: Font.DemiBold; wrapMode: Text.Wrap; text: w.askable ? "One step before you start" : "The sandbox is turned off on this PC" }
        Words { Layout.fillWidth: true; color: Theme.dim; wrapMode: Text.Wrap; elide: Text.ElideNone; lineHeight: 1.3
            text: w.askable ? "AsheronWeb keeps every website in a sandbox, so a bad site cannot reach your files. Ubuntu only allows that for programs it knows.\n\nAllow it once for AsheronWeb. Your PC asks for your password. If you move the file later, you are asked again."
                            : "AsheronWeb keeps every website in a sandbox, so a bad site cannot reach your files. This system does not allow sandboxes for normal users, and AsheronWeb does not run without one.\n\nThe person who manages this PC can allow it: user.max_user_namespaces must not be 0, and kernel.unprivileged_userns_clone, if it exists, must be 1." }
        Words { visible: w.failed; Layout.fillWidth: true; wrapMode: Text.Wrap; elide: Text.ElideNone; color: Theme.accent; text: "The permission was not given. If no password was asked, move the file to a folder with a simple name, such as Applications in your home folder, and try again." }
        RowLayout { spacing: 8
            PlateButton { visible: w.askable; main: true; text: "Allow"; onClicked: { w.failed = false; if (!w.gate.allow()) w.failed = true } }
            PlateButton { text: "Close"; onClicked: Qt.exit(1) }
        }
    }
}
