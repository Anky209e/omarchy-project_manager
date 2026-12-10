pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

ListView {
  id: menu
  property var actions: []
  property int selectedIndex: 0
  property bool keyboardActive: false
  property color foreground: "#eeeeee"
  property color selectedBackground: "#334455"
  property color selectionBorder: "#88aaff"
  property color hoverBackground: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.07)
  property color divider: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.20)
  property color selectedText: "#ffffff"
  property color accent: "#88aaff"
  property string fontFamily: "sans-serif"
  property int bodySize: 14
  property int captionSize: 12
  property int rowHeight: 32
  property int padding: 10
  property int cornerRadius: 0
  property bool pointerPrimed: false
  property real lastPointerX: 0
  property real lastPointerY: 0
  signal selectionRequested(int index)
  signal actionRequested(int index)
  clip: true
  spacing: 2
  boundsBehavior: Flickable.StopAtBounds
  ScrollBar.vertical: ScrollBar {
    policy: menu.contentHeight > menu.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
    width: 3
    contentItem: Rectangle {
      implicitWidth: 3
      radius: 0
      color: Qt.rgba(menu.foreground.r, menu.foreground.g, menu.foreground.b, 0.30)
    }
    background: Item {}
  }
  model: entries
  section.property: "groupName"
  section.criteria: ViewSection.FullString
  section.delegate: Item {
    required property string section
    width: menu.width
    height: menu.captionSize + menu.padding + 6
    Text {
      anchors.left: parent.left
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 5
      text: parent.section.toUpperCase()
      textFormat: Text.PlainText
      color: menu.accent
      font.family: menu.fontFamily
      font.pixelSize: menu.captionSize
      font.weight: Font.Bold
      font.letterSpacing: 1
    }
  }

  function resetPointer() {
    pointerPrimed = false
    lastPointerX = 0
    lastPointerY = 0
  }

  function pointerMoved(item, mouse) {
    var pt = item.mapToItem(menu, mouse.x, mouse.y)
    if (!pointerPrimed) {
      pointerPrimed = true
      lastPointerX = pt.x
      lastPointerY = pt.y
      return false
    }
    if (Math.abs(pt.x - lastPointerX) <= 1 && Math.abs(pt.y - lastPointerY) <= 1) return false
    lastPointerX = pt.x
    lastPointerY = pt.y
    return true
  }

  function populate() {
    resetPointer()
    entries.clear()
    for (var i = 0; i < actions.length; i++) {
      var a = actions[i]
      entries.append({title: a.label, shortcut: a.hint || "", groupName: a.group || "Open",
        actionable: a.enabled !== false, reason: a.disabledReason || ""})
    }
  }
  onActionsChanged: populate()
  Component.onCompleted: populate()
  ListModel { id: entries }

  delegate: Rectangle {
    id: row
    required property int index
    required property string title
    required property string shortcut
    required property bool actionable
    required property string reason
    readonly property bool highlighted: menu.keyboardActive && index === menu.selectedIndex
    width: menu.width
    height: menu.rowHeight + (reason ? menu.captionSize + 4 : 0)
    radius: menu.cornerRadius
    color: highlighted ? menu.selectedBackground : (pointer.containsMouse ? menu.hoverBackground : "transparent")
    border.width: highlighted ? 1 : 0
    border.color: highlighted ? menu.accent : "transparent"
    Accessible.role: Accessible.Button
    Accessible.name: title + (reason ? ". " + reason : "")
    Accessible.onPressAction: { if (actionable) menu.actionRequested(index) }

    Column {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: menu.padding
      anchors.rightMargin: menu.padding
      anchors.verticalCenter: parent.verticalCenter
      spacing: 3
      Row {
        width: parent.width
        spacing: menu.padding
        Text {
          width: Math.max(0, parent.width - hint.implicitWidth - parent.spacing)
          text: menu.keyboardActive ? ((row.highlighted ? "> " : "  ") + row.title) : row.title
          textFormat: Text.PlainText
          color: row.highlighted ? menu.selectedText : menu.foreground
          opacity: row.actionable ? 1 : 0.72
          font.family: menu.fontFamily
          font.pixelSize: menu.bodySize
          font.weight: row.highlighted ? Font.DemiBold : Font.Normal
          elide: Text.ElideRight
        }
        Text {
          id: hint
          text: row.shortcut
          textFormat: Text.PlainText
          color: row.highlighted ? menu.selectedText : menu.foreground
          opacity: row.actionable ? 0.8 : 0.45
          font.family: menu.fontFamily
          font.pixelSize: menu.captionSize
        }
      }
      Text {
        width: parent.width
        visible: row.reason.length > 0
        text: row.reason
        textFormat: Text.PlainText
        color: row.highlighted ? menu.selectedText : menu.foreground
        opacity: 0.76
        font.family: menu.fontFamily
        font.pixelSize: menu.captionSize
        elide: Text.ElideRight
      }
    }
    MouseArea {
      id: pointer
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: row.actionable ? Qt.PointingHandCursor : Qt.ArrowCursor
      onPositionChanged: function (mouse) {
        if (menu.pointerMoved(row, mouse)) menu.selectionRequested(row.index)
      }
      onClicked: {
        menu.selectionRequested(row.index)
        if (row.actionable) menu.actionRequested(row.index)
      }
    }
  }
}
