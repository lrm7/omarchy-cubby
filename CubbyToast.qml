import QtQuick

// The 8s toast (Clara's cubby-ux LEIAME rules 9 and 12): a check on success
// (or a warning on failure), the message, the action ("Undo" or "OK") in the
// accent color, and a 2px line that runs out over the same 8 seconds.
Item {
  id: root
  required property string text
  required property string undoText
  required property color okColor
  property bool success: true
  required property color accentColor
  required property color surfaceColor
  required property color foreground
  required property string fontFamily
  required property string textFontFamily

  signal undo()

  height: visible ? (box.height + 12) : 0
  clip: true

  Rectangle {
    id: box
    x: 12
    y: 6
    width: parent.width - 24
    height: row.implicitHeight + 20
    radius: 10
    color: root.surfaceColor
    clip: true

    Row {
      id: row
      x: 12
      y: 10
      width: parent.width - 24
      spacing: 12

      Text {
        textFormat: Text.PlainText
        text: root.success ? "\uf00c" : "\uf071"
        color: root.success ? root.okColor : "#e0af68"
        font.family: root.fontFamily
        font.pixelSize: 13
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        width: parent.width - 100
        textFormat: Text.PlainText
        text: root.text
        color: root.foreground
        font.family: root.textFontFamily
        font.pixelSize: 13
        elide: Text.ElideRight
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        textFormat: Text.PlainText
        text: root.undoText
        color: root.accentColor
        font.family: root.textFontFamily
        font.pixelSize: 13
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
        MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: root.undo() }
      }
    }

    Rectangle {
      id: progress
      anchors.left: parent.left
      anchors.bottom: parent.bottom
      height: 2
      width: parent.width
      color: root.accentColor
    }
  }

  onVisibleChanged: {
    if (visible) {
      progress.width = box.width
      progressAnim.restart()
    } else {
      progressAnim.stop()
    }
  }

  NumberAnimation {
    id: progressAnim
    target: progress
    property: "width"
    from: box.width
    to: 0
    duration: 8000
    easing.type: Easing.Linear
  }
}
