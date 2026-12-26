// node --test tests/dock.test.mjs
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

const source = readFileSync(new URL('../plugins/seaglass.dock/dock.js', import.meta.url), 'utf8').replace('.pragma library', '')
const dock = new Function(source + '; return { groupByWorkspace, minimizedFrom, nextAddress, parsePins, togglePin, pinClaims, shownWorkspaces, parseLayouts, layoutTip }')()
const win = (appId, address, ws) => ({ appId, address, ws })

test('groups open apps per workspace, one icon per app', () => {
  const groups = dock.groupByWorkspace([win('foot', 'a', 2), win('firefox', 'b', 1), win('foot', 'c', 2)], 1)
  assert.deepEqual(groups, [
    { ws: 1, label: 1, apps: [{ appId: 'firefox', addresses: ['b'], minimized: false }] },
    { ws: 2, label: 2, apps: [{ appId: 'foot', addresses: ['a', 'c'], minimized: false }] },
  ])
})

test('a minimized window stays with the workspace it came from', () => {
  assert.equal(dock.minimizedFrom('special:minimized', ['x', 'omarchy-minimized-from-3']), 3)
  assert.equal(dock.minimizedFrom('special:minimized', undefined), 1)
  assert.equal(dock.minimizedFrom('3', ['omarchy-minimized-from-2']), 0)
  const down = { ...win('foot', 'a', 3), minimized: true }
  assert.equal(dock.groupByWorkspace([down], 1)[1].apps[0].minimized, true)
  assert.equal(dock.groupByWorkspace([down, win('foot', 'b', 3)], 1)[1].apps[0].minimized, false)
})

test('shows the active workspace even when it is empty', () => {
  assert.deepEqual(dock.groupByWorkspace([win('foot', 'a', 1)], 3).map(g => g.ws), [1, 3])
})

test('a second monitor shows only its own workspaces, numbered from 1', () => {
  const groups = dock.groupByWorkspace([win('foot', 'a', 1), win('code', 'b', 12)], 11)
  assert.deepEqual(groups.map(g => [g.ws, g.label]), [[11, 1], [12, 2]])
})

test('clicking an app again goes to its next window', () => {
  assert.equal(dock.nextAddress(['a', 'b'], 'x'), 'a')
  assert.equal(dock.nextAddress(['a', 'b'], 'a'), 'b')
  assert.equal(dock.nextAddress(['a', 'b'], 'b'), 'a')
})

test('pins toggle, and a broken pin file means no pins', () => {
  assert.deepEqual(dock.togglePin(['a'], 'b'), ['a', 'b'])
  assert.deepEqual(dock.togglePin(['a', 'b'], 'a'), ['b'])
  assert.deepEqual(dock.parsePins('{"dock":{"pinned":["a"]}}'), ['a'])
  assert.deepEqual(dock.parsePins('{oops'), [])
  assert.deepEqual(dock.parsePins('{}'), [])
})

test("Omarchy's Terminal pin claims any terminal, other pins only their own app", () => {
  assert.ok(dock.pinClaims('omarchy-terminal', 'foot', ['System', 'TerminalEmulator']))
  assert.ok(!dock.pinClaims('omarchy-terminal', 'firefox', ['WebBrowser']))
  assert.ok(dock.pinClaims('firefox', 'firefox', ['WebBrowser']))
  assert.ok(!dock.pinClaims('firefox', 'chromium', ['WebBrowser']))
})

test('asks the layout of every workspace in the dock once', () => {
  assert.deepEqual(dock.shownWorkspaces([win('foot', 'a', 12), win('foot', 'b', 2), win('foot', 'c', 2), win('foot', 'd', -98)], [1, 12, 0]), [1, 2, 12])
})

test('reads the layouts, and leaves out what it does not understand', () => {
  assert.deepEqual(dock.parseLayouts('1 scrolling\n12 floating\n3 \n'), { 1: 'scrolling', 12: 'floating' })
  assert.deepEqual(dock.parseLayouts(''), {})
})

test('names the layout, also one it does not know', () => {
  assert.equal(dock.layoutTip('nl', 'scrolling', 2, false), 'Workspace 2 · scrollen')
  assert.equal(dock.layoutTip('en', 'master', 2, false), 'Workspace 2 · master')
})
