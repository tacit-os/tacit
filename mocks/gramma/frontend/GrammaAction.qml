import QtQuick
import Tacit.Kit as K

K.WordAction {
    implicitWidth: wordsWidth
    width: implicitWidth
    // Where its wash ends on the right: the wash reaches a medium step past the words, and a menu or chooser it
    // opens lines up with that edge rather than with the words.
    readonly property real reach: width + K.Kit.tokens.space.m
}
