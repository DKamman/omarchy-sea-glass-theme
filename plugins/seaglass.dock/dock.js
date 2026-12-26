.pragma library

// Omarchy gives each monitor a block of ten workspaces: 1-10, 11-20, ...
function blockBase(workspaceId) {
  return workspaceId > 0 ? Math.floor((workspaceId - 1) / 10) * 10 : 0
}

// A minimized window waits on a special workspace, with a tag for the one it came
// from. Gives that one, or 0 for a window that is not minimized.
function minimizedFrom(workspaceName, tags) {
  if (workspaceName !== "special:minimized") return 0
  var tag = (tags || []).map(function (t) { return /^omarchy-minimized-from-([1-9][0-9]*)\*?$/.exec(t) }).find(Boolean)
  return tag ? Number(tag[1]) : 1
}

// windows: [{ appId, address, ws, minimized }]. Returns one group per workspace of
// this monitor that has windows, plus the active one even when it is empty:
// [{ ws, label, apps: [{ appId, addresses, minimized }] }], in workspace order. An
// app counts as minimized when all of its windows there are.
function groupByWorkspace(windows, activeWs) {
  var base = blockBase(activeWs)
  var byWs = {}
  windows.forEach(function (w) {
    if (!w.appId || w.ws <= base || w.ws > base + 10) return
    var apps = byWs[w.ws] || (byWs[w.ws] = [])
    var app = apps.find(function (a) { return a.appId === w.appId })
    if (!app) apps.push(app = { appId: w.appId, addresses: [], minimized: true })
    app.addresses.push(w.address)
    if (!w.minimized) app.minimized = false
  })
  var groups = []
  for (var ws = base + 1; ws <= base + 10; ws++)
    if (byWs[ws] || ws === activeWs) groups.push({ ws: ws, label: ws - base, apps: byWs[ws] || [] })
  return groups
}

// The workspaces that are a group in the dock of any monitor, each once, in order.
function shownWorkspaces(windows, activeIds) {
  return windows.map(function (w) { return w.ws }).concat(activeIds)
    .filter(function (ws, i, all) { return ws > 0 && all.indexOf(ws) === i })
    .sort(function (a, b) { return a - b })
}

// "1 scrolling\n2 dwindle" to { 1: "scrolling", 2: "dwindle" }.
function parseLayouts(text) {
  var layouts = {}
  text.split("\n").forEach(function (line) {
    var part = /^(\d+) (\w+)$/.exec(line)
    if (part) layouts[part[1]] = part[2]
  })
  return layouts
}

function layoutTip(lang, layout, label, active) {
  var name = text(lang, layout) || layout
  return text(lang, active ? "nextLayout" : "layout").replace("%1", label).replace("%2", name)
}

// The window a click goes to: the first one, or the next if one has focus.
function nextAddress(addresses, focused) {
  return addresses[(addresses.indexOf(focused) + 1) % addresses.length]
}

function parsePins(text) {
  try {
    var pins = JSON.parse(text).dock.pinned
    return Array.isArray(pins) ? pins.filter(function (p) { return typeof p === "string" && p }) : []
  } catch (e) {
    return []
  }
}

function togglePin(pins, id) {
  return pins.indexOf(id) >= 0 ? pins.filter(function (p) { return p !== id }) : pins.concat(id)
}

// Omarchy's own Terminal and Browser pins stand for whichever app is the
// default, so any window of that kind belongs to them.
var standIns = { "omarchy-terminal": "TerminalEmulator", "omarchy-browser": "WebBrowser" }
function pinClaims(pin, id, categories) {
  return pin === id || (standIns[pin] !== undefined && (categories || []).indexOf(standIns[pin]) >= 0)
}

var strings = {
  en: { tip: "%1 · workspace %2", minimized: "%1 · minimized", empty: "Workspace %1 · empty", pin: "Keep in dock", unpin: "Remove from dock", apps: "All apps", open: "New window", close: "Close window",
    dwindle: "tiling", scrolling: "scrolling", floating: "floating", layout: "Workspace %1 · %2", nextLayout: "Workspace %1 · %2 · click for the next layout" },
  nl: { tip: "%1 · workspace %2", minimized: "%1 · geminimaliseerd", empty: "Workspace %1 · leeg", pin: "Vastzetten in dock", unpin: "Losmaken van dock", apps: "Alle apps", open: "Nieuw venster", close: "Venster sluiten",
    dwindle: "tegelen", scrolling: "scrollen", floating: "zwevend", layout: "Workspace %1 · %2", nextLayout: "Workspace %1 · %2 · klik voor de volgende" }
}
function text(lang, key) { return (strings[lang] || strings.en)[key] }
