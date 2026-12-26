import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "dock.js" as Logic

// A button for every app and the pinned apps first, then one group per workspace
// with that workspace's open apps. The groups are the workspace switcher: the
// active one is lit, a click on a group goes there, a click on an app goes to its
// window. Under the number of a workspace is its layout, in the shapes Omarchy's
// own switcher has: a square tiles, a circle scrolls, a triangle floats. A click on
// the active one goes to the next layout, as Super + L does.
//
// The dock stays out on an empty workspace. With windows open it slides away,
// shows briefly when you switch workspace, and comes back when the pointer
// touches the bottom edge. Right-click an app to pin or unpin it.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string lang: String(Commons.I18n.language || "en").split("-")[0]
  function t(key) { return Logic.text(lang, key) }

  // The same calm grey the panels use, see [glass] in the theme's shell.toml.
  readonly property color hoverFill: Commons.Color.shellValues["glass.hover-fill"] || Style.hoverFill

  // The pins are Omarchy's own, so `omarchy dock pin` works on this dock too.
  FileView {
    path: Quickshell.env("HOME") + "/.config/omarchy/shell.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.pins = Logic.parsePins(text())
  }
  property var pins: []
  function togglePin(appId) {
    var entry = entryFor(appId)
    var id = entry ? entry.id : appId
    Quickshell.execDetached(["omarchy", "dock", isPinned(appId) ? "unpin" : "pin", id])
    pins = Logic.togglePin(pins, id)
  }
  function isPinned(appId) {
    var entry = entryFor(appId)
    return pins.indexOf(entry ? entry.id : appId) >= 0
  }

  // The list of apps can come in after the pins do; reading it here makes the icons follow.
  function entryFor(appId) { return appId && DesktopEntries.applications.values ? DesktopEntries.heuristicLookup(appId) : null }
  function nameFor(appId) {
    var entry = entryFor(appId)
    if (entry && entry.name) return entry.name
    var last = String(appId).split(".").pop()
    return last.charAt(0).toUpperCase() + last.slice(1)
  }
  function iconFor(appId) {
    var entry = entryFor(appId)
    var names = [entry ? entry.icon : "", appId, String(appId).toLowerCase()]
    for (var i = 0; i < names.length; i++) {
      if (!names[i]) continue
      if (names[i].charAt(0) === "/") return "file://" + names[i]
      var path = Quickshell.iconPath(names[i], true)
      if (path) return path
    }
    return Quickshell.iconPath("application-x-executable", true)
  }
  // Omarchy's own app grid. It lives in Omarchy's dock, which runs on while hidden.
  function openApps() { Quickshell.execDetached(["omarchy-shell", "omarchy.dock", "apps"]) }
  function launch(appId) {
    var entry = entryFor(appId)
    if (entry) entry.execute()
  }

  readonly property var windows: Hyprland.toplevels.values.filter(w => w.workspace).map(w => {
    var ipc = w.lastIpcObject || {}
    var from = Logic.minimizedFrom(w.workspace.name, ipc.tags)
    return {
      appId: String((w.wayland && w.wayland.appId) || ipc["class"] || ""),
      address: "0x" + String(w.address).replace(/^0x/, ""),
      ws: from || w.workspace.id,
      minimized: from > 0,
      floating: ipc.floating === true,
      fullscreen: ipc.fullscreen >= 2,
      wayland: w.wayland
    }
  })
  readonly property string focusedAddress: Hyprland.activeToplevel ? "0x" + String(Hyprland.activeToplevel.address).replace(/^0x/, "") : ""

  function focusWorkspace(ws) { Hyprland.dispatch('hl.dsp.focus({ workspace = "' + ws + '" })') }
  // A minimized window first goes back to the workspace it came from.
  function focusApp(addresses) {
    var address = Logic.nextAddress(addresses, focusedAddress)
    var target = 'window = "address:' + address + '"'
    var w = windows.find(w => w.address === address)
    if (w && w.minimized) Hyprland.dispatch('hl.dsp.window.move({ workspace = "' + w.ws + '", ' + target + ' })')
    Hyprland.dispatch('hl.dsp.focus({ ' + target + ' })')
    if (w && w.minimized && w.floating) Hyprland.dispatch('hl.dsp.window.alter_zorder({ mode = "top", ' + target + ' })')
  }
  // Hyprland says that a window moved, but not that it got a tag. A reload can bring
  // another default layout.
  Connections {
    target: Hyprland
    function onRawEvent(event) { 
      if (event.name === "movewindowv2") Hyprland.refreshToplevels()
      if (event.name === "configreloaded") readLayouts.restart()
    }
  }
  function openPinned(appId) {
    var open = windows.filter(w => {
      var entry = entryFor(w.appId)
      return Logic.pinClaims(appId, entry ? entry.id : w.appId, entry ? entry.categories : [])
    }).map(w => w.address)
    if (open.length > 0) focusApp(open)
    else launch(appId)
  }
  function closeWindow(address) {
    var w = windows.find(w => w.address === address)
    if (w && w.wayland) w.wayland.close()
  }

  // ------------------------------------------------------- workspace layouts --
  // Omarchy keeps a layout that you chose in a file per workspace, and the default
  // in default.lua. Its command weighs those against Hyprland's own layout, so we
  // ask that, again whenever one of the files comes, goes or changes.
  readonly property string layoutDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/workspace-layouts"
  // Compared as text, so that this only changes when a workspace comes or goes.
  readonly property string shownKey: Logic.shownWorkspaces(windows, Hyprland.monitors.values.map(m => m.activeWorkspace ? m.activeWorkspace.id : 0)).join(" ")
  readonly property var shownIds: shownKey ? shownKey.split(" ") : []
  property var layouts: ({})
  onShownKeyChanged: readLayouts.restart()

  // Waits a moment: one change of layout can touch several files.
  Timer {
    id: readLayouts
    interval: 60
    onTriggered: {
      if (layoutReader.running) { restart(); return }
      // The folder has to exist, or its files cannot be watched.
      layoutReader.command = ["sh", "-c", 'mkdir -p "$0"; for id; do echo "$id $(omarchy-hyprland-workspace-layout-current "$id")"; done', root.layoutDir].concat(root.shownIds)
      layoutReader.running = true
    }
  }
  Process {
    id: layoutReader
    stdout: StdioCollector { onStreamFinished: { root.layouts = Logic.parseLayouts(text); root.layoutDirReady = true } }
  }
  property bool layoutDirReady: false
  Instantiator {
    model: root.layoutDirReady ? ["default"].concat(root.shownIds) : []
    FileView {
      required property string modelData
      path: root.layoutDir + "/" + modelData + ".lua"
      watchChanges: true
      printErrors: false
      onFileChanged: { reload(); readLayouts.restart() }
    }
  }
  // Omarchy's command acts on the workspace that has focus, so the monitor goes first.
  function nextLayout(monitor) {
    var focus = monitor.focused ? "" : 'hyprctl dispatch "hl.dsp.focus({ monitor = \\"$0\\" })" >/dev/null && '
    Quickshell.execDetached(["sh", "-c", focus + "omarchy-hyprland-workspace-layout-toggle", monitor.name])
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      PanelWindow {
        id: win
        required property var modelData
        screen: modelData

        readonly property var monitor: Hyprland.monitorFor(screen)
        readonly property int workspaceId: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
        readonly property var here: root.windows.filter(w => w.ws === workspaceId && !w.minimized)
        readonly property bool occupied: here.length > 0
        readonly property bool fullscreen: here.some(w => w.fullscreen)

        // Compared as text, so the icons are only rebuilt when a group changes.
        readonly property string groupsKey: JSON.stringify(Logic.groupByWorkspace(root.windows, workspaceId))
        readonly property var groups: JSON.parse(groupsKey)

        property bool summoned: false
        readonly property bool hovered: bodyHover.hovered || menuHover.hovered
        readonly property bool shown: !fullscreen && (!occupied || summoned || hovered)
        onWorkspaceIdChanged: { menu.visible = false; summoned = true; leave.interval = 1200; leave.restart() }
        onHoveredChanged: {
          if (hovered) leave.stop()
          else { leave.interval = 400; leave.restart() }
        }
        Timer { id: leave; onTriggered: { win.summoned = false; menu.visible = false } }

        color: "transparent"
        WlrLayershell.namespace: "seaglass-dock"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { bottom: true; left: true; right: true }
        implicitHeight: 220

        mask: Region {
          item: win.shown ? body : edge
          Region { item: menu.visible ? menu : null }
        }

        Item {
          id: edge
          anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
          height: 4
          HoverHandler { onHoveredChanged: if (hovered) { win.summoned = true; leave.interval = 1200; leave.restart() } }
        }

        // ------------------------------------------------------------ parts --
        component AppIcon: Item {
          id: tile
          property string appId: ""
          property var addresses: []
          property string tipText: ""
          property bool minimized: false
          property alias source: image.source
          signal activated()
          width: 44; height: 44
          Rectangle { anchors.fill: parent; radius: 10; color: tileHover.hovered ? root.hoverFill : "transparent" }
          Image {
            id: image
            anchors.centerIn: parent
            width: 38; height: 38
            sourceSize: Qt.size(76, 76)
            source: root.iconFor(tile.appId)
            asynchronous: true
            opacity: tile.minimized ? 0.45 : 1
          }
          HoverHandler { id: tileHover; onHoveredChanged: hovered ? win.showTip(tile, tile.tipText) : win.hideTip(tile) }
          // Takes the click, so the group around it does not also handle it.
          TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { menu.visible = false; tile.activated() } }
          TapHandler { acceptedButtons: Qt.RightButton; onTapped: if (tile.appId) win.openMenu(tile) }
        }
        // The shapes of Omarchy's switcher, drawn here so they need no icon font.
        component LayoutMark: Item {
          property string layout: ""
          width: 10; height: 10
          Rectangle {
            visible: parent.layout === "dwindle" || parent.layout === "scrolling"
            anchors.centerIn: parent
            width: parent.layout === "scrolling" ? 9 : 8; height: width
            radius: parent.layout === "scrolling" ? width / 2 : 1.5
            color: "#ffffff"
          }
          Shape {
            visible: parent.layout === "floating"
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
              fillColor: "#ffffff"; strokeColor: "#ffffff"; strokeWidth: 1.5; joinStyle: ShapePath.RoundJoin
              startX: 5; startY: 1.5
              PathLine { x: 9; y: 8.5 }
              PathLine { x: 1; y: 8.5 }
              PathLine { x: 5; y: 1.5 }
            }
          }
        }
        component Label: Text {
          textFormat: Text.PlainText
          color: "#ffffff"
          font.family: "Inter"
          font.pixelSize: 13
          font.weight: Font.Medium
        }

        // ------------------------------------------------------------- dock --
        Glass {
          id: body
          anchors.horizontalCenter: parent.horizontalCenter
          width: content.implicitWidth + 12
          height: content.implicitHeight + 12
          y: win.shown ? win.height - height - 8 : win.height + 2
          radius: 18
          Behavior on y { NumberAnimation { duration: Style.duration(450); easing.type: Easing.Bezier; easing.bezierCurve: [0.2, 0.8, 0.2, 1, 1, 1] } }
          HoverHandler { id: bodyHover }

          Row {
            id: content
            x: 6; y: 6
            spacing: 6

            Row {
              anchors.verticalCenter: parent.verticalCenter
              leftPadding: 4; rightPadding: 4
              spacing: 4
              // The way to every app. The icon is ours; another icon set may not have it.
              AppIcon {
                id: allApps
                readonly property string drawing: Quickshell.iconPath("sea-glass-launcher", true)
                source: drawing
                tipText: root.t("apps")
                onActivated: root.openApps()
                Grid {
                  visible: !allApps.drawing
                  anchors.centerIn: parent
                  columns: 3
                  spacing: 4
                  Repeater { model: 9; Rectangle { width: 7; height: 7; radius: 2; color: "#ffffff" } }
                }
              }
              Repeater {
                model: root.pins
                AppIcon {
                  required property string modelData
                  appId: modelData
                  tipText: root.nameFor(modelData)
                  onActivated: root.openPinned(modelData)
                }
              }
            }

            Rectangle {
              visible: win.groups.length > 0
              anchors.verticalCenter: parent.verticalCenter
              width: 1; height: 36
              color: Qt.rgba(1, 1, 1, 0.24)
            }

            Repeater {
              model: win.groups
              Rectangle {
                id: group
                required property var modelData
                readonly property bool active: modelData.ws === win.workspaceId
                width: apps.implicitWidth + 10
                height: 54
                radius: 13
                color: active ? Qt.rgba(1, 1, 1, 0.18) : groupHover.hovered ? root.hoverFill : Qt.rgba(1, 1, 1, 0.05)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, active ? 0.42 : 0.12)
                HoverHandler { id: groupHover }
                TapHandler { onTapped: root.focusWorkspace(group.modelData.ws) }

                Row {
                  id: apps
                  x: 5; y: 5
                  spacing: 4
                  Rectangle {
                    id: number
                    readonly property string layout: root.layouts[group.modelData.ws] || ""
                    readonly property string tipText: Logic.layoutTip(root.lang, layout, group.modelData.label, group.active)
                    onTipTextChanged: if (win.tipFor === number) win.showTip(number, tipText)
                    width: 26; height: 44
                    radius: 8
                    color: numberHover.hovered && group.active ? root.hoverFill : "transparent"
                    Column {
                      anchors.centerIn: parent
                      spacing: 4
                      opacity: group.active ? 1 : 0.7
                      Label { anchors.horizontalCenter: parent.horizontalCenter; text: group.modelData.label; font.weight: Font.DemiBold }
                      LayoutMark { anchors.horizontalCenter: parent.horizontalCenter; visible: number.layout !== ""; layout: number.layout }
                    }
                    HoverHandler { id: numberHover; onHoveredChanged: hovered && number.layout ? win.showTip(number, number.tipText) : win.hideTip(number) }
                    // On another workspace the click is the group's, and goes there.
                    TapHandler { enabled: group.active; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { menu.visible = false; root.nextLayout(win.monitor) } }
                  }
                  Repeater {
                    model: group.modelData.apps
                    AppIcon {
                      required property var modelData
                      appId: modelData.appId
                      addresses: modelData.addresses
                      minimized: modelData.minimized
                      tipText: minimized ? root.t("minimized").arg(root.nameFor(appId)) : root.t("tip").arg(root.nameFor(appId)).arg(group.modelData.label)
                      onActivated: root.focusApp(addresses)
                    }
                  }
                }
              }
            }
          }
        }

        // ---------------------------------------------------------- tooltip --
        property var tipFor: null
        property string tipText: ""
        function showTip(item, text) { tipFor = item; tipText = text }
        function hideTip(item) { if (tipFor === item) tipFor = null }
        function centerOver(item, width) {
          var x = item.mapToItem(body.parent, item.width / 2, 0).x - width / 2
          return Math.round(Math.max(4, Math.min(win.width - width - 4, x)))
        }

        Glass {
          id: tip
          visible: win.tipFor !== null && win.shown && !menu.visible
          x: win.tipFor ? win.centerOver(win.tipFor, width) : 0
          y: body.y - height - 8
          width: tipLabel.implicitWidth + 20
          height: 26
          radius: 8
          Label { id: tipLabel; anchors.centerIn: parent; text: win.tipText }
        }

        // ------------------------------------------------- right-click menu --
        function openMenu(tile) {
          menu.appId = tile.appId
          menu.address = tile.addresses.length > 0 ? tile.addresses[0] : ""
          menu.x = centerOver(tile, menu.width)
          menu.visible = true
        }

        Glass {
          id: menu
          property string appId: ""
          property string address: ""
          visible: false
          y: body.y - height - 8
          width: 190
          height: items.implicitHeight + 12
          radius: 10
          HoverHandler { id: menuHover }
          Column {
            id: items
            x: 6; y: 6
            width: parent.width - 12
            component Entry: Rectangle {
              id: entry
              property string text: ""
              signal picked()
              width: items.width; height: 30
              radius: 6
              color: entryHover.hovered ? root.hoverFill : "transparent"
              Label { x: 10; anchors.verticalCenter: parent.verticalCenter; text: entry.text }
              HoverHandler { id: entryHover }
              TapHandler { onTapped: { entry.picked(); menu.visible = false } }
            }
            Entry { text: root.t("open"); onPicked: root.launch(menu.appId) }
            Entry { text: root.t(menu.appId && root.isPinned(menu.appId) ? "unpin" : "pin"); onPicked: root.togglePin(menu.appId) }
            Entry { visible: menu.address !== ""; text: root.t("close"); onPicked: root.closeWindow(menu.address) }
          }
        }
      }
    }
  }
}
