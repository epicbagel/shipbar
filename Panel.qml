import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Commons
import qs.Ui

Panel {
  id: root
  moduleName: "io.github.epicbagel.shipbar"

  // The base class hands the panel open/close/toggle over IPC, which is what
  // makes it bindable to a key. A target of its own, because the service
  // already answers to "shipbar" and two handlers cannot share one name.
  ipcTarget: "shipbar-panel"
  manageIpc: true

  readonly property var ship: bar && bar.shell ? bar.shell.serviceFor(moduleName) : null

  readonly property color foreground: bar ? bar.foreground : Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.5)
  readonly property color urgent: bar ? bar.urgent : Color.urgent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property bool showLabel: setting("showLabel", true) === true
  readonly property bool warnUnpushed: setting("warnUnpushed", false) === true

  // U+F135, a rocket. One identity glyph with state carried by colour, so the
  // widget keeps its shape while builds come and go.
  readonly property string glyph: "\uf135"

  // Settings live on the widget; the service is handed them rather than
  // reaching back into the bar for its own configuration.
  onShipChanged: applySettings()
  Component.onCompleted: applySettings()
  function applySettings() {
    if (!ship) return
    ship.pollSeconds = Number(setting("pollSeconds", 180)) || 180
    ship.activePollSeconds = Number(setting("activePollSeconds", 20)) || 20
    ship.notifications = setting("notifications", true) === true
  }

  readonly property color stateColor: {
    if (!ship || !ship.loaded) return Qt.darker(foreground, 1.6)
    if (ship.failed) return root.urgent
    if (ship.building) return Color.accent
    if (ship.unpushedCount > 0 && root.warnUnpushed) return Color.accent
    return foreground
  }

  // Text only when there is something to say. A failed build is a count, a
  // running one is a count, and otherwise the useful number is simply how long
  // it has been since anything shipped.
  readonly property string shortLabel: {
    if (!ship || !ship.loaded) return ""
    if (ship.state === "empty") return "0"
    if (ship.failedCount > 0) return String(ship.failedCount)
    if (ship.buildingCount > 0) return String(ship.buildingCount)
    if (ship.unpushedCount > 0 && root.warnUnpushed) return String(ship.unpushedCount)
    return ship.ago(ship.lastPush)
  }

  visible: true
  implicitWidth: button.implicitWidth
  implicitHeight: bar ? bar.barSize : Style.space(26)

  WidgetButton {
    id: button
    bar: root.bar
    anchors.centerIn: parent
    horizontalMargin: 14
    text: root.showLabel && root.shortLabel !== "" ? root.glyph + " " + root.shortLabel : root.glyph
    tooltipText: root.ship ? root.ship.headline() : "Shipbar"
    foreground: root.stateColor
    onPressed: function (btn) {
      if (btn === Qt.MiddleButton && root.ship) root.ship.refresh()
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    bar: root.bar
    anchorItem: button
    owner: root
    open: root.opened
    popoutSwitching: root.popoutSwitching
    popoutSwitchClosing: root.popoutSwitchClosing
    contentWidth: Style.space(400)
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Style.space(560))
    padding: Style.space(14)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(12)

      Text {
        width: parent.width
        text: root.ship ? root.ship.headline() : "Shipbar"
        color: root.ship && root.ship.failed ? root.urgent : root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.subtitle
        font.bold: true
        wrapMode: Text.Wrap
      }

      PanelSeparator { width: parent.width }

      PanelSectionHeader {
        text: "PROJECTS"
        foreground: root.foreground
        fontFamily: root.fontFamily
      }

      Repeater {
        model: root.ship ? root.ship.projects : []

        // Two lines per project: what it is and when it last moved, then what
        // the hosts made of it. Click opens the repo on GitHub.
        Rectangle {
          required property var modelData
          width: column.width
          height: rows.implicitHeight + Style.space(8)
          radius: Style.space(4)
          color: hover.hovered
                 ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.07)
                 : "transparent"

          HoverHandler { id: hover }
          TapHandler {
            onTapped: {
              if (root.ship && modelData) root.ship.openProject(modelData.name, "github")
              root.close()
            }
          }

          Column {
            id: rows
            width: parent.width - Style.space(8)
            x: Style.space(4)
            y: Style.space(4)
            spacing: Style.space(2)

            Row {
              width: parent.width
              Text {
                width: parent.width * 0.62
                elide: Text.ElideRight
                text: modelData ? String(modelData.name) : ""
                color: {
                  if (!modelData) return root.foreground
                  if (modelData.state === "failed") return root.urgent
                  if (modelData.state === "building") return Color.accent
                  return root.foreground
                }
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
              }
              Text {
                width: parent.width * 0.38
                horizontalAlignment: Text.AlignRight
                // A repo the token cannot see reads as "never pushed" unless
                // the difference is stated, so say so instead.
                text: {
                  if (!modelData || !root.ship) return ""
                  if (!modelData.found) return "not found"
                  return root.ship.ago(modelData.pushedAt)
                }
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
              }
            }

            Text {
              width: parent.width
              elide: Text.ElideRight
              text: {
                if (!modelData || !root.ship) return ""
                var bits = []
                var d = root.ship.deployWord(modelData)
                if (d !== "") bits.push(d)
                if (modelData.local && modelData.local.ahead > 0)
                  bits.push(modelData.local.ahead + " unpushed")
                if (modelData.local && modelData.local.dirty) bits.push("uncommitted")
                if (bits.length === 0) bits.push(modelData.repo ? String(modelData.repo) : "no remote")
                return bits.join("  ·  ")
              }
              color: modelData && modelData.state === "failed" ? root.urgent : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }
      }

      Text {
        visible: !!root.ship && root.ship.loaded && root.ship.projects.length === 0
        width: parent.width
        text: "Nothing watched yet. Run shipbar discover --write to seed the list from your project directory."
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.Wrap
      }

      PanelSeparator { width: parent.width }

      // Which of the three sources actually answered. A missing login is the
      // difference between "nothing is deployed" and "nobody asked".
      Row {
        width: parent.width
        Text {
          width: parent.width / 2
          text: "Signed in to"
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }
        Text {
          width: parent.width / 2
          horizontalAlignment: Text.AlignRight
          text: {
            if (!root.ship) return ""
            var on = []
            if (root.ship.githubAuth) on.push("GitHub")
            if (root.ship.vercelAuth) on.push("Vercel")
            if (root.ship.herokuAuth) on.push("Heroku")
            return on.length ? on.join(", ") : "nothing"
          }
          color: root.ship && !root.ship.githubAuth ? root.urgent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }
      }

      Row {
        width: parent.width
        spacing: Style.space(6)
        Button {
          text: "Refresh"
          bordered: true
          foreground: root.foreground
          accent: Color.accent
          fontFamily: root.fontFamily
          onClicked: if (root.ship) root.ship.refresh()
        }
        Button {
          text: "Vercel"
          bordered: true
          foreground: root.foreground
          accent: Color.accent
          fontFamily: root.fontFamily
          onClicked: {
            Quickshell.execDetached(["xdg-open", "https://vercel.com/dashboard"])
            root.close()
          }
        }
        Button {
          text: "Heroku"
          bordered: true
          foreground: root.foreground
          accent: Color.accent
          fontFamily: root.fontFamily
          onClicked: {
            Quickshell.execDetached(["xdg-open", "https://dashboard.heroku.com/apps"])
            root.close()
          }
        }
      }
    }
  }
}
