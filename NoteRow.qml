import QtQuick
import qs.Commons

// One note in a list. Shared by the bar popup and the full panel so both
// surfaces stay identical — same type scale, same single foreground colour at
// two opacities, no second hue anywhere. In the panel's folders view a row
// can also be a folder: an arrow, the name, and its note count where the age
// goes, indented by `depth`.
Rectangle {
  id: root

  property string title: ""
  property string folder: ""
  property string age: ""
  property bool selected: false
  property color foreground: Color.foreground
  property bool compact: false
  property bool isFolder: false
  property bool expanded: false
  property int depth: 0

  readonly property color secondary: Util.alpha(foreground, 0.55)

  signal pressed()
  signal activated()

  height: compact ? Style.space(34) : Style.space(46)
  color: selected
    ? Util.alpha(foreground, 0.10)
    : (mouse.containsMouse ? Util.alpha(foreground, 0.06) : "transparent")

  Text {
    id: arrow
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left
    anchors.leftMargin: Style.space(10) + root.depth * Style.space(14)
    width: root.isFolder ? implicitWidth : 0
    visible: root.isFolder
    text: root.expanded ? "\u25be" : "\u25b8"
    textFormat: Text.PlainText
    color: root.secondary
    font.family: Style.font.family
    font.pixelSize: root.compact ? Style.font.bodySmall : Style.font.body
  }

  Column {
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: arrow.right
    anchors.right: ageLabel.left
    anchors.leftMargin: root.isFolder ? Style.space(6) : 0
    anchors.rightMargin: Style.space(6)
    spacing: Style.space(1)

    Text {
      width: parent.width
      text: root.title
      textFormat: Text.PlainText
      color: root.foreground
      font.family: Style.font.family
      font.pixelSize: root.compact ? Style.font.bodySmall : Style.font.body
      font.bold: root.isFolder
      elide: Text.ElideRight
    }

    Text {
      width: parent.width
      text: root.folder
      textFormat: Text.PlainText
      visible: root.folder !== "" && !root.compact
      color: root.secondary
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      elide: Text.ElideLeft
    }
  }

  Text {
    id: ageLabel
    anchors.right: parent.right
    anchors.rightMargin: Style.space(10)
    anchors.verticalCenter: parent.verticalCenter
    text: root.age
    textFormat: Text.PlainText
    color: root.secondary
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton
    cursorShape: Qt.PointingHandCursor
    hoverEnabled: true
    onPressed: root.pressed()
    onClicked: root.activated()
  }
}
