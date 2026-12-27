import QtQuick
import Quickshell
import Hyprstack.Images

Image {
    id: root

    property string path

    asynchronous: true
    fillMode: Image.PreserveAspectCrop
    // Before the first layout pass width and height are 0, and the provider
    // would decode the original file uncached just to throw the size away.
    // Wait for a real size so the request is a thumbnail from the start.
    source: path && width > 0 && height > 0 ? IUtils.urlForPath(path, fillMode) : ""
    sourceSize: {
        const dpr = (QsWindow.window as QsWindow)?.devicePixelRatio ?? 1;
        return Qt.size(width * dpr, height * dpr);
    }
}
