import QtQuick
import qs.services

// A Material Symbols glyph for the trie launcher, named by its ligature
// ("terminal"). Mirrors dhr-launcher's Glyph so the terminal badge matches.
Text {
    property bool filled: false
    property int weight: 500

    font.family: Theme.iconFont
    font.variableAxes: ({ "FILL": filled ? 1 : 0, "wght": weight })
    color: Theme.text
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
}
