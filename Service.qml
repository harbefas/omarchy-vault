import QtQuick
import Quickshell
import Quickshell.Io

import "Vault.js" as Vault

// Shared state for the bar popup and the lazy full panel. Both show the same
// note list, so the listing runs once here rather than once per surface.
Item {
  id: root

  visible: false
  width: 0
  height: 0

  property var shell: null
  property var manifest: null
  property var pluginRegistry: null

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string pluginId: manifest && manifest.id
    ? String(manifest.id) : "harbefas.vault"
  readonly property string pluginDir: manifest && manifest.__sourceDir
    ? String(manifest.__sourceDir) : home + "/.config/omarchy/plugins/harbefas.vault"
  property string vaultPath: ""
  property int recentCount: 40
  readonly property string resolvedVault: vaultPath.trim()
  readonly property bool vaultConfigured: vaultPath.trim() !== ""

  onVaultPathChanged: {
    index = []
    recent = []
    notes = []
    recentMtimes = ({})
    refresh()
  }

  // Every note in the vault, used to resolve wikilinks by title. Cheap to
  // hold: the listing already walked the whole tree.
  property var index: []
  property var recent: []
  property var notes: []
  property var recentMtimes: ({})
  property string query: ""
  property string searchTerm: ""
  property bool searchAgain: false
  property bool searching: false

  // A listing that failed is not an empty vault. Without this the panel drew
  // "No notes" whether the vault was empty, the path had been renamed, or
  // find was not installed at all.
  property string error: ""

  // Offer an optional launcher shortcut without ever changing the user's
  // Hyprland configuration. The suggestion disappears once a matching bind
  // is found in either supported configuration format.
  readonly property string suggestedKey: "SUPER + ALT + V"
  readonly property string suggestedBind:
    'o.bind("' + root.suggestedKey + '", "Vault quick view", "omarchy shell -q harbefas.vault.widget toggle")'
  property bool keybindConfigured: false
  property int bindingsScanned: 0
  readonly property bool bindingsReady: root.bindingsScanned >= 2

  function noteBindings(text) {
    // The full panel binding is independent; only the widget binding disables
    // this widget-launcher suggestion.
    if (String(text || "").indexOf("harbefas.vault.widget") >= 0)
      root.keybindConfigured = true
    root.bindingsScanned += 1
  }

  function applySettings(s) {
    if (!s) return
    if (typeof s.vaultPath === "string" && s.vaultPath !== "") vaultPath = s.vaultPath
    var count = Number(s.recentCount)
    if (isFinite(count) && count > 0) recentCount = Math.round(count)
  }

  FileView {
    path: home + "/.config/hypr/bindings.lua"
    watchChanges: true
    onLoaded: root.noteBindings(text())
    onLoadFailed: root.bindingsScanned += 1
  }

  FileView {
    path: home + "/.config/hypr/bindings.conf"
    watchChanges: true
    onLoaded: root.noteBindings(text())
    onLoadFailed: root.bindingsScanned += 1
  }

  // ---------------------------------------------------------------- listing

  function refresh() {
    if (!root.vaultConfigured) return
    if (!listProcess.running) listProcess.running = true
  }

  function setQuery(text) {
    query = String(text || "")
    searchDebounce.restart()
  }

  function runQuery() {
    var term = query.trim()
    if (term === "") {
      searchAgain = false
      notes = recent
      searching = false
      return
    }
    notes = Vault.filterNotes(index, term, recentCount)
    if (searchProcess.running) {
      searchAgain = true
      return
    }
    searchTerm = term
    searching = true
    searchProcess.running = true
  }

  function finishSearch(output) {
    var term = searchTerm
    searching = false
    notes = Vault.mergeSearch(output, index, term, resolvedVault, recentMtimes)
    if (query.trim() !== term) {
      searchAgain = false
      searchDebounce.restart()
    }
  }

  function openWidget() {
    var bar = shell ? shell.bar : null
    return !!bar && typeof bar.summonBarWidget === "function"
      && bar.summonBarWidget(pluginId) === true
  }

  function closeWidget() {
    var bar = shell ? shell.bar : null
    return !!bar && typeof bar.hideBarWidget === "function"
      && bar.hideBarWidget(pluginId) === true
  }

  function isWidgetOpen() {
    var bar = shell ? shell.bar : null
    return !!bar && typeof bar.isBarWidgetOpen === "function"
      && bar.isBarWidgetOpen(pluginId) === true
  }

  Timer {
    id: searchDebounce
    interval: 180
    onTriggered: root.runQuery()
  }

  Process {
    id: listProcess
    running: false
    property string errorText: ""

    command: [root.pluginDir + "/bin/bounded-output", "find", root.resolvedVault,
      "-type", "f", "(", "-iname", "*.md", "-o", "-iname", "*.txt", ")",
      "-not", "-path", "*/.*", "-printf", "%T@\t%p\n"]

    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: listProcess.errorText = String(text || "").trim()
    }

    // find reports an empty result with 0, so anything else is a fault: a
    // vault path that is gone, or find missing from PATH.
    onExited: function(exitCode) {
      root.error = exitCode === 0 ? ""
        : (listProcess.errorText || "listing the vault failed with " + exitCode)
      listProcess.errorText = ""
    }

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (text.length > Vault.MAX_PROCESS_OUTPUT) {
          root.index = []
          root.recent = []
          root.notes = []
          root.recentMtimes = ({})
          return
        }
        var all = Vault.parseListing(text, root.resolvedVault, 0)
        var parsed = all.slice(0, root.recentCount)
        root.index = all
        root.recent = parsed
        root.recentMtimes = Vault.mtimeMap(all)
        if (root.query.trim() === "") root.notes = parsed
      }
    }
  }

  Process {
    id: searchProcess
    running: false
    property string errorText: ""

    command: [root.pluginDir + "/bin/bounded-output", "rg", "--files-with-matches",
      "--smart-case", "--fixed-strings",
      "--iglob", "*.md", "--iglob", "*.txt", "--", root.searchTerm, root.resolvedVault]

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (text.length > Vault.MAX_PROCESS_OUTPUT) {
          root.finishSearch("")
          return
        }
        root.finishSearch(text)
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: searchProcess.errorText = String(text || "").trim()
    }

    // rg exits 1 when nothing matched, which is an empty result, not a fault.
    // 2 and above are, and so is 127 when rg is not installed.
    onExited: function(exitCode) {
      if (exitCode >= 2)
        root.error = searchProcess.errorText || "search failed with " + exitCode
      searchProcess.errorText = ""
      if (root.searching) root.finishSearch("")
      if (root.searchAgain) {
        root.searchAgain = false
        root.searchDebounce.restart()
      }
    }
  }

  // --------------------------------------------------------------- folders

  // The full panel can show the vault as a folder tree instead of the recent
  // list. Which view is on, and which folders are open, survive a restart in
  // a small state file; the open folders are kept per vault.
  property bool folderView: false
  property var expanded: ({})
  property var treeRows: []
  property bool stateLoaded: false
  readonly property string statePath: (Quickshell.env("XDG_STATE_HOME")
    || home + "/.local/state") + "/omarchy/harbefas.vault.json"
  property var savedState: ({})

  onIndexChanged: {
    rebuildTree()
    pruneTabs()
  }
  onExpandedChanged: rebuildTree()
  onResolvedVaultChanged: restoreExpanded()

  function rebuildTree() {
    treeRows = Vault.treeRows(index, expanded)
  }

  function restoreExpanded() {
    var vaults = savedState && savedState.vaults ? savedState.vaults : {}
    var keys = vaults[resolvedVault] || []
    var next = {}
    for (var i = 0; i < keys.length; i++)
      if (typeof keys[i] === "string" && keys[i] !== "") next[keys[i]] = true
    expanded = next
    var saved = savedState && savedState.tabs ? savedState.tabs[resolvedVault] : null
    var list = []
    if (saved && saved.length) {
      for (var j = 0; j < saved.length; j++) {
        var t = saved[j]
        if (t && typeof t.path === "string" && Vault.safeNotePath(t.path, resolvedVault))
          list.push({ path: t.path, used: Number(t.used) || 0 })
      }
    }
    tabs = list.slice(0, Vault.MAX_TABS)
  }

  function saveState() {
    if (!stateLoaded) return
    var state = savedState && typeof savedState === "object" ? savedState : {}
    var vaults = state.vaults && typeof state.vaults === "object" ? state.vaults : {}
    var tabState = state.tabs && typeof state.tabs === "object" ? state.tabs : {}
    if (resolvedVault !== "") {
      vaults[resolvedVault] = Object.keys(expanded).sort()
      tabState[resolvedVault] = tabs
    }
    state = { view: folderView ? "folders" : "recent", vaults: vaults, tabs: tabState }
    savedState = state
    stateFile.setText(JSON.stringify(state) + "\n")
  }

  function setFolderView(on) {
    if (folderView === (on === true)) return
    folderView = on === true
    saveState()
  }

  function setExpanded(key, open) {
    if (!key) return
    var isOpen = expanded[key] === true
    if (isOpen === (open === true)) return
    var next = {}
    for (var k in expanded) if (k !== key) next[k] = true
    if (open === true) next[key] = true
    expanded = next
    saveState()
  }

  function toggleFolder(key) {
    setExpanded(key, expanded[key] !== true)
  }

  // Opens every folder above a note, so a note just created or opened from
  // search is visible in the tree.
  function revealFolder(folder) {
    var keys = Vault.ancestorFolders(folder)
    var changed = false
    var next = {}
    for (var k in expanded) next[k] = true
    for (var i = 0; i < keys.length; i++) {
      if (next[keys[i]] !== true) { next[keys[i]] = true; changed = true }
    }
    if (!changed) return
    expanded = next
    saveState()
  }

  // ---------------------------------------------------------------- tabs

  property var tabs: []

  function openTab(path) {
    if (!path || !Vault.safeNotePath(path, resolvedVault)) return
    tabs = Vault.addTab(tabs, path, Date.now(), Vault.MAX_TABS)
    saveState()
  }

  function closeTab(path) {
    if (Vault.tabIndex(tabs, path) < 0) return
    tabs = Vault.removeTab(tabs, path)
    saveState()
  }

  function renameTab(oldPath, newPath) {
    if (Vault.tabIndex(tabs, oldPath) < 0) return
    tabs = Vault.renameTab(tabs, oldPath, newPath)
    saveState()
  }

  // Only against a real listing: an empty index is a vault still loading or
  // one that could not be read, and must not wipe every tab.
  function pruneTabs() {
    if (!index.length || !tabs.length) return
    var paths = {}
    for (var i = 0; i < index.length; i++) paths[index[i].path] = true
    var kept = Vault.pruneTabs(tabs, paths)
    if (kept.length === tabs.length) return
    tabs = kept
    saveState()
  }

  FileView {
    id: stateFile
    path: root.statePath
    atomicWrites: true
    printErrors: false
    onLoaded: {
      var state = ({})
      try { state = JSON.parse(text()) || ({}) } catch (e) { state = ({}) }
      root.savedState = state
      root.folderView = state.view === "folders"
      root.stateLoaded = true
      root.restoreExpanded()
    }
    // No state file yet is the first run, not a fault.
    onLoadFailed: root.stateLoaded = true
  }

  // --------------------------------------------------------------- daily

  function resolveNote(name) {
    return Vault.resolveNote(name, index)
  }

  function dailyPath() {
    return resolvedVault + "/" + Vault.dailyNotePath(new Date())
  }

  IpcHandler {
    target: root.pluginId + ".widget"

    function open(): string {
      return root.openWidget() ? "opened" : "unavailable"
    }

    function close(): string {
      return root.closeWidget() ? "closed" : "unavailable"
    }

    function show(): string {
      return root.openWidget() ? "opened" : "unavailable"
    }

    function hide(): string {
      return root.closeWidget() ? "closed" : "unavailable"
    }

    function toggle(): string {
      return root.isWidgetOpen()
        ? (root.closeWidget() ? "closed" : "unavailable")
        : (root.openWidget() ? "opened" : "unavailable")
    }
  }

  Component.onCompleted: refresh()
}
