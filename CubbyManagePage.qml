import QtQuick
import "Strings.js" as Strings

// "Manage Cubby" (Clara's cubby-ux LEIAME rule 7): two lists with counts,
// each row a drag handle + icon + name + a Bar|Cubby 2-part selector.
// Dragging a row onto the other list does the same move as the selector;
// every change applies right away, no Save button.
//
// Drag-and-drop here is best effort: the grip starts a Drag on a small
// marker (not the row itself, so Column's own layout of the row never
// fights the drag), and each list is a DropArea keyed by direction. The
// move it triggers is the exact same moveToCubby/moveToBar the selector
// uses and so is exercised by the same tests; the drag gesture's own visual
// polish is unverified here (no compositor on this desk -- see RELATORIO).
Column {
  id: root
  required property var barRows
  required property var cubbyRows
  required property string fontFamily
  required property string textFontFamily
  required property color foreground
  required property color dimColor
  required property color surfaceColor
  required property color accentColor

  signal back()
  signal moveToCubby(string id)
  signal moveToBar(string id)
  signal bringMore()

  spacing: 0

  // 0.3.4 fix (achado na caixa, item 16): era um Row com 3 Text usando
  // anchors.left/anchors.right -- "Row will not function".
  Item {
    width: root.width
    height: 44
    Text {
      anchors.left: parent.left
      anchors.leftMargin: 12
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: "\uf060"
      color: root.dimColor
      font.family: root.fontFamily
      font.pixelSize: 14
      MouseArea { anchors.fill: parent; anchors.margins: -8; onClicked: root.back() }
    }
    Text {
      anchors.left: parent.left
      anchors.leftMargin: 34
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: Strings.text.manageTitle
      color: root.foreground
      font.family: root.textFontFamily
      font.pixelSize: 15
      font.bold: true
    }
    Text {
      anchors.right: parent.right
      anchors.rightMargin: 16
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: Strings.text.manageSubtitle
      color: root.dimColor
      font.family: root.textFontFamily
      font.pixelSize: 12
    }
  }

  // 0.3.4 fix (achado na caixa, item 17): as duas listas eram Columns
  // soltas direto no painel -- com a bandeja cheia (11 itens) mais a
  // barra, a tela inteira passava do limite do monitor e não tinha como
  // rolar para ver o resto. O Flickable abaixo tem altura própria (não
  // some além de maxListHeight) e rola por dentro; o resto do painel
  // (cabeçalho e rodapé) fica de fora, sempre visível.
  readonly property real maxListHeight: 320
  Flickable {
    id: listScroll
    width: root.width
    height: Math.min(root.maxListHeight, contentHeight)
    contentWidth: width
    contentHeight: barDrop.height + cubbyDrop.height
    clip: true
    boundsBehavior: Flickable.StopAtBounds

  DropArea {
    id: barDrop
    y: 0
    width: root.width
    height: barCol.implicitHeight
    keys: ["cubby-row-from-cubby"]
    onDropped: function(drop) { root.moveToBar(String(drop.source.rowId || "")) }

    Rectangle {
      anchors.fill: parent
      color: barDrop.containsDrag ? root.surfaceColor : "transparent"
      radius: 8
    }

    Column {
      id: barCol
      width: parent.width
      spacing: 0

      Text {
        x: 16
        topPadding: 12
        bottomPadding: 6
        textFormat: Text.PlainText
        text: Strings.text.onBar + " \u00b7 " + root.barRows.length
        color: root.dimColor
        font.family: root.textFontFamily
        font.pixelSize: 11
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 0.6
      }

      Repeater {
        model: root.barRows
        delegate: CubbyManageRow {
          required property var modelData
          width: barCol.width
          rowId: modelData.id
          rowName: modelData.name
          rowGlyph: modelData.glyph
          rowGlyphColor: modelData.color || "transparent"
          fromBar: true
          fontFamily: root.fontFamily
          textFontFamily: root.textFontFamily
          foreground: root.foreground
          dimColor: root.dimColor
          surfaceColor: root.surfaceColor
          accentColor: root.accentColor
          onSwitchToOther: root.moveToCubby(modelData.id)
          dragKeyOut: "cubby-row-from-bar"
        }
      }
    }
  }

  DropArea {
    id: cubbyDrop
    y: barDrop.height
    width: root.width
    height: cubbyCol.implicitHeight
    keys: ["cubby-row-from-bar"]
    onDropped: function(drop) { root.moveToCubby(String(drop.source.rowId || "")) }

    Rectangle {
      anchors.fill: parent
      color: cubbyDrop.containsDrag ? root.surfaceColor : "transparent"
      radius: 8
    }

    Column {
      id: cubbyCol
      width: parent.width
      spacing: 0

      Text {
        x: 16
        topPadding: 12
        bottomPadding: 6
        textFormat: Text.PlainText
        text: Strings.text.inCubby + " \u00b7 " + root.cubbyRows.length
        color: root.dimColor
        font.family: root.textFontFamily
        font.pixelSize: 11
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 0.6
      }

      Repeater {
        model: root.cubbyRows
        delegate: CubbyManageRow {
          required property var modelData
          width: cubbyCol.width
          rowId: modelData.id
          rowName: modelData.name
          rowGlyph: modelData.glyph
          rowGlyphColor: modelData.color || "transparent"
          fromBar: false
          fontFamily: root.fontFamily
          textFontFamily: root.textFontFamily
          foreground: root.foreground
          dimColor: root.dimColor
          surfaceColor: root.surfaceColor
          accentColor: root.accentColor
          onSwitchToOther: root.moveToBar(modelData.id)
          dragKeyOut: "cubby-row-from-cubby"
        }
      }
    }
  }
  } // Flickable listScroll (ver nota acima sobre rolagem)

  Item { width: 1; height: 8 }

  // 0.3.4 fix (achado na caixa, item 16): era um Row com um único filho
  // Rectangle usando anchors.fill -- "Row will not function".
  Item {
    width: root.width
    height: 40
    Rectangle {
      anchors.fill: parent
      color: "transparent"
      Text {
        anchors.left: parent.left
        anchors.leftMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: Strings.text.changesApply
        color: root.dimColor
        font.family: root.textFontFamily
        font.pixelSize: 12
      }
      Rectangle {
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        radius: 7
        color: root.surfaceColor
        width: bringMoreRow.implicitWidth + 18
        height: 24
        Row {
          id: bringMoreRow
          anchors.centerIn: parent
          spacing: 5
          Text { text: "\uf067"; color: root.dimColor; font.family: root.fontFamily; font.pixelSize: 10; anchors.verticalCenter: parent.verticalCenter }
          Text { text: Strings.text.bringMore; color: root.dimColor; font.family: root.textFontFamily; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea { anchors.fill: parent; onClicked: root.bringMore() }
      }
    }
  }
}
