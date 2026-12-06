import QtQuick

// One grid of fixed, static icon+name tiles (Clara's cubby-ux LEIAME rules
// 2 and 4): a 42px square (radius 11, surface background) holding a 22px
// icon, the name below (12px, up to 2 lines), hover shows a tooltip and a
// slightly lighter square, click opens the real panel, right-click shows
// the real menu. Used for both the member grid (a cached glyph per id) and
// the SNI "Apps"/"Programas" row (each item's own tray icon image) — set
// isSni to switch which lookup functions are used.
Item {
  id: root
  required property int columns
  required property var model
  required property string fontFamily
  // Glyphs (Nerd Font Private-Use-Area codepoints) keep fontFamily; names
  // and the tooltip use the system's own sans font instead (0.3.4 visual
  // difference request), which is why the two are separate props.
  required property string textFontFamily
  required property color foreground
  required property color dimColor
  required property color surfaceColor
  required property color surfaceHoverColor
  property bool isSni: false
  // Member mode:
  property var nameFor: null
  property var glyphFor: null
  // 0.3.7: cor própria de cada ícone (ver iconColorFor em BarWidget.qml) e,
  // quando o plugin desenha uma imagem em vez de um glifo, a própria imagem,
  // com as cores dela. Sem essas funções, tudo fica como na 0.3.6.
  property var colorFor: null
  property var imageFor: null
  // SNI mode:
  property var iconFor: null
  property var tooltipFor: null

  signal tilePressed(var item)
  signal tileRightPressed(var item)

  readonly property int cellWidth: Math.floor(width / Math.max(1, columns))
  readonly property int rowCount: Math.ceil((model ? model.length : 0) / Math.max(1, columns))
  implicitHeight: rowCount * 92
  height: implicitHeight

  Grid {
    id: grid
    width: parent.width
    columns: root.columns

    Repeater {
      model: root.model
      delegate: Item {
        id: tile
        required property var modelData
        width: root.cellWidth
        height: 92

        readonly property string tileName: root.isSni
          ? (root.nameFor ? String(root.nameFor(modelData) || "") : "")
          : (root.nameFor ? String(root.nameFor(modelData) || "") : "")

        property bool hovered: false
        readonly property string memberImage: (!root.isSni && root.imageFor) ? String(root.imageFor(modelData) || "") : ""

        Rectangle {
          anchors.fill: parent
          anchors.margins: 2
          radius: 10
          color: tile.hovered ? root.surfaceColor : "transparent"

          Column {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 10
            spacing: 7
            width: parent.width

            Rectangle {
              anchors.horizontalCenter: parent.horizontalCenter
              width: 42
              height: 42
              radius: 11
              color: tile.hovered ? root.surfaceHoverColor : root.surfaceColor

              Text {
                visible: !root.isSni && tile.memberImage === ""
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.glyphFor ? String(root.glyphFor(tile.modelData) || "") : ""
                color: root.colorFor ? (root.colorFor(tile.modelData) || root.foreground) : root.foreground
                font.family: root.fontFamily
                font.pixelSize: 20
              }
              Image {
                visible: !root.isSni && tile.memberImage !== ""
                anchors.centerIn: parent
                width: 22
                height: 22
                fillMode: Image.PreserveAspectFit
                source: tile.memberImage
              }
              Image {
                visible: root.isSni
                anchors.centerIn: parent
                width: 22
                height: 22
                fillMode: Image.PreserveAspectFit
                source: root.iconFor ? String(root.iconFor(tile.modelData) || "") : ""
              }
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              width: Math.min(84, parent.width - 4)
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              text: tile.tileName
              color: root.foreground
              font.family: root.textFontFamily
              font.pixelSize: 12
              // 0.3.4 fix (diferença visual pedida): WordWrap só quebra em
              // espaço -- um nome de uma palavra só ("Superwhisper",
              // "CoolerControl") nunca quebrava e acabava cortado pelo
              // elide. Wrap tenta quebrar na palavra e, se não couber,
              // quebra no meio dela mesmo, sem cortar.
              wrapMode: Text.Wrap
              maximumLineCount: 2
              elide: Text.ElideRight
            }
          }
        }

        // The hover tooltip ("Open <name> · right-click for options").
        Rectangle {
          visible: tile.hovered && root.tooltipFor
          x: (tile.width - width) / 2
          y: -tooltipText.implicitHeight - 14
          width: tooltipText.implicitWidth + 18
          height: tooltipText.implicitHeight + 12
          radius: 7
          color: root.surfaceColor
          z: 10
          Text {
            id: tooltipText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.tooltipFor ? String(root.tooltipFor(tile.tileName) || "") : ""
            color: root.foreground
            font.family: root.textFontFamily
            font.pixelSize: 12
          }
        }

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
          onEntered: tile.hovered = true
          onExited: tile.hovered = false
          onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) {
              root.tileRightPressed(tile.modelData)
            } else if (mouse.button === Qt.MiddleButton && root.isSni) {
              try { tile.modelData.secondaryActivate() } catch (e) {}
            } else {
              root.tilePressed(tile.modelData)
            }
          }
        }
      }
    }
  }
}
