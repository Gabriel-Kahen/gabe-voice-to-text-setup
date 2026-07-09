import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
  PanelWindow {
    anchors.top: true
    margins.top: 68
    implicitWidth: 54
    implicitHeight: 54
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "f5-voice-to-text"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.exclusionMode: ExclusionMode.Ignore

    Item {
      anchors.fill: parent

      Rectangle {
        anchors.centerIn: parent
        width: 38
        height: 38
        radius: width / 2
        color: "#57b8ff"
        opacity: 0.18

        SequentialAnimation on scale {
          loops: Animation.Infinite
          NumberAnimation { from: 0.82; to: 1.42; duration: 950; easing.type: Easing.OutCubic }
          PauseAnimation { duration: 80 }
          NumberAnimation { from: 1.42; to: 0.82; duration: 0 }
        }

        SequentialAnimation on opacity {
          loops: Animation.Infinite
          NumberAnimation { from: 0.22; to: 0.0; duration: 950; easing.type: Easing.OutCubic }
          PauseAnimation { duration: 80 }
          NumberAnimation { from: 0.0; to: 0.22; duration: 0 }
        }
      }

      Rectangle {
        anchors.centerIn: parent
        width: 24
        height: 24
        radius: width / 2
        color: "#57b8ff"
        opacity: 0.2

        SequentialAnimation on scale {
          loops: Animation.Infinite
          NumberAnimation { from: 0.92; to: 1.08; duration: 520; easing.type: Easing.InOutSine }
          NumberAnimation { from: 1.08; to: 0.92; duration: 520; easing.type: Easing.InOutSine }
        }
      }

      Rectangle {
        anchors.centerIn: parent
        width: 13
        height: 13
        radius: width / 2
        color: "#7bc7ff"
        border.color: "#d7efff"
        border.width: 1

        SequentialAnimation on opacity {
          loops: Animation.Infinite
          NumberAnimation { from: 0.95; to: 0.68; duration: 520; easing.type: Easing.InOutSine }
          NumberAnimation { from: 0.68; to: 0.95; duration: 520; easing.type: Easing.InOutSine }
        }
      }
    }
  }
}
