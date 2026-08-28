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
  readonly property string glyph: ""

  // Which of the two lists is on screen. Archived is a detour, not a mode, so
  // closing the panel always returns it to the live list.
  property bool showArchived: false
  onOpenedChanged: if (!opened) showArchived = false

  readonly property var rows: showArchived ? (ship ? ship.archived : [])
                                           : (ship ? ship.projects : [])
  readonly property int archivedCount: ship ? ship.archivedCount : 0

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
    contentWidth: Style.space(440)
    // Sized to the list until it would outgrow the cap, after which the list
    // scrolls inside a panel that stays put. A hundred projects must not push
    // the buttons off the bottom of the screen.
    contentHeight: panel.fittedContentHeight(
      headerCol.implicitHeight + footerCol.implicitHeight
        + Math.max(Style.space(40), root.rows.length * Style.space(46))
        + Style.space(30),
      Style.space(620))
    padding: Style.space(14)

    Item {
      anchors.fill: parent

      Column {
        id: headerCol
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Style.space(12)

        Text {
          width: parent.width
          text: {
            if (!root.ship) return "Shipbar"
            if (root.showArchived)
              return root.archivedCount + (root.archivedCount === 1 ? " archived project" : " archived projects")
            return root.ship.headline()
          }
          color: root.ship && root.ship.failed && !root.showArchived ? root.urgent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.subtitle
          font.bold: true
          wrapMode: Text.Wrap
        }

        PanelSeparator { width: parent.width }

        PanelSectionHeader {
          text: root.showArchived ? "ARCHIVED" : "PROJECTS"
          foreground: root.foreground
          fontFamily: root.fontFamily
        }
      }

      ListView {
        id: list
        anchors.top: headerCol.bottom
        anchors.topMargin: Style.space(6)
        anchors.bottom: footerCol.top
        anchors.bottomMargin: Style.space(10)
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Style.space(2)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
        model: root.rows

        // Two lines per project: what it is and when it last moved, then what
        // the hosts made of it. Click opens the repo; the affordance on the
        // right archives it, or restores it when this is the archived list.
        delegate: Rectangle {
          id: row
          required property var modelData
          width: ListView.view.width
          height: rowCol.implicitHeight + Style.space(8)
          radius: Style.space(4)
          color: rowHover.hovered
                 ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.07)
                 : "transparent"

          HoverHandler { id: rowHover }
          TapHandler {
            onTapped: {
              if (root.ship && row.modelData) root.ship.openProject(row.modelData.name, "github")
              root.close()
            }
          }

          Column {
            id: rowCol
            x: Style.space(4)
            y: Style.space(4)
            width: parent.width - Style.space(8)
            spacing: Style.space(2)

            Item {
              width: parent.width
              height: nameText.implicitHeight

              Text {
                id: nameText
                anchors.left: parent.left
                anchors.right: rightSlot.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                text: row.modelData ? String(row.modelData.name) : ""
                color: {
                  if (!row.modelData || root.showArchived) return root.showArchived ? root.dim : root.foreground
                  if (row.modelData.state === "failed") return root.urgent
                  if (row.modelData.state === "building") return Color.accent
                  return root.foreground
                }
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
              }

              // The age and the archive control share one slot, so revealing
              // the control on hover does not reflow the row.
              Item {
                id: rightSlot
                z: 2
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(ageText.implicitWidth, Style.space(18))
                height: nameText.implicitHeight

                Text {
                  id: ageText
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  visible: !rowHover.hovered
                  // A repo the token cannot see reads as "never pushed" unless
                  // the difference is stated, so say so instead.
                  text: {
                    if (!row.modelData || !root.ship) return ""
                    if (!row.modelData.found) return "not found"
                    return root.ship.ago(row.modelData.pushedAt)
                  }
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                }

                Text {
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  visible: rowHover.hovered
                  text: root.showArchived ? "↺" : "×"
                  color: Color.accent
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.subtitle
                }

                TapHandler {
                  onTapped: {
                    if (!root.ship || !row.modelData) return
                    if (root.showArchived) root.ship.unarchive(row.modelData.name)
                    else root.ship.archive(row.modelData.name)
                  }
                }
              }
            }

            Text {
              width: parent.width
              elide: Text.ElideRight
              text: {
                if (!row.modelData || !root.ship) return ""
                var bits = []
                var d = root.ship.deployWord(row.modelData)
                if (d !== "") bits.push(d)
                if (row.modelData.local && row.modelData.local.ahead > 0)
                  bits.push(row.modelData.local.ahead + " unpushed")
                if (row.modelData.local && row.modelData.local.dirty) bits.push("uncommitted")
                if (bits.length === 0)
                  bits.push(row.modelData.repo ? String(row.modelData.repo) : "no remote")
                return bits.join("  ·  ")
              }
              color: row.modelData && row.modelData.state === "failed" && !root.showArchived
                     ? root.urgent : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }
      }

      Text {
        anchors.top: headerCol.bottom
        anchors.topMargin: Style.space(14)
        anchors.left: parent.left
        anchors.right: parent.right
        visible: !!root.ship && root.ship.loaded && root.rows.length === 0
        text: root.showArchived
              ? "Nothing archived. Hover a project and click × to stop polling it."
              : "Nothing watched yet. Run shipbar discover --write to seed the list from your project directory."
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.Wrap
      }

      Column {
        id: footerCol
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Style.space(10)

        PanelSeparator { width: parent.width }

        Text {
          width: parent.width
          text: root.showArchived
                ? "Archived projects keep their push time but are not polled. Click ↺ to restore one."
                : "Click × on a project to archive it: it stays listed here, but stops costing a call to Vercel and Heroku."
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.Wrap
        }

        // Which of the three sources actually answered. A missing login is the
        // difference between "nothing is deployed" and "nobody asked".
        Row {
          width: parent.width
          visible: !root.showArchived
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
            text: root.showArchived ? "Back"
                  : (root.archivedCount > 0 ? "Archived (" + root.archivedCount + ")" : "Archived")
            bordered: true
            foreground: root.foreground
            accent: Color.accent
            fontFamily: root.fontFamily
            onClicked: root.showArchived = !root.showArchived
          }
          Button {
            text: "Refresh"
            bordered: true
            foreground: root.foreground
            accent: Color.accent
            fontFamily: root.fontFamily
            onClicked: if (root.ship) root.ship.refresh()
          }
          Button {
            visible: !root.showArchived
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
            visible: !root.showArchived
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
}
