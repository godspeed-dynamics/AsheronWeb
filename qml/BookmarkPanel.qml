import QtQuick
import QtQuick.Layouts
import AsheronWeb.Core

Panel {
    id: p
    required property var win
    property url address
    width: Theme.px(320)
    function edit(url, title) { address = url; name.text = title; open(); name.forceActiveFocus(); name.selectAll() }
    function keep() { Store.addBookmark(address, name.text.trim()); close() }
    focus: true
    contentItem: ColumnLayout {
        spacing: 10
        Words { text: "Bookmark"; size: 16; font.weight: Font.DemiBold }
        Field { id: name; Layout.fillWidth: true; onAccepted: p.keep() }
        RowLayout {
            Layout.alignment: Qt.AlignRight; spacing: 8
            PlateButton { text: "Remove"; onClicked: { Store.removeBookmark(p.address); p.close() } }
            PlateButton { text: "Save"; main: true; onClicked: p.keep() }
        }
    }
}
