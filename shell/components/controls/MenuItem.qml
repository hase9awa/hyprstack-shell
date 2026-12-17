import QtQuick

QtObject {
    required property string text
    property string icon
    property string trailingIcon
    property string activeIcon: icon
    property string activeText: text
    property var value
    // Optional custom row content, such as a slider, drawn instead of the
    // icon and text.
    property Component content: null

    signal clicked
}
