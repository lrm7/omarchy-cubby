import QtQuick
import "Strings.js" as Strings

// "Tidy up your bar" (first run) / "Bring icons from my bar" (opened by
// hand): Clara's cubby-ux LEIAME rules 8 and 13. Nothing here ever moves an
// icon by itself -- only the Move button does, and only once pressed.
// "Not now" (or closing) leaves shell.json untouched; Cubby's own
// first-run-shown state was already saved before this screen ever opened
// (see BarWidget.qml loadCubbyState), not here.
Column {
  id: root
  required property bool firstRun
  required property string fontFamily
  required property string textFontFamily
  required property color foreground
  required property color dimColor
  required property color surfaceColor
  required property color accentColor
  required property bool scanning
  required property var rows
  required property var checked

  signal toggleChecked(string id)
  signal selectAll()
  signal move()
  signal dismiss()

  readonly property int checkedCount: {
    var n = 0
    for (var i = 0; i < rows.length; i++) if (checked[rows[i].id]) n++
    return n
  }

  spacing: 0

  Column {
    width: root.width
    topPadding: 16
    leftPadding: 16
    rightPadding: 16
    bottomPadding: 8
    spacing: 8

    Row {
      spacing: 8
      Text {
        textFormat: Text.PlainText
        text: "\uf009"
        color: root.accentColor
        font.family: root.fontFamily
        font.pixelSize: 17
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        textFormat: Text.PlainText
        text: root.firstRun ? Strings.text.firstRunTitle : Strings.text.bringScreenTitle
        color: root.foreground
        font.family: root.textFontFamily
        font.pixelSize: 17
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
      }
    }
    Text {
      width: root.width - 32
      wrapMode: Text.WordWrap
      textFormat: Text.PlainText
      text: root.firstRun ? Strings.text.firstRunBody : Strings.text.firstRunBody
      color: root.dimColor
      font.family: root.textFontFamily
      font.pixelSize: 13
    }
  }

  Text {
    visible: root.scanning
    x: 16
    textFormat: Text.PlainText
    text: Strings.text.busy
    color: root.dimColor
    font.family: root.textFontFamily
    font.pixelSize: 13
    bottomPadding: 10
  }

  // 0.3.4 fix (achado na caixa, item 16): era um Row com filhos usando
  // anchors.left/anchors.right -- Row posiciona os filhos sozinho (em x),
  // então esses anchors brigam com ele e o Qt avisa "Row will not
  // function" em tempo de execução. Item não impõe layout, então os
  // anchors funcionam normalmente.
  Item {
    visible: !root.scanning
    width: root.width
    height: 26
    Text {
      anchors.left: parent.left
      anchors.leftMargin: 16
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: Strings.fmt(Strings.text.foundIcons, [root.rows.length])
      color: root.dimColor
      font.family: root.textFontFamily
      font.pixelSize: 11
      font.capitalization: Font.AllUppercase
      font.letterSpacing: 0.5
    }
    Text {
      visible: root.rows.length > 0
      anchors.right: parent.right
      anchors.rightMargin: 16
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: Strings.text.selectAll
      color: root.accentColor
      font.family: root.textFontFamily
      font.pixelSize: 11
      MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: root.selectAll() }
    }
  } // Item (ver nota acima sobre "Row will not function")

  Text {
    visible: !root.scanning && root.rows.length === 0
    x: 16
    width: root.width - 32
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: Strings.text.noIconsToBring
    color: root.dimColor
    font.family: root.textFontFamily
    font.pixelSize: 13
    bottomPadding: 10
  }

  Grid {
    visible: !root.scanning && root.rows.length > 0
    x: 4
    width: root.width - 8
    columns: 2

    Repeater {
      model: root.rows
      delegate: Item {
        id: checkRow
        required property var modelData
        width: (root.width - 8) / 2
        height: 32

        readonly property bool isChecked: !!root.checked[modelData.id]

        Row {
          anchors.fill: parent
          anchors.leftMargin: 8
          spacing: 8

          Rectangle {
            width: 18
            height: 18
            radius: 5
            anchors.verticalCenter: parent.verticalCenter
            color: checkRow.isChecked ? root.accentColor : "transparent"
            border.width: 1.5
            border.color: checkRow.isChecked ? root.accentColor : "#3b4261"
            Text {
              visible: checkRow.isChecked
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "\uf00c"
              color: "#16161e"
              font.family: root.fontFamily
              font.pixelSize: 9
            }
          }
          Rectangle {
            width: 28
            height: 28
            radius: 8
            color: root.surfaceColor
            anchors.verticalCenter: parent.verticalCenter
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: modelData.glyph
              color: modelData.color || root.foreground
              font.family: root.fontFamily
              font.pixelSize: 13
            }
          }
          Text {
            width: parent.width - 18 - 28 - 20
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: modelData.name
            color: root.foreground
            font.family: root.textFontFamily
            font.pixelSize: 13
            elide: Text.ElideRight
          }
        }
        MouseArea { anchors.fill: parent; onClicked: root.toggleChecked(modelData.id) }
      }
    }
  }

  // 0.3.4 fix (achado na caixa, itens 3 e 16): era um Row (mesmo problema
  // de anchors dos blocos acima) E a última Text usava uma largura
  // calculada à mão (root.width - moveBtn.width - 10 - 60 - 32, com "60"
  // chutando a largura do texto "Agora não"). Quando o texto real de
  // "Agora não" era mais largo que o chute, a hint ficava espremida e
  // cortava ("Ago…"). Virou Item e a hint passou a ser ancorada depois do
  // texto "Agora não" de verdade (notNowText.right), sem contas de
  // largura.
  //
  // 0.3.5 fix (prova da caixa, F4 do brief): isso ainda cortava -- com o
  // botão "Mover N ícones para o Cubby" largo (N de dois algarismos) mais
  // "Agora não" na mesma linha, não sobrava quase nenhum espaço para a
  // dica ao lado, que elidia quase no primeiro caractere ("Agora n…").
  // Correção pedida: a dica vai para a PRÓPRIA linha, embaixo dos
  // botões, alinhada à direita, sem elide -- nunca mais compete por
  // espaço com o botão nem com "Agora não".
  Item {
    width: root.width
    height: moveBtn.y + moveBtn.height + 6 + hintText.implicitHeight + 14

    Rectangle {
      id: moveBtn
      x: 16
      y: 14
      radius: 8
      color: root.accentColor
      opacity: root.checkedCount > 0 ? 1 : 0.5
      width: moveLabel.implicitWidth + 28
      height: 32
      Text {
        id: moveLabel
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: Strings.fmt(Strings.text.moveButton, [root.checkedCount])
        color: "#16161e"
        font.family: root.textFontFamily
        font.pixelSize: 13
        font.bold: true
      }
      MouseArea { anchors.fill: parent; enabled: root.checkedCount > 0; onClicked: root.move() }
    }
    Text {
      id: notNowText
      anchors.left: moveBtn.right
      anchors.leftMargin: 10
      anchors.verticalCenter: moveBtn.verticalCenter
      textFormat: Text.PlainText
      text: Strings.text.notNow
      color: root.dimColor
      font.family: root.textFontFamily
      font.pixelSize: 13
      MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: root.dismiss() }
    }
    Text {
      id: hintText
      anchors.top: moveBtn.bottom
      anchors.topMargin: 6
      anchors.left: parent.left
      anchors.leftMargin: 16
      anchors.right: parent.right
      anchors.rightMargin: 16
      horizontalAlignment: Text.AlignRight
      wrapMode: Text.WordWrap
      textFormat: Text.PlainText
      text: Strings.text.notNowHint
      color: root.dimColor
      font.family: root.textFontFamily
      font.pixelSize: 11
    }
  } // Item (ver nota acima sobre "Row will not function")
}
