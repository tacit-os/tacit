import QtQuick
import Tacit.Kit as K
import "mail-store.js" as Store

TextEdit {
    id: body

    required property string source
    property int bodyWeight: t.weight.regular
    required property string ink
    required property string query
    readonly property var paragraphs: Store.visibleBodyParagraphs(source)
    readonly property var t: K.Kit.tokens

    visible: source.trim() !== ""
    readOnly: true
    selectByMouse: true
    persistentSelection: false
    wrapMode: TextEdit.Wrap
    textFormat: query.trim() ? TextEdit.RichText : TextEdit.PlainText
    color: t["ink" + ink.charAt(0).toUpperCase() + ink.slice(1)] ?? t.inkMeta
    selectedTextColor: t.inkOnAccent
    selectionColor: t.accent
    font.family: t.font.main
    font.pixelSize: t.size.body
    font.weight: body.bodyWeight
    font.variableAxes: ({wght: body.bodyWeight, wdth: 100})
    font.hintingPreference: Font.PreferNoHinting
    renderType: TextEdit.NativeRendering
    cursorVisible: false
    Accessible.role: Accessible.StaticText

    text: query.trim() ? paragraphs.map(paragraph =>
        '<p style="margin:0 0 ' + t.space.m + 'px;line-height:130%">'
        + Store.highlight(paragraph, query, t.inkOnAccent, t.accent) + '</p>').join("") : paragraphs.join("\n\n")
}
