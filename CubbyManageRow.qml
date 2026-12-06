import QtQuick
import "Strings.js" as Strings

// One row of the Manage screen: drag handle, 32px icon, name, Bar|Cubby
// selector. fromBar says which side this row is drawn on today (so the
// selector highlights the right half); clicking the OTHER half, or
// dropping this row's drag marker on the other list, both call
// switchToOther() -- the same move either way.
Item {
  id: root
  required property string rowId
  required property string rowName
  required property string rowGlyph
  // 0.3.7: cor própria do ícone (vazia = cor do texto, como na 0.3.6).
  property color rowGlyphColor: "transparent"
  required property bool fromBar
  required property string fontFamily
  required property string textFontFamily
  required property color foreground
  required property color dimColor
  required property color surfaceColor
  required property color accentColor
  required property string dragKeyOut

  signal switchToOther()

  height: 46

  Rectangle {
    id: dragMarker
    width: 10
    height: 10
    radius: 3
    visible: false
    color: root.accentColor
    Drag.active: dragArea.drag.active
    Drag.keys: [root.dragKeyOut]
    Drag.hotSpot.x: width / 2
    Drag.hotSpot.y: height / 2
    property string rowId: root.rowId
    parent: root
  }

  Row {
    anchors.fill: parent
    anchors.leftMargin: 8
    anchors.rightMargin: 8
    spacing: 10

    Item {
      id: grip
      width: 16
      height: parent.height
      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "\u22ee\u22ee"
        color: "#3b4261"
        font.family: root.fontFamily
        font.pixelSize: 11
        rotation: 90
      }
      MouseArea {
        id: dragArea
        anchors.fill: parent
        drag.target: dragMarker
        onPressed: { dragMarker.x = grip.x; dragMarker.y = grip.y; dragMarker.visible = true }
        onReleased: { dragMarker.Drag.drop(); dragMarker.visible = false }
      }
    }

    Rectangle {
      width: 32
      height: 32
      radius: 9
      color: root.surfaceColor
      anchors.verticalCenter: parent.verticalCenter
      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: root.rowGlyph
        color: root.rowGlyphColor.a > 0 ? root.rowGlyphColor : root.foreground
        font.family: root.fontFamily
        font.pixelSize: 15
      }
    }

    Text {
      width: parent.width - 16 - 32 - 118 - 30
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.rowName
      color: root.foreground
      font.family: root.textFontFamily
      font.pixelSize: 14
      elide: Text.ElideRight
    }

    Rectangle {
      id: seg
      anchors.verticalCenter: parent.verticalCenter
      width: 108
      height: 24
      radius: 8
      color: "#16161e"
      border.width: 1
      border.color: "#3b4261"

      Rectangle {
        x: 2
        y: 2
        width: parent.width / 2 - 3
        height: parent.height - 4
        radius: 6
        color: root.fromBar ? "#3b4261" : "transparent"
      }
      Rectangle {
        x: parent.width / 2 + 1
        y: 2
        width: parent.width / 2 - 3
        height: parent.height - 4
        radius: 6
        color: root.fromBar ? "transparent" : root.accentColor
      }

      Row {
        anchors.fill: parent
        Item {
          width: parent.width / 2
          height: parent.height
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: Strings.text.barSeg
            color: root.fromBar ? root.foreground : root.dimColor
            font.family: root.textFontFamily
            font.pixelSize: 12
            font.bold: root.fromBar
          }
          MouseArea { anchors.fill: parent; enabled: !root.fromBar; onClicked: root.switchToOther() }
        }
        Item {
          width: parent.width / 2
          height: parent.height
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: Strings.text.cubbySeg
            color: !root.fromBar ? Qt.rgba(0, 0, 0, 0.85) : root.dimColor
            font.family: root.textFontFamily
            font.pixelSize: 12
            font.bold: !root.fromBar
          }
          MouseArea { anchors.fill: parent; enabled: root.fromBar; onClicked: root.switchToOther() }
        }
      }
    }
  }
}
