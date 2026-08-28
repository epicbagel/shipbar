import QtQuick
import Quickshell
import Quickshell.Io

// Headless singleton. Everything expensive happens in bin/shipbar, which
// returns the whole picture as one JSON object; this just holds it, decides
// how often to ask again, and notices when a build finishes.
Item {
  id: root
  visible: false
  width: 0
  height: 0

  property var shell: null
  property var manifest: null
  property var pluginRegistry: null

  readonly property string pluginId: manifest && manifest.id ? String(manifest.id) : "io.github.epicbagel.shipbar"
  readonly property string sourceDir: manifest && manifest.__sourceDir ? String(manifest.__sourceDir) : ""
  readonly property string bin: sourceDir ? sourceDir + "/bin/shipbar" : ""

  // ------------------------------------------------------------------- state
  property string state: "unknown"   // ok | building | failed | unpushed | empty
  property var projects: []
  // Watched but not polled. They still carry a push time, which rides along in
  // the GitHub query made for every repo at once, so an archived project can
  // be restored on the strength of having just moved.
  property var archived: []
  property int archivedCount: 0
  property int total: 0
  property int failedCount: 0
  property int buildingCount: 0
  property int unpushedCount: 0
  property real lastPush: 0
  property bool githubAuth: false
  property bool vercelAuth: false
  property bool herokuAuth: false
  property bool loaded: false

  readonly property bool building: state === "building"
  readonly property bool failed: state === "failed"

  // Poll interval settings live on the widget, not the service, so the panel
  // hands them down rather than the service reaching into settings itself.
  property int pollSeconds: 180
  property int activePollSeconds: 20
  property bool notifications: true

  // ---------------------------------------------------------------- commands
  function run(args) {
    if (!bin) return
    Quickshell.execDetached([bin].concat(args))
  }
  function openProject(name, where) { run(["open", String(name), String(where || "github")]) }
  // Both of these move the row locally before the command has finished, so the
  // click lands at once. A status run takes seconds; without this, clicking the
  // archive control looks like it did nothing at all. The next status is the
  // authority and will correct anything this got wrong.
  function archive(name) {
    run(["archive", String(name)])
    var keep = [], moved = null
    for (var i = 0; i < projects.length; i++) {
      if (String(projects[i].name) === String(name)) moved = projects[i]
      else keep.push(projects[i])
    }
    if (moved) { projects = keep; archived = archived.concat([moved]); recount() }
    settle.restart()
  }

  function unarchive(name) {
    run(["unarchive", String(name)])
    var keep = [], moved = null
    for (var i = 0; i < archived.length; i++) {
      if (String(archived[i].name) === String(name)) moved = archived[i]
      else keep.push(archived[i])
    }
    if (moved) { archived = keep; projects = projects.concat([moved]); recount() }
    settle.restart()
  }

  // Derive the headline numbers from whatever is currently in `projects`, so an
  // archived project stops colouring the bar the moment it is archived.
  function recount() {
    var f = 0, b = 0, u = 0, lp = 0
    for (var i = 0; i < projects.length; i++) {
      var st = projectState(projects[i])
      if (st === "failed") f++
      else if (st === "building") b++
      else if (st === "unpushed") u++
      var at = Number(projects[i].pushedAt) || 0
      if (at > lp) lp = at
    }
    total = projects.length
    failedCount = f; buildingCount = b; unpushedCount = u
    archivedCount = archived.length
    lastPush = lp
    state = total === 0 ? "empty"
          : f > 0 ? "failed" : b > 0 ? "building" : u > 0 ? "unpushed" : "ok"
  }

  // The list files are rewritten by the command, so the next status has to come
  // from disk rather than from what is already in memory.
  Timer { id: settle; interval: 600; onTriggered: root.refresh() }

  // ------------------------------------------------------------- formatting
  function ago(epoch) {
    if (!epoch) return ""
    var s = Math.max(0, (Date.now() / 1000) - Number(epoch))
    if (s < 60) return "now"
    if (s < 3600) return Math.floor(s / 60) + "m"
    if (s < 86400) return Math.floor(s / 3600) + "h"
    if (s < 86400 * 365) return Math.floor(s / 86400) + "d"
    return Math.floor(s / (86400 * 365)) + "y"
  }

  // Vercel shouts its states and Heroku whispers them; both are normalised to
  // one lowercase word so a row reads the same whichever host it came from.
  function deployWord(p) {
    if (!p) return ""
    var out = []
    if (p.vercel) out.push("vercel " + String(p.vercel.state || "").toLowerCase())
    if (p.heroku) out.push("heroku " + String(p.heroku.status || "").toLowerCase())
    return out.join("  ·  ")
  }

  function projectState(p) {
    return p && p.state ? String(p.state) : "ok"
  }

  function headline() {
    if (!loaded) return "Shipbar"
    if (state === "empty") return "No projects watched"
    if (failedCount > 0) return failedCount + (failedCount === 1 ? " build failed" : " builds failed")
    if (buildingCount > 0) return buildingCount + (buildingCount === 1 ? " build running" : " builds running")
    if (unpushedCount > 0) return unpushedCount + (unpushedCount === 1 ? " project has unpushed work" : " projects have unpushed work")
    if (lastPush > 0) return "All clear, last push " + ago(lastPush) + " ago"
    return "All clear"
  }

  // ------------------------------------------------------------------ status
  property bool refreshQueued: false

  function refresh() {
    if (!bin) return
    // A full status takes seconds. Dropping a refresh that arrives during one
    // means an archive appears to do nothing until the next poll, so the
    // request is remembered and replayed instead.
    if (proc.running) { refreshQueued = true; return }
    proc.command = [bin, "status"]
    proc.running = true
  }

  // One timer whose interval follows the state: a build in flight is the only
  // time this is worth asking often, and the rest of the day it costs nothing.
  Timer {
    id: poll
    interval: Math.max(5, (root.building ? root.activePollSeconds : root.pollSeconds)) * 1000
    repeat: true
    running: root.bin !== ""
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  // Remembered so a build that finishes between two polls can be announced
  // once. Seeded on the first load, so enabling the widget is not a burst of
  // notifications about deployments that finished days ago.
  property var lastSeen: ({})

  function notify(title, body, urgent) {
    if (!notifications) return
    Quickshell.execDetached(["notify-send", "-a", "Shipbar",
                             "-u", urgent ? "critical" : "normal",
                             String(title), String(body)])
  }

  function reconcile(next) {
    var seen = {}
    for (var i = 0; i < next.length; i++) {
      var p = next[i]
      var name = String(p.name || "")
      var st = projectState(p)
      seen[name] = st
      if (!loaded) continue
      var was = lastSeen[name]
      if (was === "building" && st === "failed")
        notify(name + " failed to build", deployWord(p), true)
      else if (was === "building" && st !== "building")
        notify(name + " deployed", deployWord(p), false)
    }
    lastSeen = seen
  }

  Process {
    id: proc
    onRunningChanged: if (!running && root.refreshQueued) {
      root.refreshQueued = false
      Qt.callLater(root.refresh)
    }
    stdout: StdioCollector {
      onStreamFinished: {
        var s
        try { s = JSON.parse(this.text) } catch (e) { return }
        if (!s || typeof s !== "object") return
        var next = Array.isArray(s.projects) ? s.projects : []
        root.reconcile(next)
        root.state = String(s.state || "unknown")
        root.projects = next
        root.archived = Array.isArray(s.archived) ? s.archived : []
        root.archivedCount = Number(s.counts ? s.counts.archived : 0) || 0
        root.total = Number(s.counts ? s.counts.total : 0) || 0
        root.failedCount = Number(s.counts ? s.counts.failed : 0) || 0
        root.buildingCount = Number(s.counts ? s.counts.building : 0) || 0
        root.unpushedCount = Number(s.counts ? s.counts.unpushed : 0) || 0
        root.lastPush = Number(s.lastPush) || 0
        root.githubAuth = !!(s.auth && s.auth.github)
        root.vercelAuth = !!(s.auth && s.auth.vercel)
        root.herokuAuth = !!(s.auth && s.auth.heroku)
        root.loaded = true
      }
    }
  }

  onBinChanged: root.refresh()

  IpcHandler {
    target: "shipbar"
    function status(): string {
      return JSON.stringify({ state: root.state, total: root.total,
                              failed: root.failedCount, building: root.buildingCount,
                              unpushed: root.unpushedCount, archived: root.archivedCount })
    }
    function refresh(): string { root.refresh(); return "ok" }
    function archive(name: string): string { root.archive(name); return "ok" }
    function unarchive(name: string): string { root.unarchive(name); return "ok" }
    function open(name: string): string { root.openProject(name, "github"); return "ok" }
  }
}
