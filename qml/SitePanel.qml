import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtWebEngine
import AsheronWeb.Core

Panel {
    id: p
    required property var win
    readonly property var tab: win.currentTab
    width: Theme.px(340)
    contentItem: ColumnLayout {
        spacing: 10
        Words { text: p.tab ? p.tab.host || p.tab.title : ""; size: 16; font.weight: Font.DemiBold; Layout.fillWidth: true }
        RowLayout {
            spacing: 10
            Glyph { text: p.tab && p.tab.insecure ? "warning" : p.tab && p.tab.secure ? "lock" : "info"; color: p.tab && p.tab.insecure ? Theme.accent : Theme.dim; Layout.alignment: Qt.AlignTop }
            Words {
                Layout.fillWidth: true; wrapMode: Text.Wrap; elide: Text.ElideNone
                text: !p.tab ? "" : p.tab.internal ? "This page is part of AsheronWeb." : p.tab.badCertificate ? "You accepted a certificate that could not be checked. Someone could be reading along." : p.tab.insecure ? "The connection is not encrypted. Others on the network can read what you send." : p.tab.secure ? "The connection is encrypted." : "This is a file on your computer."
            }
        }
        RowLayout {
            visible: p.tab !== null && p.tab.web && Core.settings.shield
            spacing: 10
            Glyph { text: "shield"; color: Theme.dim }
            Words { Layout.fillWidth: true; text: !p.tab ? "" : p.tab.shielded ? (Shield.ready ? p.tab.blocked + " ads and trackers blocked" : "Filter lists are still loading") : "Ads are not blocked here" }
            PlateButton { text: p.tab && p.tab.shielded ? "Allow ads" : "Block ads"; onClicked: { Shield.setSite(p.tab.address, !p.tab.shielded); p.close(); p.tab.reload() } }
        }
        RowLayout {
            visible: p.opened && p.tab !== null && p.tab.web && Core.settings.popups && p.win.popupsAllowed(p.tab.host)
            spacing: 10
            Glyph { text: "web_asset"; color: Theme.dim }
            Words { Layout.fillWidth: true; text: "Pop-ups are allowed here" }
            PlateButton { text: "Block"; onClicked: { p.win.allowPopups(p.tab.host, false); p.close() } }
        }
        Repeater {
            model: p.opened && p.tab && p.tab.web ? p.win.profile.listPermissionsForOrigin(p.tab.address).filter(x => x.state === WebEnginePermission.State.Granted || x.state === WebEnginePermission.State.Denied) : []
            RowLayout {
                id: row
                required property var modelData
                Layout.fillWidth: true; spacing: 10
                Glyph { text: "tune"; color: Theme.dim }
                Words { Layout.fillWidth: true; text: p.win.permissionName(row.modelData.permissionType) + ": " + (row.modelData.state === WebEnginePermission.State.Granted ? "allowed" : "blocked") }
                PlateButton { text: "Reset"; onClicked: { row.modelData.reset(); p.close() } }
            }
        }
    }
}
