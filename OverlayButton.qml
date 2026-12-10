import QtQuick

Rectangle {
  id: button
  property string text: ""
  property color foreground: "#eeeeee"
  property color background: "#161b22"
  property color accent: "#88aaff"
  property string fontFamily: "sans-serif"
  property int pixelSize: 13
  property int padding: 10
  property bool subtle: false
  property bool active: false
  signal clicked()
  implicitWidth: label.implicitWidth + padding * 2
  implicitHeight: pixelSize + padding * 2
  color: button.active
    ? button.accent
    : Qt.rgba(accent.r, accent.g, accent.b,
        pointer.containsMouse && button.enabled ? 0.22 : (button.subtle ? 0 : 0.08))
  border.width: activeFocus ? 1 : (button.subtle && !pointer.containsMouse ? 0 : 1)
  border.color: button.active || activeFocus || (pointer.containsMouse && button.enabled)
    ? accent : Qt.rgba(foreground.r, foreground.g, foreground.b, 0.22)
  opacity: enabled ? 1 : 0.4
  Accessible.role: Accessible.Button
  Accessible.name: text
  Accessible.onPressAction: { if (button.enabled) clicked() }
  activeFocusOnTab: true
  Keys.onReturnPressed: function (event) { if (button.enabled) { clicked(); event.accepted = true } }
  Keys.onSpacePressed: function (event) { if (button.enabled) { clicked(); event.accepted = true } }
  Text {
    id: label
    anchors.centerIn: parent
    text: button.text
    textFormat: Text.PlainText
    color: button.active ? button.background : button.foreground
    font.family: button.fontFamily
    font.pixelSize: button.pixelSize
    font.weight: button.active ? Font.Bold : Font.Normal
  }
  MouseArea {
    id: pointer
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: button.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: { if (button.enabled) button.clicked() }
  }
}
