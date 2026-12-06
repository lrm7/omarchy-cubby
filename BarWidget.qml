import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Strings.js" as Strings

// Cubby 0.3.3. One arrow on the bar, redesigned to Clara's cubby-ux
// (trabalho/entrada/clara-cubby-ux, LEIAME.md) after Muryel rejected 0.3.2's
// UX on the real desk: a grid of real, FIXED-size icon+name tiles (never the
// live widget itself, never live text, never an empty cell -- see
// DIAGNOSTICO.md), "Manage" with two lists and a Bar|Cubby switch, a
// first-run screen that only ever asks, and a new-icon notice, all on top of
// the same generic, id-free detection/apply/undo machinery 0.3.0-0.3.2 built.
//
// Mental model change from 0.3.2: moving an icon is no longer "replace the
// tray arrow with Cubby" as its own visible step. It is "this icon lives on
// the bar, or in Cubby" (bar.layout.tray membership, moved with the official
// `omarchy bar move <id> --section tray` / `--before <arrow>`), and Cubby
// becomes the arrow transparently, the first time anything is actually
// moved into it (see startBringIcons). Still only the official `omarchy bar`
// / `omarchy plugin` commands -- the ones a person would type by hand -- and
// still no plugin ids hard-coded in the detection itself.
//
// The grid shows a STATIC proxy per member: a cached icon glyph (read once
// from the real widget's own hosted item, then cached -- never a live
// binding, so it can never flicker into a clock or a counter again) or, with
// no glyph, the member's name's initial letter (Clara's LEIAME rule 2). The
// real widgets stay mounted in the existing 0x0 dock the whole time, purely
// so a click on a tile can still open that widget's own real panel
// (pressMember) -- they are never reparented into anything visible anymore,
// which is also what removes 0.3.2's GridLayout-column-width bug.
BarWidget {
  id: root
  moduleName: "io.github.lrm7.cubby"

  property bool dying: false
  property bool gridOpen: false
  // "grid" | "manage" | "bring" -- what the open panel currently shows.
  property string panelMode: "grid"
  // True while "bring" is the first-run "Tidy up your bar" screen rather
  // than a manually opened "Bring icons from my bar" / "Bring more".
  property bool firstRunMode: false
  property var bringChecked: ({})
  property var activeTrayItem: null
  property var activeTrayAnchor: null
  property var submenuStack: []
  property bool menuLevelSettling: false
  // 0.4.1 (right-click fix): one context menu at a time, drawn inside the
  // Cubby window itself (see menuLayer in the card). "" = none, "tray" = an
  // app's own tray menu, "member" = the plugin tile menu. A single value is
  // what makes "two menus at once" impossible.
  property string menuKind: ""
  readonly property bool trayMenuOpen: menuKind === "tray"
  readonly property bool memberMenuOpen: menuKind === "member"
  property string memberMenuId: ""
  // The tile the menu hangs from, in Cubby window coordinates (stored when
  // the menu opens, so it survives the tile being rebuilt).
  property real menuAnchorX: 0
  property real menuAnchorY: 0
  property real menuAnchorW: 0
  property real menuAnchorH: 0

  // The bar parents its tray section (a ModuleList of real ModuleSlots) here.
  // Bar.qml ModuleSlot.hostsTraySection only checks that this property exists.
  // Its VALUE, granted only once this widget should actually host the tray
  // section, is managed by recomputeHostCandidate/updateSectionHost below —
  // never assign it directly from anywhere else.
  property Item sectionHost: null

  // Keeps sectionHost (and the grid it feeds) correct the moment the real
  // layout changes by ANY means — our own moves, Undo, anything else —
  // without needing a shell restart. bar itself only exists once the bar's
  // WidgetHost injects it (after this widget finishes loading), hence
  // onBarChanged; bar.layoutConfig is reassigned (not mutated) on every live
  // layout sync, which fires layoutConfigChanged reliably.
  //
  // A Timer child, not Qt.callLater(function...): a callLater closure lives
  // in the engine's own queue, detached from any QML object's lifetime, so
  // one scheduled right before a plugin disable still fires after this
  // widget is gone — "Property 'recomputeHostCandidate' ... is not a
  // function" (0.3.2, confirmed live, box test). A Timer is parented to
  // root, so it is destroyed together with root and simply never fires if
  // root goes away first; restart() also coalesces repeated calls into one.
  Timer {
    id: hostRecheck
    interval: 0
    repeat: false
    onTriggered: root.recomputeHostCandidate()
  }
  onBarChanged: hostRecheck.restart()
  Connections {
    target: bar
    function onLayoutConfigChanged() { hostRecheck.restart() }
  }
  // The section's widgets grow from their start edge inside the (hidden) dock.
  readonly property string sectionEdge: "start"
  // Nothing of the section shows on the bar itself, so the bar draws no drop
  // outline over the arrow (Bar.qml ModuleSlot.traySectionGeometry).
  readonly property var sectionShown: null
  // While a panel opened from a tile is up, the bar says so (PluginBarApi).
  readonly property bool memberPanelOpen: !!bar && bar.traySectionPopoutOpen === true

  // Clara's LEIAME rule 5: 3 columns / 300px panel up to 1600px of SCREEN
  // width, 4 columns / 380px above. Based on the screen, not the bar or the
  // panel itself, so it does not change every time the panel's own content
  // does.
  readonly property int gridColumns: card.screenW > 1600 ? 4 : 3
  readonly property int panelWidth: card.screenW > 1600 ? 380 : 300
  // 0.3.5 (pedido explícito, prova da caixa): a tela de primeira vez usa a
  // largura do desenho da Clara (03-primeira-vez.html, ~444px), não a
  // largura responsiva da grade -- só essa tela, não Gerenciar nem
  // "Trazer mais" aberta manualmente (ver panelActiveWidth abaixo).
  readonly property int firstRunWidth: 444
  readonly property int panelActiveWidth: (root.panelMode === "bring" && root.firstRunMode) ? root.firstRunWidth : root.panelWidth

  readonly property bool opened: gridOpen
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  // 0.3.4 (diferença visual pedida): textos do painel usam a fonte sans do
  // sistema, não a da barra (comumente monoespaçada, com patch Nerd Font).
  // Glifos (ícones Nerd Font) continuam em fontFamily -- uma fonte sans
  // não tem esses codepoints da área de uso privado.
  readonly property string panelTextFontFamily: Qt.application.font.family
  readonly property int submenuDepth: submenuStack.length
  readonly property string currentTitle: submenuDepth > 0 ? String(submenuStack[submenuDepth - 1].title || "") : ""
  readonly property var currentChildren: submenuDepth > 0
    ? submenuStack[submenuDepth - 1].opener.children
    : trayMenuOpener.children

  // Tokyo Night per Clara's rule 10, but theme-derived where Omarchy exposes
  // an equivalent: background/border/text already come from the bar's own
  // theme (root.foreground, Commons.Color.popups.*). Omarchy has no single
  // "surface" role, so surfaceColor is computed FROM the theme's own popup
  // background (a Tokyo-Night-like lightening step) instead of a hard-coded
  // hex, so a different installed theme still gets a consistent, readable
  // tile/row/toast surface. "ok" (the success tick) has no theme role either
  // and stays the literal Tokyo Night green, as rule 10 allows.
  readonly property color surfaceColor: Qt.lighter(Commons.Color.popups.background, 1.35)
  readonly property color surfaceHoverColor: Qt.lighter(Commons.Color.popups.background, 1.55)
  readonly property color dimColor: Commons.Color.muted
  readonly property color accentColor: Commons.Color.accent
  readonly property color okColor: "#9ece6a"

  // The tucked ids, as the bar has them: layout.tray, in order.
  readonly property var memberIds: {
    var layout = bar && bar.layoutConfig ? bar.layoutConfig : null
    var rows = layout && Array.isArray(layout.tray) ? layout.tray : []
    var out = []
    for (var i = 0; i < rows.length; i++) {
      var id = rows[i] ? String(rows[i].id || "") : ""
      if (id && id !== root.moduleName) out.push(id)
    }
    return out
  }

  // Passive stays. Superwhisper reports Passive while a widget for it is loaded,
  // and filtering that status is what kept its icon out of the grid.
  readonly property var trayItems: {
    var holder = SystemTray.items
    var values = holder && holder.values ? holder.values : []
    var shown = []
    var n = values && values.length !== undefined ? values.length : 0
    for (var i = 0; i < n; i++) if (values[i]) shown.push(values[i])
    return shown
  }

  // ------------------------------------------------------------------
  // App labels use the same fields as omarchy.tray's trayTooltip()
  // (tooltipTitle || title || id), then strip a trailing unread counter.
  // sni-names.sh (process + .desktop Name) is only a fallback when that
  // value is empty or technical (__main__.py, a status-icon id, etc.).
  // Icons use item.icon, the same property the stock tray draws.
  // ------------------------------------------------------------------
  property var sniNameMap: ({})
  readonly property string pluginDir: {
    var u = String(Qt.resolvedUrl("."))
    u = u.replace(/^file:\/\//, "")
    try { u = decodeURIComponent(u) } catch (e) {}
    return u.replace(/\/+$/, "")
  }
  // Drop a trailing unread counter the tray sometimes appends to ToolTip
  // or Title ("Grok Bot (1)", "App [3]"). Parentheses in the middle of a
  // real name are left alone.
  function stripUnreadCount(s) {
    return String(s || "").replace(/^\s+|\s+$/g, "").replace(/\s*(\(\d+\)|\[\d+\])\s*$/, "")
  }
  function isTechnicalName(s) {
    var t = String(s || "").replace(/^\s+|\s+$/g, "")
    if (!t) return true
    if (/^__/.test(t)) return true
    if (/^(main|__main__|__init__)(\.(py|pyw|pyc))?$/i.test(t)) return true
    if (/\.(py|pyw|pyc|sh|pl|rb|js|mjs|jar|exe|bin|appimage)$/i.test(t)) return true
    if (/^(python[0-9.]*|perl|ruby|node|java|bash|sh)$/i.test(t)) return true
    // A whole command line (Electron often stuffs flags into the "name").
    if (/\s--/.test(t)) return true
    // SNI ids like "Grok Bot_status_icon_1" are not a label.
    if (/_status_icon(_\d+)?$/i.test(t)) return true
    return false
  }
  function prettySniId(s) {
    var t = String(s || "").replace(/^\s+|\s+$/g, "")
    t = t.replace(/\.(py|pyw|pyc|sh|pl|rb|js)$/i, "")
    t = t.replace(/_status_icon(_\d+)?$/i, "")
    t = t.replace(/[_]+/g, " ").replace(/\s+/g, " ").replace(/^\s+|\s+$/g, "")
    if (!t || root.isTechnicalName(t)) return ""
    return t
  }
  // Same fields and order as omarchy.tray's trayTooltip() in
  // /usr/share/omarchy/shell/plugins/bar/widgets/Tray.qml:
  // item.tooltipTitle || item.title || item.id.
  function systemTrayLabel(item) {
    if (!item) return ""
    var tip = "", title = "", id = ""
    try { tip = String(item.tooltipTitle || "") } catch (e1) { tip = "" }
    try { title = String(item.title || "") } catch (e2) { title = "" }
    try { id = String(item.id || "") } catch (e3) { id = "" }
    return root.stripUnreadCount(tip || title || id)
  }
  function sniDisplayName(item) {
    if (!item) return "App"
    var system = root.systemTrayLabel(item)
    if (system && !root.isTechnicalName(system) && system.length <= 60) return system
    var id = ""
    try { id = String(item.id || "").replace(/^\s+|\s+$/g, "") } catch (e) { id = "" }
    var mapped = root.sniNameMap[id] ? String(root.sniNameMap[id]) : ""
    var cands = [mapped, root.prettySniId(id)]
    for (var i = 0; i < cands.length; i++) {
      var c = String(cands[i] || "").replace(/^\s+|\s+$/g, "")
      if (c && !root.isTechnicalName(c) && c.length <= 60) return c
    }
    return "App"
  }
  function refreshSniNames() {
    if (sniNamesProc.running || !root.pluginDir) return
    // Only ask sni-names.sh when Omarchy's own tray label is empty or
    // technical. The script is a fallback, not the first source.
    var wanted = []
    var items = root.trayItems
    for (var i = 0; i < items.length; i++) {
      var it = items[i]
      if (!it) continue
      var sid = String(it.id || "")
      var system = root.systemTrayLabel(it)
      if (sid && root.isTechnicalName(system) && wanted.indexOf(sid) === -1) wanted.push(sid)
    }
    if (wanted.length === 0) return
    sniNamesProc.command = ["bash", root.pluginDir + "/sni-names.sh"].concat(wanted)
    sniNamesProc.running = true
  }
  Timer {
    id: sniNamesTimer
    interval: 1200
    repeat: false
    onTriggered: {
      // Revisão 0.3.7: com uma busca ainda em andamento, tenta de novo (antes
      // o item que chegou nesse intervalo ficava sem nome até a próxima mudança).
      if (sniNamesProc.running) { sniNamesTimer.restart(); return }
      root.refreshSniNames()
    }
  }
  onTrayItemsChanged: { sniNamesTimer.restart(); root.checkMenuTargets() }
  Component.onCompleted: sniNamesTimer.restart()
  Process {
    id: sniNamesProc
    stdout: StdioCollector {
      id: sniNamesOut
      waitForEnd: true
      onStreamFinished: {
        var map = {}
        var lines = String(sniNamesOut.text || "").split("\n")
        for (var i = 0; i < lines.length; i++) {
          var parts = lines[i].split("\t")
          if (parts.length >= 2 && parts[0] && parts[1]) map[parts[0]] = parts[1]
        }
        root.sniNameMap = map
      }
    }
  }

  function open() {
    gridOpen = true
    if (root.panelMode === "") root.panelMode = "grid"
  }
  function close() {
    gridOpen = false
    panelMode = "grid"
    closeMenus()
  }
  function toggle() { if (gridOpen) close(); else open() }
  // A tile's panel taking over closes the grid; the panel is anchored to the
  // tile, which keeps its place on screen under the arrow.
  function closeForPopoutSwitch() {
    gridOpen = false
    panelMode = "grid"
    closeMenus()
  }

  function safeId(id) {
    var s = String(id || "")
    return /^[A-Za-z0-9._-]+$/.test(s) ? s : ""
  }

  // The real tile for an id, inside our own section area. Used by the IPC
  // openMember test hook (presses the tile the way a click would) and by
  // glyphFor (reads the tile's own icon, once, to cache it).
  // Looks for the bar's own ModuleSlot for `id` (the host's internal
  // wrapper exposing activeItem/moduleName/widgetKey for every widget, in
  // every section -- see Bar.qml), starting the search at `startNode` and
  // giving up after `maxDepth` levels.
  function _findModuleSlot(startNode, id, maxDepth) {
    var want = String(id || "")
    var found = null
    function walk(node, depth) {
      if (!node || found || depth > maxDepth) return
      try {
        if (node.activeItem && String(node.moduleName || "") === want && ("widgetKey" in node)) { found = node; return }
      } catch (e) {}
      var kids = null
      try { kids = node.children } catch (e2) { kids = null }
      if (!kids) return
      for (var i = 0; i < kids.length; i++) walk(kids[i], depth + 1)
    }
    walk(startNode, 0)
    return found
  }

  function tileFor(id) {
    return root._findModuleSlot(sectionArea, id, 6)
  }

  // 0.3.4 fix (achado na caixa, item 13): tileFor só varre sectionArea
  // (a seção que o Cubby hospeda) -- um ícone novo que caiu em
  // left/center/right mora na árvore de OUTRO widget da barra, fora
  // disso, então o glifo/anel sempre caíam na inicial. card.barWindow é
  // a MESMA janela da barra inteira (todo widget da barra é descendente
  // dela, em qualquer seção -- ver Bar.qml), então uma busca mais ampla a
  // partir dali encontra o ModuleSlot de qualquer id, achado ou não pelo
  // Cubby. Só usada para o aviso de ícone novo (não para os membros da
  // grade, que continuam restritos a sectionArea).
  function tileForAnywhere(id) {
    var tile = root.tileFor(id)
    if (tile) return tile
    var barRoot = card.barWindow ? card.barWindow.contentItem : null
    if (!barRoot) return null
    return root._findModuleSlot(barRoot, id, 24)
  }

  function glyphForAnywhere(id) {
    var tile = root.tileForAnywhere(id)
    var item = tile ? tile.activeItem : null
    var raw = root._findGlyphText(item, 0)
    var glyph = root._firstGlyph(raw)
    if (glyph) return glyph
    if (root.glyphReserveMap[id]) return root.glyphReserveMap[id]
    var name = root.friendlyName(id)
    return name ? name.charAt(0).toUpperCase() : "\uf10c"
  }

  function _findPressTarget(tile) {
    if (!tile || !tile.activeItem) return null
    var target = null
    function seek(node, depth) {
      if (!node || target || depth > 16) return
      // visible is not required: a widget hosted in the Cubby dock may be
      // drawn at 0x0 and still expose triggerPress.
      try { if (typeof node.triggerPress === "function") { target = node; return } } catch (e) {}
      var kids = null
      try { kids = node.children } catch (e2) { kids = null }
      if (!kids) return
      for (var i = 0; i < kids.length; i++) seek(kids[i], depth + 1)
    }
    seek(tile.activeItem, 0)
    return target
  }

  // Open a member the way the Omarchy bar itself does: shell.toggle /
  // shell.summon (for bar-widget panels this calls bar.summonBarWidget,
  // then item.open()). Omaphones uses that same path from its service
  // (shell.summon(pluginId)). Button search and omarchy-shell IPC are
  // fallbacks only. Logs CUBBY_PANEL <id> via=<method>.
  function _systemOpenPanel(id) {
    var bid = String(id || "")
    if (!bid || !root.bar) return ""
    var shell = root.bar.shell
    if (shell && typeof shell.toggle === "function") {
      try {
        if (shell.toggle(bid) === true) return "shell.toggle"
      } catch (e1) {}
    }
    if (shell && typeof shell.summon === "function") {
      try {
        if (shell.summon(bid) === true) return "shell.summon"
      } catch (e2) {}
    }
    if (typeof root.bar.summonBarWidget === "function") {
      try {
        if (root.bar.summonBarWidget(bid) === true) return "bar.summonBarWidget"
      } catch (e3) {}
    }
    if (typeof root.bar.findPanelWidget === "function") {
      try {
        var item = root.bar.findPanelWidget(bid)
        if (item && typeof item.toggle === "function") { item.toggle(); return "widget.toggle" }
        if (item && typeof item.open === "function") { item.open(); return "widget.open" }
      } catch (e4) {}
    }
    return ""
  }

  function offerKeepOnBar(id) {
    console.log("CUBBY_PANEL " + id + " via=none")
    var target = root.safeId(id)
    var ourId = root.safeId(root.moduleName)
    var script = (target && ourId)
      ? "omarchy bar move \"" + target + "\" --before \"" + ourId + "\""
      : ""
    root.showToast(Strings.text.cannotOpenPanel, script, null, Strings.text.keepOnBar)
  }

  function pressMember(id) {
    root.closeForPopoutSwitch()
    var via = root._systemOpenPanel(id)
    if (via) {
      console.log("CUBBY_PANEL " + id + " via=" + via)
      return
    }
    var tile = root.tileFor(id)
    var target = tile ? root._findPressTarget(tile) : null
    if (target) {
      target.triggerPress(Qt.LeftButton)
      console.log("CUBBY_PANEL " + id + " via=triggerPress")
      return
    }
    var safe = root.safeId(id)
    if (safe) {
      root.runScript(["omarchy-shell", "shell", "toggle", safe], function(out, err, code) {
        if (code === 0) console.log("CUBBY_PANEL " + id + " via=omarchy-shell.toggle")
        else root.offerKeepOnBar(id)
      })
      return
    }
    root.offerKeepOnBar(id)
  }

  // Plugin tile right-click: a small Cubby menu (move back to the bar,
  // Manage). The previous triggerPress(RightButton) path often did
  // nothing — many plugins have no visible WidgetButton in the dock.
  function openMemberMenu(id, anchor) {
    if (root.dying) return
    var safe = String(id || "")
    root.closeMenus()
    if (!safe) return
    root.noteMenuAnchor(anchor)
    root.memberMenuId = safe
    root.menuKind = "member"
  }

  // Remember where the tile is, in the coordinates of the Cubby window (the
  // menu layer covers that whole window, so scene coordinates are menu
  // coordinates). With no tile, hang the menu from the card's top-right.
  function noteMenuAnchor(anchor) {
    var ok = false
    try {
      if (anchor && anchor.width > 0) {
        var p = anchor.mapToItem(null, 0, 0)
        root.menuAnchorX = p.x
        root.menuAnchorY = p.y
        root.menuAnchorW = anchor.width
        root.menuAnchorH = anchor.height
        ok = true
      }
    } catch (e) {}
    if (!ok) {
      root.menuAnchorX = card.cardOrigin.x + card.cardW - 40
      root.menuAnchorY = card.cardOrigin.y + 4
      root.menuAnchorW = 1
      root.menuAnchorH = 1
    }
  }

  // Hides whatever menu is open. The app menu's D-Bus handles are kept for
  // 300 ms more, so an entry that was just triggered is not torn down
  // before its call has gone out.
  function closeMenus() {
    trayMenuRetryTimer.stop()
    var hadTray = root.menuKind === "tray" || root.activeTrayItem !== null
    root.menuKind = ""
    root.memberMenuId = ""
    if (hadTray) trayMenuResetTimer.restart()
  }

  function pressMemberRight(id, anchor) {
    root.openMemberMenu(id, anchor)
  }

  function logTiles() {
    var ids = memberIds
    for (var i = 0; i < ids.length; i++) {
      var tile = tileFor(ids[i])
      var item = tile ? tile.activeItem : null
      console.log("CUBBY_TILE " + ids[i] + " " + (item ? (item.visible ? "shown " + Math.round(item.width) + "x" + Math.round(item.height) : "hidden") : "missing"))
    }
  }

  // ------------------------------------------------------------------
  // Friendly names and icon glyphs (DIAGNOSTICO.md §3: no technical id on
  // screen; Clara's LEIAME rules 1 and 2).
  // ------------------------------------------------------------------

  // id -> manifest .name / .barWidget.displayName, filled by startHostScan.
  property var nameMap: ({})

  // Clara's rule 1: the manifest's own name, or the id turned into a
  // readable name (strip the author's dotted prefix, "-"/"." become spaces,
  // title-case) when no manifest name is on hand yet.
  function friendlyName(id) {
    var key = String(id || "")
    if (!key) return key
    var named = root.nameMap[key]
    if (named) return named
    var tail = key
    var dot = tail.lastIndexOf(".")
    if (dot !== -1 && dot < tail.length - 1) tail = tail.slice(dot + 1)
    tail = tail.replace(/[-.]+/g, " ").replace(/^\s+|\s+$/g, "")
    if (!tail) return key
    return tail.replace(/\S+/g, function(w) { return w.charAt(0).toUpperCase() + w.slice(1) })
  }

  // One cached glyph per current member, captured once and never rebound to
  // the live widget afterwards (DIAGNOSTICO.md §1.1/§1.4: the grid must never
  // show live text, a live color or a live width again). Dropped once an id
  // stops being a member, recomputed for ids newly added.
  property var glyphCache: ({})
  // Which cached glyphs came from a real widget read vs. the name-initial
  // fallback (0.3.4 fix, achado na caixa: a inicial ficava presa pra
  // sempre quando o scan rodava antes dos widgets reais existirem — só um
  // glifo lido de verdade entra em cache; o fallback é tentado de novo na
  // próxima passada).
  property var glyphIsReal: ({})
  function ensureGlyphsCaptured() {
    var ids = root.memberIds
    var cache = root.glyphCache
    var real = root.glyphIsReal
    var colors = root.glyphColorCache
    var images = root.imageCache
    var next = {}
    var nextReal = {}
    var nextColors = {}
    var nextImages = {}
    for (var i = 0; i < ids.length; i++) {
      var id = ids[i]
      if ((id in cache) && real[id]) {
        next[id] = cache[id]; nextReal[id] = true
        if (colors[id]) nextColors[id] = colors[id]
        if (images[id]) nextImages[id] = images[id]
        continue
      }
      var tile = root.tileFor(id)
      var item = tile ? tile.activeItem : null
      var node = root._findGlyphNode(item, 0)
      var g = root._firstGlyph(node ? String(node.text) : "")
      if (g) {
        next[id] = g; nextReal[id] = true
        var own = root._ownColorOf(node)
        if (own) nextColors[id] = own
      } else {
        next[id] = root.glyphFor(id)
        var img = root._findIconImage(item, 0)
        if (img) { nextImages[id] = img; nextReal[id] = true }
      }
    }
    root.glyphIsReal = nextReal
    root.glyphColorCache = nextColors
    root.imageCache = nextImages
    root.glyphCache = next
  }
  onMemberIdsChanged: { root.ensureGlyphsCaptured(); root.glyphRetries = 0; glyphRetry.restart(); root.checkMenuTargets() }

  // 0.3.7 fix (prova da caixa, 4.6): um ícone que acabou de entrar no
  // Cubby (logo depois do "Mover") às vezes ainda não desenhou o glifo e
  // ficava com a inicial do nome até reiniciar a barra (o "N" do Nexthop,
  // diferença conhecida desde a 0.3.4). Tenta de novo a cada 1,5s, por até
  // 30s, enquanto algum membro ainda estiver só com a inicial.
  property int glyphRetries: 0
  Timer {
    id: glyphRetry
    interval: 1500
    repeat: true
    onTriggered: {
      var ids = root.memberIds
      var missing = false
      for (var i = 0; i < ids.length; i++) if (!root.glyphIsReal[ids[i]]) { missing = true; break }
      root.glyphRetries += 1
      if (!missing || root.glyphRetries > 20) { stop(); return }
      root.ensureGlyphsCaptured()
    }
  }

  // Best effort, same spirit as tileFor/pressMember above: these are the
  // plugins' own internal items, not a contract Cubby can rely on. A miss
  // (or an unconvincing read) checks the reserve map below, then falls back
  // to the name's initial letter, never an empty cell (Clara's rule 2).
  function glyphFor(id) {
    var tile = root.tileFor(id)
    var item = tile ? tile.activeItem : null
    var raw = root._findGlyphText(item, 0)
    var glyph = root._firstGlyph(raw)
    if (glyph) return glyph
    if (root.glyphReserveMap[id]) return root.glyphReserveMap[id]
    var name = root.friendlyName(id)
    return name ? name.charAt(0).toUpperCase() : "\uf10c"
  }

  // 0.3.5 fix (prova da caixa, F2 do brief): alguns widgets não têm NENHUM
  // glifo de ícone para achar -- Outfit e Drives desenham o próprio ícone
  // num Canvas (sem Text algum); Keyboard Layout mostra o código do
  // teclado ("en", "pt-BR") como texto; Omaphones mostra a porcentagem da
  // bateria ("0", "85") -- todos textos curtos, mas nenhum é um glifo de
  // ícone de verdade, só a defesa de _firstGlyph abaixo (área de uso
  // privado) os rejeita agora. Reserva por id (regra da mesa: "nada fixo
  // além de mapas de reserva por id"), com os códigos conferidos na fonte
  // real de cada um, nunca de memória:
  //  - io.github.ctl0v0.outfit: OutfitIcon.qml desenha `kind: "toolbox"`
  //    -- md-toolbox.
  //  - softwave.drives: DriveIcon também é Canvas -- md-harddisk.
  //  - omarchy.bluetooth: o próprio Panel.qml (lido em
  //    /usr/share/omarchy/shell/plugins/panels/bluetooth/Panel.qml) usa
  //    "󰂯" (U+F00AF, md-bluetooth) quando ligado e sem dispositivo
  //    conectado -- o mesmo da caixa (sem adaptador, o widget fica
  //    invisível e o ícone real nunca aparece).
  //  - omarchy.keyboard-layout: mostra o código do teclado, nunca um
  //    glifo -- md-keyboard.
  //  - omarchy.power: mostra a porcentagem da bateria num Text separado
  //    (labelText), não misturado ao glifo -- md-battery (genérico; o
  //    nível real variaria e seria uma binding viva, que a grade nunca
  //    tem).
  //  - io.github.ncr.omaphones: o próprio Model.js do plugin (HEADPHONES_GLYPH)
  //    usa "\u{f02cb}" -- md-headphones, o mesmo valor.
  readonly property var glyphReserveMap: ({
    "io.github.ctl0v0.outfit": "\u{F09AC}",
    "softwave.drives": "\u{F02CA}",
    "omarchy.bluetooth": "\u{F00AF}",
    "omarchy.keyboard-layout": "\u{F030C}",
    "omarchy.power": "\u{F0079}",
    "io.github.ncr.omaphones": "\u{F02CB}"
  })

  // Looks for the first short `text` in the widget's own tree
  // (BarIconButton/OpticalGlyph draw their icon as a short Text.text, the
  // same Nerd Font glyphs the bar itself already uses).
  function _findGlyphText(node, depth) {
    var hit = root._findGlyphNode(node, depth)
    return hit ? String(hit.text) : ""
  }
  // 0.3.7: the same search, returning the Text item itself, so its own
  // color can be read once too (iconColorFor below).
  function _findGlyphNode(node, depth) {
    if (!node || depth > 6) return null
    try {
      var t = node.text
      if (typeof t === "string" && t.length > 0 && t.length <= 4) return node
      // 0.3.7 fix (prova da caixa, 4.6): "glifo + texto vivo" mais longo
      // que 4 caracteres ("󰓅 92", "󰓅 1024ms" do Nexthop) ficava de fora e
      // o ícone caía na inicial do nome ("N"). Um texto que COMEÇA com um
      // glifo de ícone conta; _firstGlyph fica só com o glifo.
      if (typeof t === "string" && t.length > 4 && root._isIconCodepoint(t.replace(/^\s+/, "").codePointAt(0))) return node
    } catch (e) {}
    var kids = null
    try { kids = node.children } catch (e2) { kids = null }
    if (!kids) return null
    for (var i = 0; i < kids.length; i++) {
      var found = root._findGlyphNode(kids[i], depth + 1)
      if (found) return found
    }
    return null
  }

  // ------------------------------------------------------------------
  // 0.3.7: ícones coloridos (pedido do Muryel; regra 2 da Clara: "mantém a
  // cor do próprio ícone"). Três fontes, nesta ordem, todas lidas UMA vez,
  // como o glifo (nunca uma cor viva):
  //  1. a cor com que o próprio plugin desenha o glifo na barra, quando ela
  //     não é só a cor do texto da barra (um ícone já colorido fica com a
  //     cor dele);
  //  2. um plugin que desenha uma imagem em vez de glifo mostra a própria
  //     imagem, com as cores dela (CubbyGridFlow.imageFor);
  //  3. um glifo monocromático (quase todos: a barra pinta tudo com a cor do
  //     texto) ganha uma cor fixa da paleta do tema atual (colors.toml:
  //     azul, roxo, verde, amarelo, ciano...), escolhida pelo id -- a mesma
  //     cor para o mesmo ícone sempre, em qualquer tela, e acompanha a troca
  //     de tema. Vermelho fica de fora (é a cor de alerta do tema).
  // Desliga com `omarchy bar set io.github.lrm7.cubby colorIcons false
  // --json` (volta a cor única da 0.3.6).
  // ------------------------------------------------------------------
  readonly property bool colorIcons: {
    var v = true
    try { v = root.setting("colorIcons", true) } catch (e) { v = true }
    return !(v === false || v === "false" || v === 0)
  }
  property var glyphColorCache: ({})
  property var imageCache: ({})
  property var themePalette: []
  // One entry per hue (blue, magenta, green, yellow, cyan, orange/bright
  // yellow), so two neighbors rarely look alike.
  readonly property var paletteKeys: ["color4", "color5", "color2", "color3", "color6", "color11"]
  readonly property string themeColorsPath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/current/theme/colors.toml"

  function parsePalette(text) {
    var found = {}
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var m = /^\s*([A-Za-z0-9_]+)\s*=\s*["']?(#[0-9A-Fa-f]{6})["']?/.exec(lines[i])
      if (m) found[m[1]] = m[2].toLowerCase()
    }
    var out = []
    for (var k = 0; k < root.paletteKeys.length; k++) {
      var c = found[root.paletteKeys[k]]
      if (c && out.indexOf(c) === -1) out.push(c)
    }
    return out.length >= 3 ? out : []
  }

  FileView {
    id: themeColorsFile
    path: root.themeColorsPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.themePalette = root.parsePalette(themeColorsFile.text())
    onLoadFailed: root.themePalette = []
  }
  // A theme switch repoints current/theme as a whole; the accent changing
  // is the cheapest reliable signal that it happened.
  Connections {
    target: Commons.Color
    function onAccentChanged() { themeColorsFile.reload() }
  }

  function _colorDistance(a, b) {
    if (!a || !b) return 99
    return Math.abs(a.r - b.r) + Math.abs(a.g - b.g) + Math.abs(a.b - b.b)
  }
  // The glyph's own color, as a hex string, or "" when it is just the bar's
  // text color (or the accent a pressed/active icon briefly takes).
  function _ownColorOf(node) {
    var c = null
    try { c = node ? node.color : null } catch (e) { c = null }
    if (!c || c.a === undefined || c.a < 0.5) return ""
    var plain = [root.foreground, Commons.Color.foreground, Commons.Color.muted, root.accentColor]
    try { if (bar && bar.barForeground) plain.push(bar.barForeground) } catch (e2) {}
    try { plain.push(Commons.Color.bar.text) } catch (e3) {}
    for (var i = 0; i < plain.length; i++) if (root._colorDistance(c, plain[i]) < 0.09) return ""
    // A gray or a grayish tint (an idle/dimmed icon, the theme's own text
    // grays) is still monochrome: only a real hue counts as its own color.
    var hi = Math.max(c.r, c.g, c.b), lo = Math.min(c.r, c.g, c.b)
    if (hi <= 0 || (hi - lo) / hi < 0.3) return ""
    return String(c).slice(0, 7)
  }
  // The first real image a widget draws for itself (a logo), when it has
  // no glyph at all. Small, visible images only -- never a large picture.
  function _findIconImage(node, depth) {
    if (!node || depth > 6) return ""
    try {
      var src = node.source
      if (src !== undefined && node.status !== undefined && String(src) !== "" && node.visible
          && node.width > 0 && node.width <= 64 && node.height > 0 && node.height <= 64
          && /^(file|qrc|image):/.test(String(src)))
        return String(src)
    } catch (e) {}
    var kids = null
    try { kids = node.children } catch (e2) { kids = null }
    if (!kids) return ""
    for (var i = 0; i < kids.length; i++) {
      var found = root._findIconImage(kids[i], depth + 1)
      if (found) return found
    }
    return ""
  }
  function _hashId(id) {
    var h = 5381
    var s = String(id || "")
    for (var i = 0; i < s.length; i++) h = ((h * 33) + s.charCodeAt(i)) % 1000003
    return h
  }
  function paletteColorFor(id) {
    var pal = root.themePalette
    if (!pal || pal.length === 0) return ""
    return pal[root._hashId(id) % pal.length]
  }
  function iconColorFor(id) {
    if (!root.colorIcons) return ""
    var own = root.glyphColorCache[id]
    if (own) return own
    return root.paletteColorFor(id)
  }
  function iconImageFor(id) {
    if (!root.colorIcons) return ""
    return root.imageCache[id] || ""
  }

  // Keeps only the first glyph of a "glyph + live text" label (Nexthop's
  // index/latency/down-clock, DIAGNOSTICO.md §1.1): split on whitespace and
  // take the first token's first character.
  //
  // 0.3.5 fix (prova da caixa, F2 do brief): a checagem só olhava o
  // tamanho (<=4 chars em _findGlyphText) -- um contador "0" (porcentagem
  // de bateria do Omaphones) ou uma inicial de código de teclado ("en")
  // passavam como se fossem glifo. Um glifo de ícone de verdade (Nerd
  // Font, qualquer um já usado neste arquivo) é sempre da Área de Uso
  // Privado -- U+E000 a U+F8FF (BMP) ou U+F0000 em diante (planos
  // suplementares, onde moram os ícones Material Design que esta fonte
  // também traz). Um dígito ou uma letra ASCII nunca é PUA, então cai
  // fora daqui e o chamador recorre ao mapa de reserva / inicial do nome.
  function _isIconCodepoint(cp) {
    if (cp === undefined || cp === null || isNaN(cp)) return false
    return (cp >= 0xE000 && cp <= 0xF8FF) || cp >= 0xF0000
  }
  function _firstGlyph(raw) {
    var s = String(raw || "").replace(/^\s+|\s+$/g, "")
    if (!s) return ""
    var firstToken = s.split(/\s+/)[0]
    if (!firstToken) return ""
    var cp = firstToken.codePointAt(0)
    if (!root._isIconCodepoint(cp)) return ""
    return String.fromCodePoint(cp)
  }

  // ------------------------------------------------------------------
  // Generic detection of "today's tray arrow" (unchanged from 0.3.0-0.3.2):
  // the widget to become, transparently, the moment anything is first moved
  // into Cubby. No plugin ids are hard-coded anywhere below: the clone
  // relation comes from each installed plugin's own manifest
  // (omarchy.clonedFrom, the field `omarchy plugin clone` itself writes),
  // read fresh every time the bring-icons screen opens.
  // ------------------------------------------------------------------

  // id -> its manifest's omarchy.clonedFrom (own id -> "" when it has none).
  property var cloneMap: ({})
  property bool hostScanDone: false
  property bool hostScanBusy: false

  // The bar entry that is today's arrow: literally omarchy.tray, or any
  // installed plugin that declares itself cloned from it. Empty when none
  // is on the bar right now (meaning: Cubby already is the arrow).
  property string hostCandidateId: ""
  property string hostCandidateSection: ""
  property int hostCandidateIndex: -1
  // Whether recomputeHostCandidate has run at least once against a real
  // layout, not just its unset defaults — see recomputeHostCandidate.
  property bool hostCheckDone: false

  property bool actionBusy: false
  property string actionStatus: ""

  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/cubby"
  readonly property string backupDir: root.stateDir + "/backups"
  readonly property string membersStateFile: root.stateDir + "/members.json"

  function isTrayLike(id) {
    var key = String(id || "")
    if (!key) return false
    if (key === "omarchy.tray") return true
    return !!root.cloneMap && String(root.cloneMap[key] || "") === "omarchy.tray"
  }

  // Walks every bar section but the tray's own drawer (its members are
  // contents, not the arrow) looking for the current host, left to right,
  // top to bottom across sections. Cubby's own slot never matches: it has
  // no clonedFrom of its own, by design.
  //
  // Also decides sectionHost (updateSectionHost below) and, the first time a
  // real layout is seen, kicks off loading Cubby's own state (seen members /
  // first-run) — see loadCubbyState. Run after every move, after the host
  // scan, AND reactively (onBarChanged, bar.onLayoutConfigChanged above)
  // whenever the live layout changes by any other means, so the grid and the
  // new-icon detection stay correct with no restart.
  function recomputeHostCandidate() {
    var layout = bar && bar.layoutConfig ? bar.layoutConfig : null
    var sections = ["left", "centerBegin", "center", "centerEnd", "right"]
    var foundId = "", foundSection = "", foundIndex = -1
    for (var s = 0; s < sections.length && !foundId; s++) {
      var list = layout ? layout[sections[s]] : null
      if (!Array.isArray(list)) continue
      for (var i = 0; i < list.length; i++) {
        var id = list[i] ? String(list[i].id || "") : ""
        if (id && root.isTrayLike(id)) { foundId = id; foundSection = sections[s]; foundIndex = i; break }
      }
    }
    root.hostCandidateId = foundId
    root.hostCandidateSection = foundSection
    root.hostCandidateIndex = foundIndex
    // Only a real read of the live layout counts as a check: bar may not be
    // wired up yet on the very first call, and a check against nothing must
    // never grant the host, or seed Cubby's state, by accident.
    if (layout) {
      root.hostCheckDone = true
      if (!root.cubbyStateRequested) {
        root.cubbyStateRequested = true
        root.startHostScan()
        root.loadCubbyState()
      } else if (root.cubbyStateLoaded) {
        root.refreshNewIconQueue()
      }
    }
    root.updateSectionHost()
    root.ensureGlyphsCaptured()
  }

  function updateSectionHost() {
    var granted = root.hostCheckDone && root.hostCandidateId === ""
    root.sectionHost = granted ? sectionArea : null
  }

  function startHostScan() {
    if (!root.hostScanBusy) {
      root.hostScanBusy = true
      var script = "pdir=\"$HOME/.config/omarchy/plugins\"; " +
        "for m in \"$pdir\"/*/manifest.json; do " +
        "[ -f \"$m\" ] || continue; " +
        "id=$(jq -r '.id // \"\"' \"$m\" 2>/dev/null); " +
        "clone=$(jq -r '.omarchy.clonedFrom // \"\"' \"$m\" 2>/dev/null); " +
        "name=$(jq -r '(.name // .barWidget.displayName // \"\") | gsub(\"\\t\";\" \")' \"$m\" 2>/dev/null); " +
        "[ -n \"$id\" ] && printf '%s\\t%s\\t%s\\n' \"$id\" \"$clone\" \"$name\"; " +
        "done; true"
      hostScanProc.command = ["bash", "-lc", script]
      hostScanProc.running = true
    }
  }

  function applyHostScan(output) {
    var clones = ({})
    var names = ({})
    var lines = String(output || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i]
      if (!line) continue
      var parts = line.split("\t")
      var id = parts[0] || ""
      var clone = parts.length > 1 ? parts[1] : ""
      var name = parts.length > 2 ? parts[2] : ""
      if (id) {
        clones[id] = clone
        if (name) names[id] = name
      }
    }
    root.cloneMap = clones
    root.nameMap = names
    root.hostScanDone = true
    root.hostScanBusy = false
    root.recomputeHostCandidate()
  }

  Process {
    id: hostScanProc
    stdout: StdioCollector { id: hostScanOut; waitForEnd: true; onStreamFinished: root._hostScanOutput = text }
    onExited: root.applyHostScan(hostScanOut.text || root._hostScanOutput || "")
  }
  property string _hostScanOutput: ""

  // ------------------------------------------------------------------
  // A single generic script runner, queued so two actions can never land on
  // the same live shell.json read/write at once. Everything that mutates the
  // bar or Cubby's own state file below goes through this.
  // ------------------------------------------------------------------
  property var _scriptQueue: []
  property bool _scriptBusy: false
  property var _scriptCallback: null
  function runScript(argv, cb) {
    root._scriptQueue.push({ argv: argv, cb: cb })
    root._pumpScriptQueue()
  }
  function _pumpScriptQueue() {
    if (root._scriptBusy || root._scriptQueue.length === 0) return
    var job = root._scriptQueue.shift()
    root._scriptBusy = true
    root._scriptCallback = job.cb
    scriptProc.command = job.argv
    scriptProc.running = true
  }
  // 0.3.4 fix (achado na caixa): stdout e stderr chegavam juntos num só
  // argumento (`err || out`) -- um aviso benigno no stderr (locale,
  // .bash_profile) virava o "conteúdo" que loadCubbyState lia como o
  // members.json, fazendo o Cubby se achar na primeira vez de novo.
  // Agora o callback recebe os dois separados; quem lê um arquivo usa só
  // `out`, quem só quer uma mensagem de erro usa `err || out`.
  Process {
    id: scriptProc
    stdout: StdioCollector { id: scriptOut; waitForEnd: true; onStreamFinished: root._scriptStdout = text }
    stderr: StdioCollector { id: scriptErr; waitForEnd: true; onStreamFinished: root._scriptStderr = text }
    onExited: function(code) {
      var out = String(scriptOut.text || root._scriptStdout || "")
      var err = String(scriptErr.text || root._scriptStderr || "")
      root._scriptBusy = false
      var cb = root._scriptCallback
      root._scriptCallback = null
      if (cb) cb(out, err, code)
      root._pumpScriptQueue()
    }
  }
  property string _scriptStdout: ""
  property string _scriptStderr: ""

  // ------------------------------------------------------------------
  // Cubby's own state: which ids have already been seen (and, for a seen
  // id, whether it was kept on the bar or moved to Cubby), and whether the
  // first-run screen has already been shown. Lives entirely under
  // ~/.local/state/cubby/, never in shell.json (the "Not now changes
  // nothing" / "new-icon notice only once" requirements).
  // ------------------------------------------------------------------
  property bool cubbyStateRequested: false
  property bool cubbyStateLoaded: false
  property var seenMembers: ({})
  property bool firstRunShown: false
  property var noticeQueue: []
  property string noticeId: ""

  function cloneObj(m) {
    var o = {}
    for (var k in m) o[k] = m[k]
    return o
  }

  // Every id the bar carries right now, outside the tray drawer and outside
  // Cubby itself.
  function allBarMemberIds() {
    var layout = bar && bar.layoutConfig ? bar.layoutConfig : null
    var sections = ["left", "centerBegin", "center", "centerEnd", "right"]
    var out = []
    for (var s = 0; s < sections.length; s++) {
      var list = layout ? layout[sections[s]] : null
      if (!Array.isArray(list)) continue
      for (var i = 0; i < list.length; i++) {
        var id = list[i] ? String(list[i].id || "") : ""
        if (id && id !== root.moduleName) out.push(id)
      }
    }
    return out
  }

  // 0.3.4 fix (achado na caixa, item 7): a tela de primeira vez/Trazer
  // propunha TODO mundo da barra visível (allBarMemberIds varre
  // left/centerBegin/center/centerEnd/right), então pré-marcava e, num
  // teste, removeu Menu, Workspaces, janelas e relógio da barra -- nenhum
  // desses nunca deveria aparecer aqui.
  //
  // 0.3.5 fix (prova da caixa, F1/ponto 1 do brief): ler 'right' CONTINUA
  // errado enquanto o Cubby ainda não é a seta. Na mesa, os 11 ícones que
  // o Cubby deve oferecer na primeira vez (Superwhisper, Outfit,
  // Bluetooth, etc.) já estão em `layout.tray`, escondidos atrás da seta
  // de hoje -- 'right' é o que a pessoa já escolheu deixar visível, e
  // "Mover 9" chegou a esvaziar a barra. Enquanto `hostCandidateId` não
  // for vazio (Cubby não é a seta), os candidatos são só os ids JÁ na
  // bandeja (`memberIds`, que já filtra o próprio id do Cubby) -- nunca
  // left/center*/right, e sem o filtro de nome abaixo (que só faz
  // sentido para widgets de 'right'; Bluetooth/Network/etc. na bandeja
  // são candidatos válidos, são o que a bandeja já tem). Só depois do
  // Cubby já ser a seta (hostCandidateId vazio) é que "Trazer mais da
  // barra" volta a oferecer 'right' -- aí sim com o filtro de nome
  // (workspaces/menu/relógio/indicadores nunca ficam em 'right', mas uma
  // segunda camada de defesa cobre um desktop atípico que os tenha lá).
  readonly property var neverBringNamePattern: /workspace|menu|clock|indicator/i
  function bringCandidates() {
    var held = root.drawerHeld()
    var out = []
    if (root.hostCandidateId !== "") {
      out = root.memberIds.slice()
    } else {
      var layout = bar && bar.layoutConfig ? bar.layoutConfig : null
      var list = layout && Array.isArray(layout.right) ? layout.right : []
      for (var i = 0; i < list.length; i++) {
        var id = list[i] ? String(list[i].id || "") : ""
        if (!id || id === root.moduleName) continue
        if (root.neverBringNamePattern.test(id) || root.neverBringNamePattern.test(root.friendlyName(id))) continue
        out.push(id)
      }
    }
    // 0.3.7: ícones guardados em outra gaveta da barra (ver drawerHeld)
    // entram também -- os que já estão na lista (um membro do Pocket em
    // 'right') não se repetem.
    for (var h = 0; h < held.length; h++) if (out.indexOf(held[h].id) === -1) out.push(held[h].id)
    return out
  }

  // ------------------------------------------------------------------
  // 0.3.7: importar de OUTRA gaveta da barra (pedido do Otto: Pocket e Bar
  // Folder). Nenhum id de plugin aqui: uma gaveta é qualquer item da barra
  // (fora o Cubby) cujo próprio item em bar.layout guarda a lista --
  //  - "members", texto com ids separados por vírgula, de ícones que
  //    continuam na barra, só escondidos (o jeito do Pocket) -> kind
  //    "pocket": move o item de onde está para a bandeja do Cubby;
  //  - "widgets", lista de ids (ou objetos com "id") de ícones que saíram
  //    da barra e moram dentro da gaveta (o jeito do Bar Folder) -> kind
  //    "folder": põe o ícone na bandeja do Cubby, com os ajustes que ele
  //    tinha lá dentro.
  // Em ambos, o id sai da lista da gaveta na MESMA escrita do shell.json
  // (drawers.sh, pelo helper oficial omarchy-shell-config), e o Desfazer
  // devolve a cópia do shell.json salva logo antes.
  // ------------------------------------------------------------------
  function drawerHeld() {
    var layout = bar && bar.layoutConfig ? bar.layoutConfig : null
    if (!layout) return []
    var sections = ["left", "centerBegin", "center", "centerEnd", "right"]
    var onBar = {}
    var inTray = {}
    var all = sections.concat(["tray"])
    for (var a = 0; a < all.length; a++) {
      var l = layout[all[a]]
      if (!Array.isArray(l)) continue
      for (var b = 0; b < l.length; b++) {
        var bid = l[b] ? String(l[b].id || "") : ""
        if (!bid) continue
        onBar[bid] = true
        if (all[a] === "tray") inTray[bid] = true
      }
    }
    var out = []
    var taken = {}
    function usable(wid) {
      return wid && wid !== root.moduleName && !taken[wid] && !inTray[wid] && !root.isTrayLike(wid)
    }
    for (var s = 0; s < sections.length; s++) {
      var list = layout[sections[s]]
      if (!Array.isArray(list)) continue
      for (var i = 0; i < list.length; i++) {
        var e = list[i]
        var drawerId = e ? root.safeId(e.id) : ""
        if (!drawerId || drawerId === root.moduleName) continue
        if (Array.isArray(e.widgets)) {
          for (var w = 0; w < e.widgets.length; w++) {
            var item = e.widgets[w]
            var wid = root.safeId(typeof item === "string" ? item : (item && item.id))
            if (usable(wid) && !onBar[wid]) { taken[wid] = true; out.push({ id: wid, drawer: drawerId, kind: "folder" }) }
          }
        }
        if (typeof e.members === "string" && e.members) {
          var parts = e.members.split(",")
          for (var m = 0; m < parts.length; m++) {
            var mid = root.safeId(String(parts[m]).replace(/^\s+|\s+$/g, ""))
            if (usable(mid) && onBar[mid]) { taken[mid] = true; out.push({ id: mid, drawer: drawerId, kind: "pocket" }) }
          }
        }
      }
    }
    return out
  }
  function drawerHeldMap() {
    var held = root.drawerHeld()
    var map = {}
    for (var i = 0; i < held.length; i++) map[held[i].id] = held[i]
    return map
  }
  // Row label: a held icon says which drawer it comes from.
  function bringRowName(id, heldMap) {
    var rec = heldMap ? heldMap[id] : null
    var name = root.friendlyName(id)
    return rec ? Strings.fmt(Strings.text.inDrawer, [name, root.friendlyName(rec.drawer)]) : name
  }
  function newBackupFile() {
    var d = new Date()
    function two(n) { return (n < 10 ? "0" : "") + n }
    var stamp = d.getFullYear() + two(d.getMonth() + 1) + two(d.getDate()) + "-" + two(d.getHours()) + two(d.getMinutes()) + two(d.getSeconds())
    return root.backupDir + "/shell.json." + stamp + "-" + Date.now() % 1000 + ".bak"
  }
  // Where drawers.sh writes the journal of ONE drawer import (what it changed,
  // nothing else), so Undo can reverse just that against the live config.
  function newJournalFile() {
    return root.stateDir + "/undo/drawer-" + Date.now() + "-" + Math.floor(Math.random() * 100000) + ".json"
  }
  function drawerUndoScript(journalFile) {
    // Single-quoted for bash: both paths are ours (pluginDir/stateDir).
    function q(x) { return "'" + String(x).replace(/'/g, "'\\''") + "'" }
    return "bash " + q(root.pluginDir + "/drawers.sh") + " undo " + q(journalFile)
  }
  // One icon held in another drawer, straight into Cubby (Manage page /
  // new-icon notice path for such an id).
  function performDrawerMove(rec, revertSeen) {
    if (root.actionBusy || !rec) return
    var journalFile = root.newJournalFile()
    var script = "set -e; bash \"$1/drawers.sh\" import \"$2\" \"$3\""
    var argv = ["bash", "-lc", script, "cubby-drawer", root.pluginDir, JSON.stringify([rec]), journalFile]
    var name = root.friendlyName(rec.id)
    root.actionBusy = true
    root.runScript(argv, function(out, err, code) {
      root.actionBusy = false
      if (code === 0) {
        root.pulseArrow()
        root.showToast(Strings.fmt(Strings.text.movedToCubby, [name]), root.drawerUndoScript(journalFile), revertSeen)
      } else {
        root.actionStatus = String(err || out || "").trim()
      }
      hostRecheck.restart()
    })
  }

  function seedSeenMap() {
    var seen = {}
    var mine = root.memberIds
    for (var i = 0; i < mine.length; i++) seen[mine[i]] = "cubby"
    var barIds = root.allBarMemberIds()
    for (var j = 0; j < barIds.length; j++) if (!(barIds[j] in seen)) seen[barIds[j]] = "bar"
    return seen
  }

  // 0.3.4 fix (achado na caixa, item 8): sem members.json, o código só
  // conhecia UMA leitura — "primeira vez de verdade" — e sempre abria a
  // tela. Mas uma atualização vinda da 0.3.2 (que nunca escreveu
  // members.json) também cai nesse "sem arquivo", e não é primeira vez
  // nenhuma: ou o Cubby já é a seta (hostCandidateId vazio — já passou
  // pela troca antes), ou existe um last-import.json da 0.3.2 (o estado
  // de Desfazer persistente daquela versão, removido na 0.3.3 mas que
  // pode ainda estar em disco). Nos dois casos, só semeia o estado,
  // quieto, sem abrir nada.
  function loadCubbyState() {
    var legacyImportFile = root.stateDir + "/last-import.json"
    var marker = "\n---CUBBY-SEP-7f3a---\n"
    root.runScript(["bash", "-lc",
      "cat \"$0\" 2>/dev/null; printf '%s' \"$2\"; [ -f \"$1\" ] && echo yes",
      root.membersStateFile, legacyImportFile, marker], function(out, err, code) {
      var raw0 = String(out || "")
      var sep = raw0.indexOf(marker)
      var raw = (sep === -1 ? raw0 : raw0.slice(0, sep)).replace(/^\s+|\s+$/g, "")
      var hasLegacyImport = /yes/.test(sep === -1 ? "" : raw0.slice(sep + marker.length))
      var parsed = null
      if (raw) { try { parsed = JSON.parse(raw) } catch (e) { parsed = null } }
      root.cubbyStateLoaded = true
      if (parsed && parsed.seen && typeof parsed.seen === "object") {
        root.seenMembers = parsed.seen
        root.firstRunShown = !!parsed.firstRunShown
        root.refreshNewIconQueue()
      } else if (root.hostCandidateId === "" || hasLegacyImport) {
        // Upgrade from 0.3.2 (or earlier), not a fresh install: seed
        // quietly and never open the screen.
        root.seenMembers = root.seedSeenMap()
        root.firstRunShown = true
        root.saveCubbyState()
      } else {
        // No state file, no legacy marker, and Cubby is not the arrow yet:
        // genuinely first run. Seed "seen" with everything already on the
        // bar/in the tray right now, so none of it ever queues a new-icon
        // notice, mark first-run shown, and open the picker screen — all
        // three before anything in shell.json has been touched, and none
        // of it written there either.
        root.seenMembers = root.seedSeenMap()
        root.firstRunShown = true
        root.saveCubbyState()
        root.bringChecked = root.defaultBringChecks()
        root.firstRunMode = true
        root.panelMode = "bring"
        root.gridOpen = true
      }
    })
  }

  function saveCubbyState(onSaved) {
    var payload = JSON.stringify({ firstRunShown: root.firstRunShown, seen: root.seenMembers })
    root.runScript(["bash", "-lc",
      "mkdir -p \"$(dirname \"$1\")\" && printf '%s' \"$2\" > \"$1\"",
      "cubby-state", root.membersStateFile, payload], function() { if (onSaved) onSaved() })
  }

  // Which bar ids have never been seen (installed after Cubby already had a
  // state file), queued one notice at a time.
  function refreshNewIconQueue() {
    if (!root.cubbyStateLoaded) return
    var barIds = root.allBarMemberIds()
    var fresh = []
    for (var i = 0; i < barIds.length; i++) {
      var id = barIds[i]
      if (id === root.hostCandidateId) continue
      if (!(id in root.seenMembers)) fresh.push(id)
    }
    var kept = root.noticeQueue.filter(function(id) { return fresh.indexOf(id) !== -1 })
    for (var j = 0; j < fresh.length; j++) if (kept.indexOf(fresh[j]) === -1) kept.push(fresh[j])
    root.noticeQueue = kept
    // 0.3.4 fix (achado na caixa, item 12): se o id que está exibido aqui
    // foi decidido em OUTRO monitor (seenMembers recarregado sem ele),
    // fecha também aqui e avança para o próximo pendente -- sem isso, o
    // aviso ficava aberto para sempre neste monitor.
    if (root.noticeId && fresh.indexOf(root.noticeId) === -1) {
      root.noticeId = kept.length > 0 ? kept[0] : ""
    } else if (!root.noticeId && kept.length > 0) {
      root.noticeId = kept[0]
    }
  }

  // The new-icon notice's own two buttons, plus × / Esc (dismissNotice),
  // which always counts as "Keep on bar" (LEIAME rule 11). Asks once per
  // plugin and remembers the answer by simply marking it seen either way.
  function decideNotice(moveIt) {
    var id = root.noticeId
    if (!id) return
    var seen = root.cloneObj(root.seenMembers)
    seen[id] = moveIt ? "cubby" : "bar"
    root.seenMembers = seen
    var queue = root.noticeQueue.filter(function(x) { return x !== id })
    root.noticeQueue = queue
    root.noticeId = queue.length > 0 ? queue[0] : ""
    // 0.3.5 fix (prova da caixa, "pontos menores" do brief): sem o
    // terceiro argumento, Desfazer no toast deste Move devolvia o widget
    // para a barra mas o members.json continuava marcando `id` como
    // "cubby" para sempre (achado com o Cirrus na caixa). revertSeen diz
    // a runUndo o que gravar em seenMembers SE o Desfazer deste toast
    // específico rodar.
    if (moveIt) {
      var revert = {}
      revert[id] = "bar"
      root.performSingleMove(id, true, revert)
    }
    // 0.3.4 fix (achado na caixa, item 12): cada monitor tem sua própria
    // instância do Cubby, cada uma com sua própria fila/estado em memória
    // -- decidir num monitor não avisava o outro, que ficava com o aviso
    // aberto. Depois que o estado está salvo em disco, broadcast chama
    // loadCubbyState em TODA instância viva (inclusive esta), que relê o
    // arquivo (já com a decisão) e refaz a fila -- fecha em todo lugar.
    root.saveCubbyState(function() { root.broadcast("loadCubbyState") })
  }
  function dismissNotice() { root.decideNotice(false) }

  // ------------------------------------------------------------------
  // Moving icons: locate where an id sits today (so a move can be undone
  // exactly), then the move itself, each as the one official command a
  // person would type by hand.
  // ------------------------------------------------------------------

  readonly property var barSections: ["left", "centerBegin", "center", "centerEnd", "tray", "right"]
  function locateWidget(id) {
    var layout = bar && bar.layoutConfig ? bar.layoutConfig : null
    if (!layout) return null
    for (var s = 0; s < root.barSections.length; s++) {
      var section = root.barSections[s]
      var list = layout[section]
      if (!Array.isArray(list)) continue
      for (var i = 0; i < list.length; i++) {
        var rowId = list[i] ? String(list[i].id || "") : ""
        if (rowId === id) return { section: section, index: i }
      }
    }
    return null
  }

  // One icon, one direction: Cubby -> Bar (back in front of the arrow) or
  // Bar -> Cubby (into the tray drawer). Captures the id's current spot
  // first, so the 8s toast's Undo can put it back exactly there.
  // revertSeen (0.3.5, prova da caixa): an optional { id: "bar"|"cubby" }
  // map, passed straight through to showToast/runUndo -- written to
  // seenMembers only if THIS move's own Undo actually runs. Only the
  // new-icon notice's "Move to Cubby" uses it today (see decideNotice):
  // a plain Manage-page move never touched seenMembers either, so it has
  // nothing to revert.
  function performSingleMove(id, toCubby, revertSeen) {
    if (root.actionBusy) return
    var target = root.safeId(id)
    var ourId = root.safeId(root.moduleName)
    if (!target || !ourId || !bar) { root.actionStatus = Strings.text.cannotSave; return }
    if (toCubby) {
      var held = root.drawerHeldMap()[target]
      if (held) { root.performDrawerMove(held, revertSeen); return }
    }
    var loc = root.locateWidget(target)
    var name = root.friendlyName(target)
    var script = toCubby
      ? "omarchy bar move \"" + target + "\" --section tray"
      : "omarchy bar move \"" + target + "\" --before \"" + ourId + "\""
    root.actionBusy = true
    root.runScript(["bash", "-lc", script], function(out, err, code) {
      root.actionBusy = false
      if (code === 0) {
        var undo = loc ? ("omarchy bar move \"" + target + "\" --section " + loc.section + " --index " + loc.index) : ""
        if (toCubby) root.pulseArrow()
        root.showToast(Strings.fmt(toCubby ? Strings.text.movedToCubby : Strings.text.movedToBar, [name]), undo, revertSeen)
      } else {
        root.actionStatus = String(err || out || "").trim()
      }
      hostRecheck.restart()
    })
  }

  // Runs argv detached (setsid, output to a log in stateDir) so a bar reload
  // in the middle of a sequence cannot kill it half-way, and still waits for
  // its exit code (the .rc file) so the caller gets the real result. A bash
  // exit code other than 0 comes back with the log as stderr.
  function detachedArgv(logFile, argv) {
    var detachScript = "log=\"$1\"; shift; mkdir -p \"$(dirname \"$log\")\"; rm -f \"$log.rc\" \"$log.tmp\"; "
      + "setsid bash -c 'rc=\"$1\"; shift; \"$@\"; code=$?; echo \"$code\" > \"$rc.tmp\"; mv \"$rc.tmp\" \"$rc\"; exit \"$code\"' cubby-run \"$log.rc\" \"$@\" < /dev/null > \"$log\" 2>&1 & "
      + "n=0; while [ ! -f \"$log.rc\" ]; do n=$((n+1)); if [ $n -gt 900 ]; then echo \"cubby: timed out ($log)\" >&2; exit 124; fi; sleep 0.2; done; "
      + "code=$(cat \"$log.rc\"); if [ \"$code\" = 0 ]; then echo ok; exit 0; fi; cat \"$log\" >&2; exit \"$code\""
    return ["bash", "-lc", detachScript, "cubby-detach", logFile].concat(argv)
  }

  // Bulk move (first-run or "Bring (more) icons from my bar"): backs up
  // shell.json, becomes the arrow first if Cubby is not already it, then
  // moves every picked id into the tray drawer — all one script, so no
  // `omarchy bar move` can land on a shell.json read half-way through. Builds
  // its own exact-reverse Undo script from each id's position just before
  // this ran (Clara's rule 9: "devolve a barra exatamente como estava, na
  // mesma ordem").
  function startBringIcons(ids) {
    if (root.actionBusy) return
    var ourId = root.safeId(root.moduleName)
    if (!ourId) return
    var cleanIds = []
    for (var i = 0; i < ids.length; i++) {
      var s = root.safeId(ids[i])
      if (s && cleanIds.indexOf(s) === -1) cleanIds.push(s)
    }
    if (cleanIds.length === 0) { root.panelMode = "grid"; return }

    // 0.3.7: ids guardados em outra gaveta seguem por drawers.sh (uma
    // escrita só do shell.json); o resto segue exatamente como na 0.3.6.
    var heldMap = root.drawerHeldMap()
    var drawerRecs = []
    var plainIds = []
    for (var c = 0; c < cleanIds.length; c++) {
      if (heldMap[cleanIds[c]]) drawerRecs.push(heldMap[cleanIds[c]])
      else plainIds.push(cleanIds[c])
    }
    var backupFile = root.newBackupFile()
    var journalFile = root.newJournalFile()

    var needsHostSwap = root.hostCandidateId !== ""
    var hostId = needsHostSwap ? root.safeId(root.hostCandidateId) : ""
    // 0.3.5 fix (prova da caixa, F1/ponto 1 do brief): enquanto o Cubby
    // não é a seta, bringCandidates() já oferece só os ids que estão em
    // `layout.tray` (ver acima) -- "Mover" aqui não move nada, eles já
    // estão na bandeja; é só a troca da seta. Rodar `omarchy bar move
    // --section tray` de novo neles seria, no mínimo, uma reescrita
    // inútil do shell.json (e no limite reordenaria a bandeja); pior,
    // era esse laço que, com a semântica antiga de bringCandidates
    // (lendo 'right'), esvaziava a barra visível. `fromTray` é
    // exatamente needsHostSwap, porque só nesse estado os candidatos
    // oferecidos vêm da bandeja.
    var fromTray = needsHostSwap

    // Captures each id's PREVIOUS SIBLING (not a raw index): the host swap
    // right below inserts/removes a widget in that very same section, which
    // would shift any raw index captured now. An id anchor survives that
    // shift because it says "put me back right after this neighbor",
    // whoever else moved around it in the meantime. Not needed when
    // fromTray: nothing is being relocated, so there is nothing to reverse
    // per id (buildBulkUndoScript below still reverses the host swap).
    var moves = []
    if (!fromTray) {
      for (var j = 0; j < plainIds.length; j++) {
        var loc = root.locateWidget(plainIds[j])
        if (!loc) continue
        var siblings = bar && bar.layoutConfig ? bar.layoutConfig[loc.section] : null
        var prev = Array.isArray(siblings) && loc.index > 0 ? siblings[loc.index - 1] : null
        var afterId = prev ? String(prev.id || "") : ""
        moves.push({ id: plainIds[j], fromSection: loc.section, fromIndex: loc.index, afterId: afterId })
      }
    }

    // $4 = the safety copy of shell.json taken before the Move (kept for
    // you to look at, Undo never uses it), $5 = this plugin's folder,
    // $6 = drawer JSON ("" when no id comes from another drawer),
    // $7 = where drawers.sh writes the journal of that drawer import.
    var drawerJson = drawerRecs.length > 0 ? JSON.stringify(drawerRecs) : ""
    var head = "set -e; backupDir=\"$1\"; ourId=\"$2\"; hostId=\"$3\"; backupFile=\"$4\"; pluginDir=\"$5\"; drawerJson=\"$6\"; journalFile=\"$7\"; "
      + "mkdir -p \"$backupDir\"; src=\"$HOME/.config/omarchy/shell.json\"; "
      + "[ -f \"$src\" ] && cp -a \"$src\" \"$backupFile\"; "
    var tail = "if [ -n \"$drawerJson\" ]; then bash \"$pluginDir/drawers.sh\" import \"$drawerJson\" \"$journalFile\"; fi; echo ok"
    var script, argv
    var fixed = ["bash", "-lc", "", "cubby-bring", root.backupDir, ourId, hostId, backupFile, root.pluginDir, drawerJson, journalFile]
    if (fromTray) {
      script = head
        + "omarchy bar move \"$ourId\" --before \"$hostId\"; omarchy plugin disable \"$hostId\"; "
        + tail
      argv = fixed
    } else {
      script = head
        + "if [ -n \"$hostId\" ]; then omarchy bar move \"$ourId\" --before \"$hostId\"; omarchy plugin disable \"$hostId\"; fi; "
        + "shift 7; for id in \"$@\"; do omarchy bar move \"$id\" --section tray; done; "
        + tail
      argv = fixed.concat(plainIds)
    }
    argv[2] = script

    // 0.3.7 (revisão): o Mover roda DESTACADO, como o Desfazer. Na barra, a
    // troca da seta e as mudanças de seção podem recarregar a própria barra
    // no meio da sequência (visto na caixa sobrecarregada: a seta trocou e o
    // resto ficou por fazer) e uma recarga mata o Process deste widget. Com
    // setsid a sequência termina de qualquer jeito; este widget, se
    // sobreviver, espera o código de saída (arquivo .rc) e mostra o aviso
    // com o Desfazer como antes. Se for recarregado, o aviso se perde, mas a
    // barra fica completa (e o Desfazer da 0.3.6 também só existia aqui).
    argv = root.detachedArgv(root.stateDir + "/bring-" + Date.now() + ".log", argv)

    root.actionBusy = true
    root.runScript(argv, function(out, err, code) {
      root.actionBusy = false
      if (code === 0) {
        // With icons taken out of another drawer, Undo first reverses just
        // that drawer import (from its journal, against the live config; if
        // that is refused nothing else is undone), then the same per-icon
        // reverse as without a drawer.
        var undoScript = root.buildBulkUndoScript(moves, needsHostSwap, hostId, ourId)
        if (drawerRecs.length > 0)
          undoScript = root.drawerUndoScript(journalFile) + " || exit $?; " + undoScript
        root.pulseArrow()
        root.showToast(Strings.fmt(Strings.text.importedToast, [cleanIds.length]), undoScript)
        var seen = root.cloneObj(root.seenMembers)
        for (var k = 0; k < cleanIds.length; k++) seen[cleanIds[k]] = "cubby"
        root.seenMembers = seen
        root.saveCubbyState()
        root.panelMode = "grid"
      } else {
        root.actionStatus = String(err || out || "").trim()
      }
      hostRecheck.restart()
    })
  }

  // Reverse of startBringIcons, built from the exact pre-move snapshot:
  // reinsert each moved id right after its captured neighbor (NOT a raw
  // index — the host swap below still has to run in this same section, and
  // a raw index captured before it would land wrong once that neighbor
  // count changes), ascending by original index so a neighbor that was
  // ALSO moved is already back in place by the time the next one chains
  // off it; then, only if this bulk action also made Cubby the arrow, undo
  // that too — host back first, Cubby's own disable last, since that is
  // the step that takes this widget itself down. Host-swap undo runs AFTER
  // every reinsertion so each one still finds its original section exactly
  // as full as it captured it (host's own temporary slot still occupied).
  function buildBulkUndoScript(moves, needsHostSwap, hostId, ourId) {
    var sorted = moves.slice().sort(function(a, b) { return a.fromIndex - b.fromIndex })
    var lines = ["set -e"]
    for (var i = 0; i < sorted.length; i++) {
      var m = sorted[i]
      lines.push(m.afterId
        ? ("omarchy bar move \"" + m.id + "\" --after \"" + m.afterId + "\"")
        : ("omarchy bar move \"" + m.id + "\" --section " + m.fromSection + " --index 0"))
    }
    if (needsHostSwap && hostId) {
      lines.push("omarchy plugin enable \"" + hostId + "\" --before \"" + ourId + "\"")
      lines.push("omarchy plugin disable \"" + ourId + "\"")
    }
    return lines.join("; ")
  }

  // ------------------------------------------------------------------
  // The one Undo toast (Clara's rule 9 / rule 12): every change shows it for
  // 8s, with its own exact-reverse script. Letting the window pass simply
  // leaves the change as it is -- there is no other, longer-lived Undo
  // surface in this design.
  // ------------------------------------------------------------------
  property string toastText: ""
  property string toastScript: ""
  property string toastActionText: ""
  property bool toastVisible: false
  // 0.3.5 (prova da caixa): { id: "bar"|"cubby" } a gravar em seenMembers
  // SE o Desfazer deste toast específico rodar -- null quando a ação não
  // precisa disso (ver performSingleMove/decideNotice).
  property var toastRevertSeen: null

  Timer {
    id: toastTimer
    interval: 8000
    onTriggered: root.toastVisible = false
  }

  function showToast(message, undoScript, revertSeen, actionText) {
    root.toastText = message
    root.toastScript = undoScript || ""
    root.toastRevertSeen = revertSeen || null
    root.toastActionText = actionText || ""
    root.toastVisible = true
    toastTimer.restart()
  }

  // Undo runs detached (setsid, output to a log in stateDir): a bulk Undo can
  // put items back in left/center, which reloads the bar in the MIDDLE of the
  // sequence and would kill this widget's Process before the script ends.
  // The exit code still comes back through detachedArgv when this widget
  // survives.
  //
  // Exit code 3 means drawers.sh refused to undo a drawer move because what
  // that move changed has been changed again since; the bar is left exactly
  // as it is and a short toast says so.
  function runUndo() {
    if (!root.toastScript || root.actionBusy) { root.toastVisible = false; return }
    var script = root.toastScript
    var revert = root.toastRevertSeen
    root.toastVisible = false
    toastTimer.stop()
    root.actionBusy = true
    var logFile = root.stateDir + "/undo-" + Date.now() + ".log"
    root.runScript(root.detachedArgv(logFile, ["bash", "-lc", script]), function(out, err, code) {
      root.actionBusy = false
      if (code === 3) {
        root.showToast(Strings.text.undoRefused, "", null, Strings.text.ok)
        hostRecheck.restart()
        return
      }
      if (code !== 0) {
        root.actionStatus = String(err || out || "").trim()
        hostRecheck.restart()
        return
      }
      // 0.3.5 fix: undoing a "Move to Cubby" fired from the new-icon notice
      // put the widget back on the bar but members.json kept marking the id
      // as "cubby" (seen with Cirrus). Only when the Undo really ran.
      if (revert) {
        var seen = root.cloneObj(root.seenMembers)
        for (var revertId in revert) seen[revertId] = revert[revertId]
        root.seenMembers = seen
        root.saveCubbyState(function() { root.broadcast("loadCubbyState") })
      }
      hostRecheck.restart()
    })
  }

  // ------------------------------------------------------------------
  // "Bring icons from my bar" / "Tidy up your bar" checklist defaults.
  //
  // 0.3.5 fix (prova da caixa, ponto 1 do brief, decisão de produto): os
  // candidatos de bandeja (hostCandidateId !== "") vêm TODOS marcados --
  // já estão escondidos atrás da seta de hoje, então passá-los para o
  // Cubby não muda nada visível na barra. Um candidato de 'right'
  // (hostCandidateId === "", "Trazer mais da barra") é sempre um widget
  // visível, então vem sempre DESmarcado -- a antiga lista de exceções
  // (Bluetooth/Rede/Som/Bateria/Relógio, pré-marcando o resto) não se
  // aplica mais: nenhum widget visível é pré-marcado.
  // ------------------------------------------------------------------
  function defaultBringChecks() {
    var out = {}
    var ids = root.bringCandidates()
    var preChecked = root.hostCandidateId !== ""
    // 0.3.7: um ícone guardado em outra gaveta já está escondido -- passar
    // para o Cubby não muda nada visível, então vem marcado (mesma regra
    // dos ícones da bandeja acima).
    var held = root.drawerHeldMap()
    for (var i = 0; i < ids.length; i++) out[ids[i]] = preChecked || !!held[ids[i]]
    return out
  }
  function checkedBringIds() {
    var out = []
    var ids = root.bringCandidates()
    for (var i = 0; i < ids.length; i++) if (root.bringChecked[ids[i]]) out.push(ids[i])
    return out
  }
  function toggleBringChecked(id) {
    var next = root.cloneObj(root.bringChecked)
    next[id] = !next[id]
    root.bringChecked = next
  }
  function setAllBringChecked(value) {
    var next = {}
    var ids = root.bringCandidates()
    for (var i = 0; i < ids.length; i++) next[ids[i]] = value
    root.bringChecked = next
  }
  function openBringScreen(isFirstRun) {
    root.firstRunMode = !!isFirstRun
    root.bringChecked = root.defaultBringChecks()
    root.panelMode = "bring"
    root.startHostScan()
  }
  // First run never auto-moves anything: "Not now" (or closing) leaves
  // shell.json untouched, byte for byte -- Cubby's own first-run flag was
  // already saved the moment the screen opened (loadCubbyState), not here.
  function dismissBringScreen() {
    root.firstRunMode = false
    root.panelMode = "grid"
  }

  implicitWidth: arrow.implicitWidth
  implicitHeight: arrow.implicitHeight

  BarIconButton {
    id: arrow
    anchors.fill: parent
    bar: root.bar
    text: root.gridOpen ? "\uf078" : "\uf077"
    tooltipText: ""
    onPressed: function(button) {
      if (button === Qt.LeftButton) root.toggle()
    }
  }

  // Clara's rule 12: after a Move to Cubby, the arrow pulses once (a quick
  // scale bump) at the same moment the toast appears.
  SequentialAnimation {
    id: arrowPulseAnim
    NumberAnimation { target: arrow; property: "scale"; to: 1.18; duration: 90; easing.type: Easing.OutQuad }
    NumberAnimation { target: arrow; property: "scale"; to: 1.0; duration: 170; easing.type: Easing.OutBack }
  }
  function pulseArrow() { arrowPulseAnim.restart() }

  Timer {
    id: menuLevelSettleTimer
    interval: 250
    onTriggered: root.menuLevelSettling = false
  }

  Component { id: submenuOpenerComponent; QsMenuOpener {} }

  QsMenuOpener {
    id: trayMenuOpener
    menu: root.activeTrayItem ? root.activeTrayItem.menu : null
  }

  // Known limitation (not fixed here): Bar.qml builds one bar surface per
  // screen, each with its own WidgetHost and so its own instance of this
  // whole BarWidget — one IpcHandler per screen, all registering the same
  // global target name. Quickshell's IPC is shell-wide, one live handler
  // per target name, so on a multi-monitor bar only ONE instance's handler
  // ever answers (`quickshell ipc call io.github.lrm7.cubby ...`); the
  // others log "Handler was registered but will not be used" and are
  // unreachable by IPC for the rest of that session — which instance wins
  // depends on screen creation order, not on which screen is in use.
  // Clicking the arrow itself is unaffected: it calls this same instance's
  // own toggle() directly, never through IPC, so it already opens the grid
  // on whichever screen's arrow was actually clicked.
  IpcHandler {
    target: "io.github.lrm7.cubby"
    function open(): void { root.open() }
    function close(): void { root.close() }
    function settings(): void {
      root.gridOpen = true
      root.panelMode = "manage"
    }
    function preview(): void {
      root.gridOpen = true
      root.openBringScreen(false)
    }
    function openMember(id: string): void { root.pressMember(id) }
    function tiles(): void { root.logTiles() }
  }

  Component.onDestruction: {
    dying = true
    menuLevelSettleTimer.stop()
    activeTrayItem = null
    activeTrayAnchor = null
    submenuStack = []
    gridOpen = false
    menuKind = ""
    if (sectionHost === sectionArea) sectionHost = null
  }

  // The real widgets stay here, always: a 0x0 clipped dock right next to the
  // arrow, inside the bar window, which is always mapped. 0.3.3 removes the
  // other place they used to live (reparented into the visible grid) --
  // that reparenting is exactly what made the grid show live text, live
  // color and uneven widths (DIAGNOSTICO.md §1.1-§1.4). The grid below is
  // Cubby's own, fully static rendering; the dock only keeps these widgets
  // alive (IPC, timers) and reachable so a tap on a tile can still open the
  // real widget's own panel at the arrow (pressMember).
  Item {
    id: dock
    width: 0
    height: 0
    clip: true
    x: !root.bar ? 0 : root.bar.position === "left" ? root.width
      : root.bar.position === "right" ? -sectionArea.implicitWidth - 1 : 0
    y: !root.bar ? root.height : root.bar.position === "bottom" ? -sectionArea.implicitHeight - 1
      : (root.bar.position === "top" ? root.height : 0)
  }

  // The bar parents a Loader here whose item is the tray section's
  // ModuleList (a GridLayout). Cubby never shows this list itself anymore
  // (see dock above) -- it only has to exist so the bar's own per-widget
  // ModuleSlots (IPC, panels) keep running for whichever ids are tucked in.
  Item {
    id: sectionArea
    parent: dock
    implicitWidth: childrenRect.width
    implicitHeight: childrenRect.height
    width: implicitWidth
    height: implicitHeight

    // The Loader the bar parents here (Bar.qml ModuleSlot traySectionLoader).
    property var sectionLoader: null
    readonly property var sectionList: sectionLoader ? sectionLoader.item : null
    onChildrenChanged: {
      var kids = children
      var found = null
      for (var i = 0; i < kids.length; i++) {
        if (kids[i] && ("sourceComponent" in kids[i]) && ("item" in kids[i])) found = kids[i]
      }
      if (found !== sectionLoader) sectionLoader = found
    }
    onSectionListChanged: if (sectionList) root.ensureGlyphsCaptured()
    Connections {
      target: sectionArea.sectionList
      function onChildrenChanged() { root.ensureGlyphsCaptured() }
    }

    // Was an unconditional `root.sectionHost = sectionArea` — granting it
    // right away raced the real arrow for the same widgets whenever both
    // were briefly on the bar together (installed, not yet made the arrow).
    // See recomputeHostCandidate for why this is conditional now, and
    // hostRecheck (near sectionHost's declaration) for why a Timer and not
    // Qt.callLater.
    Component.onCompleted: hostRecheck.restart()
    Component.onDestruction: if (root && root.sectionHost === sectionArea) root.sectionHost = null
  }

  // The grid: a full-screen layer surface, as every Omarchy panel is
  // (KeyboardPanel), so the tiles in it sit at screen coordinates. It is
  // Cubby's own window rather than a KeyboardPanel: KeyboardPanel replaces
  // the window's contentItem with an alias to its children
  // (Ui/KeyboardPanel.qml "default property alias contentItem"), so a panel
  // anchored on an item inside one cannot map its anchor
  // (Ui/KeyboardPanel.qml anchorScreenPos, line 187).
  // Opening a tile's panel closes the grid (the bar calls
  // closeForPopoutSwitch), the tile goes back to the dock at the arrow, and
  // the panel follows it there.
  PanelWindow {
    id: card

    readonly property bool open: root.gridOpen && !root.dying
    readonly property var barWindow: arrow.QsWindow.window
    readonly property string barPos: root.bar ? String(root.bar.position || "top") : "top"
    readonly property real barThickness: root.bar ? root.bar.barSize : Style.bar.sizeHorizontal
    readonly property int gap: Style.gapsOut
    readonly property int margin: Style.gapsOut
    readonly property int padding: 0
    readonly property var borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
    readonly property real screenW: screen ? screen.width : 0
    readonly property real screenH: screen ? screen.height : 0
    readonly property real cardW: Math.round(root.panelActiveWidth)
    readonly property real cardH: Math.round(Math.min(page.implicitHeight,
      Math.max(120, screenH - barThickness - gap - margin)))

    TransformWatcher {
      id: arrowWatcher
      a: card.barWindow ? card.barWindow.contentItem : null
      b: arrow
    }
    readonly property point arrowPos: {
      arrowWatcher.transform
      if (!card.barWindow || !card.barWindow.contentItem) return Qt.point(0, 0)
      return arrow.mapToItem(card.barWindow.contentItem, 0, 0)
    }
    // Clara's rule 5: the panel opens under the arrow, aligned to its RIGHT
    // edge, never off-screen -- not centered like Ui/KeyboardPanel.qml's
    // cardOrigin (which this replaces for Cubby's own panel).
    readonly property point cardOrigin: {
      var x = 0, y = 0
      if (barPos === "bottom") {
        x = arrowPos.x + arrow.width - cardW
        y = screenH - barThickness - cardH - gap
      } else if (barPos === "left") {
        x = barThickness + gap
        y = arrowPos.y
      } else if (barPos === "right") {
        x = screenW - barThickness - cardW - gap
        y = arrowPos.y
      } else {
        x = arrowPos.x + arrow.width - cardW
        y = barThickness + gap
      }
      x = Math.max(margin, Math.min(x, screenW - cardW - margin))
      y = Math.max(margin, Math.min(y, screenH - cardH - margin))
      return Qt.point(Math.round(x), Math.round(y))
    }

    onOpenChanged: {
      // Whatever closes Cubby (the arrow, another panel, Escape, a click
      // outside, IPC, the bar taking over) takes its menus with it.
      if (!open) root.closeMenus()
      if (!root.bar) return
      if (open) root.bar.requestPopout(root)
      else if (root.bar.activePopout === root) root.bar.releasePopout(root)
      if (open) Qt.callLater(function() { if (card.open) keyCatcher.forceActiveFocus() })
    }

    screen: barWindow ? barWindow.screen : null
    visible: open || surface.opacity > 0
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-keyboard-panel"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    // Input everywhere but the bar strip, so a click on the bar still
    // reaches the bar (the arrow closes the grid, another icon opens its
    // own panel), and a click anywhere else closes the grid.
    mask: Region { item: card.open ? outside : null }

    Item {
      id: outside
      x: card.barPos === "left" ? card.barThickness : 0
      y: card.barPos === "top" ? card.barThickness : 0
      width: card.width - ((card.barPos === "left" || card.barPos === "right") ? card.barThickness : 0)
      height: card.height - ((card.barPos === "top" || card.barPos === "bottom") ? card.barThickness : 0)

      MouseArea {
        anchors.fill: parent
        enabled: card.open
        acceptedButtons: Qt.AllButtons
        onClicked: root.close()
      }
    }

    Item {
      id: keyCatcher
      focus: true
      // Escape closes an open menu first, then Cubby.
      Keys.onEscapePressed: { if (root.menuKind !== "") root.closeMenus(); else root.close() }
    }

    BorderSurface {
      id: surface
      x: card.cardOrigin.x
      y: card.cardOrigin.y
      width: card.cardW
      height: card.cardH
      clip: true
      color: Commons.Color.popups.background
      borderSpec: card.borderSpec
      padding: card.padding
      radius: 14
      opacity: card.open ? 1 : 0
      Behavior on opacity {
        NumberAnimation { duration: Style.duration(card.open ? 180 : 120); easing.type: Easing.OutCubic }
      }

      // Clicks on the card stay on the card.
      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
      }

      Column {
        id: page
        width: root.panelActiveWidth
        spacing: 0

        // -------------------------------------------------- Header (grid)
        // 0.3.4 fix (achado na caixa, item 16): era um Row cujo filho
        // manageBtn usa anchors.right -- Row posiciona filhos sozinho e
        // esses anchors brigam com ele ("Row will not function"). Item não
        // impõe layout, então os anchors funcionam.
        Item {
          width: page.width
          visible: root.panelMode === "grid"
          height: 44
          Item {
            width: page.width - manageBtn.width - 16
            height: parent.height
            Row {
              anchors.left: parent.left
              anchors.leftMargin: 16
              anchors.verticalCenter: parent.verticalCenter
              spacing: 8
              Text {
                textFormat: Text.PlainText
                text: "\uf009"
                color: root.accentColor
                font.family: root.fontFamily
                font.pixelSize: 15
              }
              Text {
                textFormat: Text.PlainText
                text: Strings.text.cubby
                color: root.foreground
                font.family: root.panelTextFontFamily
                font.pixelSize: 15
                font.bold: true
              }
            }
          }
          Rectangle {
            id: manageBtn
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            radius: 8
            color: root.surfaceColor
            border.color: Commons.Color.popups.border
            border.width: 1
            width: manageRow.implicitWidth + 20
            height: 26
            Row {
              id: manageRow
              anchors.centerIn: parent
              spacing: 6
              Text {
                textFormat: Text.PlainText
                text: "\uf013"
                color: root.dimColor
                font.family: root.fontFamily
                font.pixelSize: 11
                anchors.verticalCenter: parent.verticalCenter
              }
              Text {
                textFormat: Text.PlainText
                text: Strings.text.manage
                color: root.foreground
                font.family: root.panelTextFontFamily
                font.pixelSize: 12
                anchors.verticalCenter: parent.verticalCenter
              }
            }
            MouseArea {
              anchors.fill: parent
              onClicked: { root.panelMode = "manage" }
            }
          }
        }

        // ------------------------------------------------------ Grid body
        Column {
          id: gridBody
          visible: root.panelMode === "grid"
          width: page.width
          spacing: 4
          bottomPadding: 10

          // 0.3.5 fix (prova da caixa, F3 do brief): antes do Cubby virar a
          // seta, `memberIds`/`trayItems` já têm conteúdo (a bandeja de
          // hoje, hospedada por OUTRO widget) -- mas o Cubby não tem um
          // ModuleSlot de verdade para esses ids ainda (tileFor só acha
          // algo dentro de sectionArea, que só existe depois da troca), e
          // o log mostrava "no-tile" a cada clique. Mostrar a grade como
          // se já fosse dona desses ícones é mostrar letras mortas que
          // não abrem nada. Enquanto `hostCandidateId !== ""`, a grade
          // conta como vazia de propósito, caindo no estado vazio da
          // Clara ("Trazer ícones" abre o mesmo seletor, agora já restrito
          // à bandeja -- ver bringCandidates).
          readonly property bool ownsSection: root.hostCandidateId === ""
          readonly property int memberCount: gridBody.ownsSection ? root.memberIds.length : 0
          readonly property int sniCount: gridBody.ownsSection ? root.trayItems.length : 0
          readonly property bool isEmpty: memberCount === 0 && sniCount === 0

          CubbyGridFlow {
            id: memberGrid
            width: gridBody.width
            visible: !gridBody.isEmpty && gridBody.memberCount > 0
            columns: root.gridColumns
            model: root.memberIds
            fontFamily: root.fontFamily
            textFontFamily: root.panelTextFontFamily
            foreground: root.foreground
            dimColor: root.dimColor
            surfaceColor: root.surfaceColor
            surfaceHoverColor: root.surfaceHoverColor
            nameFor: root.friendlyName
            glyphFor: function(id) { return root.glyphCache[id] || "\uf10c" }
            colorFor: function(id) { return root.iconColorFor(id) }
            imageFor: function(id) { return root.iconImageFor(id) }
            tooltipFor: function(name) { return Strings.fmt(Strings.text.tooltipOpen, [name]) }
            boundsItem: page
            onTilePressed: function(id) { root.pressMember(id) }
            onTileRightPressed: function(id, anchor) { root.openMemberMenu(id, anchor) }
          }

          // 0.3.4 fix (achado na caixa, item 16): Row com um único filho
          // Text usando anchors.left -- mesmo problema de "Row will not
          // function" dos outros blocos.
          Item {
            visible: !gridBody.isEmpty && gridBody.sniCount > 0
            width: gridBody.width
            height: 22
            Text {
              anchors.left: parent.left
              anchors.leftMargin: 16
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: Strings.text.appsSection
              color: root.dimColor
              font.family: root.panelTextFontFamily
              font.pixelSize: 11
              font.capitalization: Font.AllUppercase
              font.letterSpacing: 0.6
            }
          }

          CubbyGridFlow {
            id: sniGrid
            width: gridBody.width
            visible: !gridBody.isEmpty && gridBody.sniCount > 0
            columns: root.gridColumns
            model: root.trayItems
            fontFamily: root.fontFamily
            textFontFamily: root.panelTextFontFamily
            foreground: root.foreground
            dimColor: root.dimColor
            surfaceColor: root.surfaceColor
            surfaceHoverColor: root.surfaceHoverColor
            isSni: true
            // Re-evaluate labels when sniNameMap fills in after sni-names.sh.
            nameFor: { var _dep = root.sniNameMap; return function(item) { return root.sniDisplayName(item) } }
            // Same source as omarchy.tray's TrayIcon: item.icon.
            iconFor: function(item) { return item && item.icon ? String(item.icon) : "" }
            tooltipFor: function(name) { return Strings.fmt(Strings.text.tooltipOpen, [name]) }
            boundsItem: page
            onTilePressed: function(item, anchor) {
              if (item && item.onlyMenu) root.openTrayMenu(item, anchor)
              else root.activateTray(item)
            }
            onTileRightPressed: function(item, anchor) {
              try { root.openTrayMenu(item, anchor) } catch (e) {}
            }
          }

          // Empty state (Clara's rule 6): never an empty box.
          Column {
            visible: gridBody.isEmpty
            width: gridBody.width
            spacing: 10
            topPadding: 22
            bottomPadding: 24
            Item { width: 1; height: 1 }
            Rectangle {
              anchors.horizontalCenter: parent.horizontalCenter
              width: 62
              height: 62
              radius: 16
              color: root.surfaceColor
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "\uf009"
                color: root.dimColor
                font.family: root.fontFamily
                font.pixelSize: 26
              }
            }
            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              textFormat: Text.PlainText
              text: Strings.text.emptyTitle
              color: root.foreground
              font.family: root.panelTextFontFamily
              font.pixelSize: 15
              font.bold: true
            }
            Text {
              width: gridBody.width - 48
              anchors.horizontalCenter: parent.horizontalCenter
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: Strings.text.emptyBody
              color: root.dimColor
              font.family: root.panelTextFontFamily
              font.pixelSize: 13
            }
            Rectangle {
              anchors.horizontalCenter: parent.horizontalCenter
              radius: 8
              color: root.accentColor
              width: emptyBtnRow.implicitWidth + 28
              height: 34
              Row {
                id: emptyBtnRow
                anchors.centerIn: parent
                spacing: 6
                Text {
                  textFormat: Text.PlainText
                  text: "\uf067"
                  color: Commons.Color.background
                  font.family: root.fontFamily
                  font.pixelSize: 12
                  anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                  textFormat: Text.PlainText
                  text: Strings.text.emptyButton
                  color: Commons.Color.background
                  font.family: root.panelTextFontFamily
                  font.pixelSize: 13
                  font.bold: true
                  anchors.verticalCenter: parent.verticalCenter
                }
              }
              MouseArea {
                anchors.fill: parent
                onClicked: root.openBringScreen(false)
              }
            }
            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              textFormat: Text.PlainText
              text: Strings.text.emptyHint
              color: root.dimColor
              font.family: root.panelTextFontFamily
              font.pixelSize: 11
            }
          }
        }

        // 0.3.4 fix (achado na caixa, item 10): o Desfazer morava aqui,
        // dentro do painel do grid -- se o painel estava fechado (ex.:
        // depois do "Mover para o Cubby" do aviso de ícone novo), a faixa
        // nunca aparecia. Agora é uma janela própria, ancorada na seta
        // (ver "undoWindow" perto do PanelWindow "notice"), igual ao
        // aviso: aparece com ou sem o painel aberto.

        // 0.3.4 (diferença visual nº 3 pedida: "As mudanças valem na
        // hora / Trazer mais da barra" não aparece na grade -- o rodapé
        // da grade foi removido. "Trazer mais" continua acessível pelo
        // botão Gerenciar.)

        // ---------------------------------------------------------- Manage
        CubbyManagePage {
          id: managePage
          width: page.width
          visible: root.panelMode === "manage"
          fontFamily: root.fontFamily
          textFontFamily: root.panelTextFontFamily
          foreground: root.foreground
          dimColor: root.dimColor
          surfaceColor: root.surfaceColor
          accentColor: root.accentColor
          barRows: {
            var ids = root.bringCandidates()
            var held = root.drawerHeldMap()
            var out = []
            for (var i = 0; i < ids.length; i++) out.push({ id: ids[i], name: root.bringRowName(ids[i], held), glyph: root.glyphForAnywhere(ids[i]), color: root.iconColorFor(ids[i]) })
            return out
          }
          cubbyRows: {
            var ids = root.memberIds
            var out = []
            for (var i = 0; i < ids.length; i++) out.push({ id: ids[i], name: root.friendlyName(ids[i]), glyph: root.glyphCache[ids[i]] || root.glyphFor(ids[i]), color: root.iconColorFor(ids[i]) })
            return out
          }
          onBack: root.panelMode = "grid"
          onMoveToCubby: function(id) { root.performSingleMove(id, true) }
          onMoveToBar: function(id) { root.performSingleMove(id, false) }
          onBringMore: root.openBringScreen(false)
        }

        // ------------------------------------------------------------ Bring
        CubbyBringPage {
          id: bringPage
          width: page.width
          visible: root.panelMode === "bring"
          firstRun: root.firstRunMode
          fontFamily: root.fontFamily
          textFontFamily: root.panelTextFontFamily
          foreground: root.foreground
          dimColor: root.dimColor
          surfaceColor: root.surfaceColor
          accentColor: root.accentColor
          scanning: root.hostScanBusy
          rows: {
            var ids = root.bringCandidates()
            var held = root.drawerHeldMap()
            var out = []
            for (var i = 0; i < ids.length; i++) out.push({ id: ids[i], name: root.bringRowName(ids[i], held), glyph: root.glyphForAnywhere(ids[i]), color: root.iconColorFor(ids[i]) })
            return out
          }
          checked: root.bringChecked
          onToggleChecked: function(id) { root.toggleBringChecked(id) }
          onSelectAll: root.setAllBringChecked(true)
          onMove: root.startBringIcons(root.checkedBringIds())
          onDismiss: root.dismissBringScreen()
        }
      }
    }

    // ------------------------------------------------------------ Menus
    // The right-click menus live INSIDE this window, above the panel, not
    // in PopupCards of their own. A PopupCard registers with the bar as a
    // second panel, and the bar answers by closing the active one -- Cubby
    // (the old "first right-click closes Cubby"); it also grabs input on its
    // own and could be left open behind a hidden window. In here there is
    // one window, one input path, one menu (root.menuKind), and the style is
    // the tray menu's own: same card (popups background, border at 45% of
    // the foreground, 8 px padding, corner radius) and the same rows.
    Item {
      id: menuLayer
      x: 0
      y: 0
      width: card.width
      height: card.height
      visible: card.open && root.menuKind !== ""

      // Bounds the menu must stay inside: the window minus the bar strip.
      readonly property real boundsX: outside.x + card.margin
      readonly property real boundsY: outside.y + card.margin
      readonly property real boundsW: Math.max(120, outside.width - card.margin * 2)
      readonly property real boundsH: Math.max(120, outside.height - card.margin * 2)

      // A click anywhere outside the menu closes the menu (and only it).
      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onPressed: function(mouse) { root.closeMenus(); mouse.accepted = true }
      }

      BorderSurface {
        id: menuCard
        readonly property bool isTray: root.menuKind === "tray"
        readonly property var menuBorder: Border.localOrSurfaceSpec("popups", "border",
          Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.45),
          Commons.Color.popups.border, Math.max(1, Style.space(2)))
        readonly property real vInset: contentTopInset + contentBottomInset
        readonly property real wantW: isTray ? Style.space(232) : Style.space(200)
        // Not trayMenuLayout.implicitHeight: that follows the card's own
        // height (the list fills what the header leaves), which would loop.
        readonly property real wantH: (isTray
          ? trayMenuColumn.implicitHeight + (trayMenuHeader.visible ? trayMenuHeader.implicitHeight : 0)
          : memberMenuColumn.implicitHeight) + vInset
        property real shown: 1

        width: Math.round(Math.min(wantW, menuLayer.boundsW))
        height: Math.round(Math.min(wantH, Style.space(420), menuLayer.boundsH))
        // Under the tile, centered on it; above it when there is no room
        // below; always inside the bounds.
        x: Math.round(Math.max(menuLayer.boundsX,
          Math.min(root.menuAnchorX + root.menuAnchorW / 2 - width / 2,
                   menuLayer.boundsX + menuLayer.boundsW - width)))
        y: {
          var below = root.menuAnchorY + root.menuAnchorH + 4
          var above = root.menuAnchorY - height - 4
          var top = (below + height <= menuLayer.boundsY + menuLayer.boundsH) ? below : above
          return Math.round(Math.max(menuLayer.boundsY, Math.min(top, menuLayer.boundsY + menuLayer.boundsH - height)))
        }
        padding: Style.space(8)
        radius: Style.cornerRadius
        color: Commons.Color.popups.background
        borderSpec: menuBorder
        opacity: shown
        scale: 0.97 + 0.03 * shown
        transformOrigin: Item.Top

        NumberAnimation {
          id: menuFadeIn
          target: menuCard
          property: "shown"
          from: 0
          to: 1
          duration: Style.duration(180)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
        Connections {
          target: root
          function onMenuKindChanged() { if (root.menuKind !== "") menuFadeIn.restart() }
        }

        // Clicks on the menu stay on the menu.
        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.AllButtons
          hoverEnabled: true
        }

        Item {
          id: menuContent
          anchors.fill: parent
          anchors.topMargin: menuCard.contentTopInset
          anchors.rightMargin: menuCard.contentRightInset
          anchors.bottomMargin: menuCard.contentBottomInset
          anchors.leftMargin: menuCard.contentLeftInset
          LayoutMirroring.enabled: Commons.I18n.rightToLeft
          LayoutMirroring.childrenInherit: true

          // ---- Plugin tile menu
          Column {
            id: memberMenuColumn
            visible: root.menuKind === "member"
            width: parent.width
            spacing: 0
            CubbyMenuRow {
              width: memberMenuColumn.width
              text: Strings.text.moveBackToBar
              onTriggered: {
                var id = root.memberMenuId
                root.closeMenus()
                root.performSingleMove(id, false)
                // Choosing a button closes the menu and Cubby. The Undo
                // toast has a window of its own, so it still shows.
                root.close()
              }
            }
            CubbyMenuRow {
              width: memberMenuColumn.width
              text: Strings.text.manage
              onTriggered: {
                // Manage is a page inside Cubby: the menu closes and Cubby
                // stays open, showing it.
                root.closeMenus()
                root.panelMode = "manage"
              }
            }
          }

          // ---- App (tray) menu, the tray's own layout
          Column {
            id: trayMenuLayout
            visible: root.menuKind === "tray"
            anchors.fill: parent
            spacing: 0

            // Header of a drilled-into submenu: where we are, and the way back.
            Column {
              id: trayMenuHeader
              visible: root.submenuDepth > 0
              width: trayMenuLayout.width
              spacing: 0
              CubbyMenuRow {
                width: trayMenuHeader.width
                text: root.currentTitle
                onTriggered: {
                  if (root.menuLevelSettling) return
                  trayMenuFlick.contentY = 0
                  root.leaveSubmenu()
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: parent.left
                  width: Style.space(22)
                  horizontalAlignment: Text.AlignHCenter
                  textFormat: Text.PlainText
                  text: Commons.I18n.rightToLeft ? "\u203a" : "\u2039"
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }
              }
              CubbyMenuRow {
                width: trayMenuHeader.width
                separator: true
              }
            }

            Flickable {
              id: trayMenuFlick
              width: trayMenuLayout.width
              height: Math.max(0, menuContent.height - (trayMenuHeader.visible ? trayMenuHeader.implicitHeight : 0))
              contentWidth: width
              contentHeight: trayMenuColumn.implicitHeight
              clip: true
              boundsBehavior: Flickable.StopAtBounds
              flickableDirection: Flickable.VerticalFlick
              interactive: contentHeight > height

              WheelScroll {
                flickable: trayMenuFlick
                stepHeight: Style.space(30)
              }

              Column {
                id: trayMenuColumn
                width: trayMenuFlick.width
                spacing: 0
                Repeater {
                  model: root.currentChildren
                  delegate: Item {
                    id: menuRow
                    required property var modelData
                    required property int index
                    readonly property string rowText: String(modelData.text || "")
                    readonly property string activeTitle: root.activeTrayItem ? String(root.activeTrayItem.title || root.activeTrayItem.id || "") : ""
                    // Both only describe the root menu; in a submenu the first
                    // rows are real entries (same rule as Tray.qml).
                    readonly property bool atRoot: root.submenuDepth === 0
                    readonly property bool rootTitleEntry: atRoot && index === 0 && modelData.hasChildren && rowText.toLowerCase() === activeTitle.toLowerCase()
                    readonly property bool leadingSeparator: atRoot && modelData.isSeparator && index <= 1
                    readonly property bool hiddenRow: rootTitleEntry || leadingSeparator
                    visible: !hiddenRow
                    width: trayMenuColumn.width
                    height: hiddenRow ? 0 : appRow.implicitHeight
                    CubbyMenuRow {
                      id: appRow
                      width: parent.width
                      visible: !menuRow.hiddenRow
                      separator: menuRow.modelData.isSeparator
                      rowEnabled: menuRow.modelData.enabled
                      text: menuRow.rowText
                      showCheck: menuRow.modelData.buttonType !== QsMenuButtonType.None
                      checked: menuRow.modelData.checkState === Qt.Checked
                      iconSource: String(menuRow.modelData.icon || "")
                      submenu: menuRow.modelData.hasChildren
                      onTriggered: {
                        if (root.menuLevelSettling) return
                        if (menuRow.modelData.hasChildren) {
                          // Reset scroll BEFORE swapping the model: the swap
                          // destroys this delegate and ids stop resolving.
                          trayMenuFlick.contentY = 0
                          var entry = menuRow.modelData
                          var title = menuRow.rowText
                          var opener = submenuOpenerComponent.createObject(root, { menu: entry })
                          if (!opener) return
                          var stack = root.submenuStack.slice()
                          stack.push({ opener: opener, title: title })
                          root.submenuStack = stack
                          root.menuLevelSettling = true
                          menuLevelSettleTimer.restart()
                        } else {
                          // Run the app's action, hide the menu, and close
                          // Cubby as a left click on an app does, so the
                          // app's window is not left under the overlay.
                          menuRow.modelData.triggered()
                          root.closeMenus()
                          root.close()
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  // New-icon notice (Clara's LEIAME rules 11-13), a small window of its own
  // so it can appear even while the main grid panel is closed. Anchored on
  // the arrow, per rule 11 ("ancorado na seta"). The ring (item 13) is on
  // the real bar icon via noticeRing below, found through tileForAnywhere
  // since that icon belongs to its own widget, outside sectionArea.
  PanelWindow {
    id: notice
    readonly property bool open: root.noticeId !== "" && !root.dying
    readonly property var barWindow: arrow.QsWindow.window
    readonly property string barPos: root.bar ? String(root.bar.position || "top") : "top"
    readonly property real barThickness: root.bar ? root.bar.barSize : Style.bar.sizeHorizontal
    readonly property real screenW: screen ? screen.width : 0
    readonly property real screenH: screen ? screen.height : 0
    readonly property int noticeW: 300
    readonly property real noticeH: noticeCol.implicitHeight + 28

    // 0.3.4 fix (item 13): the real bar item for the new icon, found by
    // walking the bar's own shared window (any section), not just
    // sectionArea. Re-looked-up whenever noticeId changes; null (no ring)
    // when that widget has no ModuleSlot to find, e.g. a delayed load.
    readonly property var noticeTargetSlot: root.noticeId ? root.tileForAnywhere(root.noticeId) : null
    readonly property var noticeTargetItem: noticeTargetSlot ? noticeTargetSlot.activeItem : null

    TransformWatcher { id: noticeWatcher; a: notice.barWindow ? notice.barWindow.contentItem : null; b: arrow }
    TransformWatcher { id: ringWatcher; a: notice.barWindow ? notice.barWindow.contentItem : null; b: notice.noticeTargetItem }
    readonly property point arrowPos: {
      noticeWatcher.transform
      if (!notice.barWindow || !notice.barWindow.contentItem) return Qt.point(0, 0)
      return arrow.mapToItem(notice.barWindow.contentItem, 0, 0)
    }
    // LEIAME rule 11: 12px below the arrow, right edge 4px past the arrow's
    // right edge.
    readonly property point origin: {
      var x = arrowPos.x + arrow.width + 4 - noticeW
      var y = barPos === "bottom" ? (arrowPos.y - 12 - noticeH) : (arrowPos.y + arrow.height + 12)
      x = Math.max(4, Math.min(x, screenW - noticeW - 4))
      return Qt.point(Math.round(x), Math.round(y))
    }

    screen: barWindow ? barWindow.screen : null
    visible: open
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-keyboard-panel"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    mask: Region { item: notice.open ? noticeOutside : null }

    Item {
      id: noticeOutside
      anchors.fill: parent
      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: root.dismissNotice()
      }
      Keys.onEscapePressed: root.dismissNotice()
      focus: notice.open
    }

    // 0.3.4 fix (item 13): ring around the real bar icon, not a copy.
    Rectangle {
      id: noticeRing
      visible: notice.open && !!notice.noticeTargetItem
      readonly property point targetPos: {
        ringWatcher.transform
        if (!notice.noticeTargetItem || !notice.barWindow || !notice.barWindow.contentItem) return Qt.point(0, 0)
        return notice.noticeTargetItem.mapToItem(notice.barWindow.contentItem, 0, 0)
      }
      x: targetPos.x - 4
      y: targetPos.y - 4
      width: (notice.noticeTargetItem ? notice.noticeTargetItem.width : 0) + 8
      height: (notice.noticeTargetItem ? notice.noticeTargetItem.height : 0) + 8
      radius: 6
      color: "transparent"
      border.width: 1.5
      border.color: root.accentColor
    }

    Rectangle {
      id: noticeCard
      visible: notice.open
      x: notice.origin.x
      y: notice.origin.y
      width: notice.noticeW
      height: notice.noticeH
      radius: 12
      color: Commons.Color.popups.background
      border.width: 1
      border.color: Commons.Color.popups.border
      MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

      // The caret, centered on the arrow.
      Canvas {
        width: 12
        height: 6
        x: Math.max(8, Math.min(noticeCard.width - 20, arrow.mapToItem(card.barWindow ? card.barWindow.contentItem : notice.contentItem, arrow.width / 2, 0).x - noticeCard.x - 6))
        y: notice.barPos === "bottom" ? noticeCard.height : -6
        rotation: notice.barPos === "bottom" ? 180 : 0
        onPaint: {
          var ctx = getContext("2d")
          ctx.clearRect(0, 0, width, height)
          ctx.fillStyle = Commons.Color.popups.background
          ctx.beginPath()
          ctx.moveTo(0, 0); ctx.lineTo(width, 0); ctx.lineTo(width / 2, height); ctx.closePath()
          ctx.fill()
        }
      }

      Column {
        id: noticeCol
        x: 14
        y: 14
        width: noticeCard.width - 28
        spacing: 10

        Row {
          width: parent.width
          Row {
            spacing: 8
            width: parent.width - 20
            Rectangle {
              width: 28
              height: 28
              radius: 8
              color: root.surfaceColor
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.noticeId ? root.glyphForAnywhere(root.noticeId) : ""
                color: (root.noticeId && root.iconColorFor(root.noticeId)) || root.foreground
                font.family: root.fontFamily
                font.pixelSize: 15
              }
              // 0.3.4 fix (achado na caixa, item 13): o anel morava aqui,
              // em volta da cópia do ícone dentro do aviso, não no ícone
              // real da barra. Agora ele é desenhado em volta do
              // ModuleSlot real (noticeRing, logo abaixo de noticeCard),
              // achado via tileForAnywhere -- a mesma janela da barra
              // (card.barWindow) contém todo widget, de qualquer seção.
            }
            Text {
              textFormat: Text.PlainText
              text: root.noticeId ? Strings.fmt(Strings.text.newIconTitle, [root.friendlyName(root.noticeId)]) : ""
              color: root.foreground
              font.family: root.panelTextFontFamily
              font.pixelSize: 14
              font.bold: true
              anchors.verticalCenter: parent.verticalCenter
              elide: Text.ElideRight
              width: parent.width - 36
            }
          }
          Text {
            textFormat: Text.PlainText
            text: "\uf00d"
            color: root.dimColor
            font.family: root.fontFamily
            font.pixelSize: 12
            MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: root.dismissNotice() }
          }
        }

        Rectangle {
          width: parent.width
          height: 30
          radius: 8
          color: root.accentColor
          Row {
            anchors.centerIn: parent
            spacing: 6
            Text { text: "\uf0b2"; color: Commons.Color.background; font.family: root.fontFamily; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
            Text { text: Strings.text.moveToCubby; color: Commons.Color.background; font.family: root.panelTextFontFamily; font.pixelSize: 13; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
          }
          MouseArea { anchors.fill: parent; onClicked: root.decideNotice(true) }
        }
        Rectangle {
          width: parent.width
          height: 30
          radius: 8
          color: root.surfaceColor
          border.width: 1
          border.color: Commons.Color.popups.border
          Text {
            anchors.centerIn: parent
            text: Strings.text.keepOnBar
            color: root.foreground
            font.family: root.panelTextFontFamily
            font.pixelSize: 13
          }
          MouseArea { anchors.fill: parent; onClicked: root.dismissNotice() }
        }
      }
    }
  }

  // 0.3.4 fix (achado na caixa, item 10): a faixa de Desfazer de 8s virou
  // uma janela própria, ancorada na seta, igual ao aviso acima -- assim
  // ela aparece com ou sem o painel principal aberto (ex.: depois do
  // "Mover para o Cubby" do aviso de ícone novo, quando o painel está
  // fechado).
  PanelWindow {
    id: undoWindow
    readonly property bool open: root.toastVisible && !root.dying
    readonly property var barWindow: arrow.QsWindow.window
    readonly property string barPos: root.bar ? String(root.bar.position || "top") : "top"
    readonly property real screenW: screen ? screen.width : 0
    readonly property real screenH: screen ? screen.height : 0
    // 0.3.5 fix (prova da caixa, "pontos menores" do brief, mesmo achado
    // que o rodapé da grade da Clara 02-gerenciar-D/03-primeira-vez-D):
    // com o painel principal aberto, a faixa de Desfazer ancorava direto
    // na seta -- exatamente onde o painel TAMBÉM ancora -- então as duas
    // janelas se sobrepunham perto do topo em vez de a faixa aparecer
    // embaixo do painel. Com o painel aberto, a faixa acompanha a largura
    // e a posição dele (embaixo da borda inferior); só quando o painel
    // está FECHADO (ex.: depois do "Mover" clicado direto no aviso de
    // ícone novo) é que ela volta a ancorar na seta, como antes.
    readonly property int undoW: card.open ? Math.round(card.cardW) : root.panelWidth
    readonly property real undoH: undoToast.height + 12

    TransformWatcher { id: undoWatcher; a: undoWindow.barWindow ? undoWindow.barWindow.contentItem : null; b: arrow }
    readonly property point arrowPos: {
      undoWatcher.transform
      if (!undoWindow.barWindow || !undoWindow.barWindow.contentItem) return Qt.point(0, 0)
      return arrow.mapToItem(undoWindow.barWindow.contentItem, 0, 0)
    }
    readonly property point origin: {
      if (card.open) {
        var cx = card.cardOrigin.x
        var cy = barPos === "bottom" ? (card.cardOrigin.y - undoH - 6) : (card.cardOrigin.y + card.cardH + 6)
        cx = Math.max(4, Math.min(cx, screenW - undoW - 4))
        return Qt.point(Math.round(cx), Math.round(cy))
      }
      var x = arrowPos.x + arrow.width + 4 - undoW
      var y = barPos === "bottom" ? (arrowPos.y - 6 - undoH) : (arrowPos.y + arrow.height + 6)
      x = Math.max(4, Math.min(x, screenW - undoW - 4))
      return Qt.point(Math.round(x), Math.round(y))
    }

    screen: barWindow ? barWindow.screen : null
    visible: open
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-keyboard-panel"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    mask: Region { item: undoWindow.open ? undoCard : null }

    Rectangle {
      id: undoCard
      visible: undoWindow.open
      x: undoWindow.origin.x
      y: undoWindow.origin.y
      width: undoWindow.undoW
      height: undoWindow.undoH
      color: "transparent"

      CubbyToast {
        id: undoToast
        width: undoCard.width
        visible: root.toastVisible
        text: root.toastText
        undoText: root.toastActionText || Strings.text.undo
        okColor: root.okColor
        accentColor: root.accentColor
        surfaceColor: root.surfaceColor
        foreground: root.foreground
        fontFamily: root.fontFamily
        textFontFamily: root.panelTextFontFamily
        onUndo: root.runUndo()
      }
    }
  }

  function resetTrayMenu() {
    menuLevelSettling = false
    menuLevelSettleTimer.stop()
    if (trayMenuFlick) trayMenuFlick.contentY = 0
    var openers = submenuStack
    submenuStack = []
    if (dying) return
    for (var i = openers.length - 1; i >= 0; i--) {
      try { if (openers[i] && openers[i].opener) openers[i].opener.destroy() } catch (e) {}
    }
  }

  // Drops the app menu's handles a moment after the menu was hidden (see
  // closeMenus). openTrayMenu stops it, so it never resets a menu that was
  // opened in the meantime.
  Timer {
    id: trayMenuResetTimer
    interval: 300
    onTriggered: {
      if (root.dying || root.menuKind === "tray") return
      root.resetTrayMenu()
      root.activeTrayItem = null
      root.activeTrayAnchor = null
    }
  }

  // An app that vanishes from the tray, or a plugin that leaves Cubby, while
  // its menu is open: close the menu instead of showing a dead one.
  // Called from the existing onTrayItemsChanged / onMemberIdsChanged: when the
  // app or plugin a menu belongs to is gone, close the menu.
  function checkMenuTargets() {
    if (root.menuKind === "tray" && root.activeTrayItem) {
      var list = root.trayItems
      var found = false
      for (var i = 0; list && i < list.length; i++) if (list[i] === root.activeTrayItem) found = true
      if (!found) root.closeMenus()
    } else if (root.menuKind === "member") {
      var ids = root.memberIds
      var has = false
      for (var j = 0; ids && j < ids.length; j++) if (ids[j] === root.memberMenuId) has = true
      if (!has) root.closeMenus()
    }
  }

  // 0.3.4 fix (achado na caixa, item 15): a primeira abertura do menu de
  // um item da bandeja (trcc) vinha vazia -- o menu aparecia no mesmo tick
  // em que activeTrayItem mudava, antes do QsMenuOpener (busca assíncrona
  // via DBusMenu) terminar de popular children. Agora espera children > 0
  // (até ~400ms) antes de mostrar; se não vier nesse tempo, mostra do
  // mesmo jeito (igual ao comportamento antigo, nunca pior).
  property int _trayMenuWaitTries: 0
  // Same order as omarchy.tray's openTrayMenu in Tray.qml: the app's own
  // context menu when it has no D-Bus menu, item.display() when the app
  // draws one, otherwise the D-Bus menu rows (same rows and style as the
  // tray's own menu), hung from the tile.
  //
  // The first two paths show a window of their own, so Cubby closes first
  // and the app's menu opens after, never under or beside Cubby's overlay.
  function openTrayMenu(item, anchor) {
    if (dying || !item) return
    root.closeMenus()
    if (!item.hasMenu) {
      var sid = String(item.id || "")
      if (!sid) return
      root.close()
      Qt.callLater(function() {
        if (!root.dying) root.runScript(["omarchy-tray-context-menu", sid], function() {})
      })
      return
    }
    if (!item.menu) {
      root.close()
      Qt.callLater(function() {
        if (root.dying) return
        try {
          var win = arrow.QsWindow.window
          var point = win.contentItem.mapFromItem(arrow, arrow.width / 2, arrow.height)
          item.display(win, point.x, point.y)
        } catch (e) {}
      })
      return
    }
    trayMenuResetTimer.stop()
    resetTrayMenu()
    activeTrayItem = item
    activeTrayAnchor = anchor || arrow
    root.noteMenuAnchor(anchor)
    root._trayMenuWaitTries = 0
    root._tryShowTrayMenu()
  }
  function _tryShowTrayMenu() {
    if (root.dying || !root.activeTrayItem || root.menuKind !== "") return
    var kids = trayMenuOpener.children
    if ((kids && kids.length > 0) || root._trayMenuWaitTries >= 8) {
      root.menuKind = "tray"
      return
    }
    root._trayMenuWaitTries += 1
    trayMenuRetryTimer.restart()
  }

  Timer {
    id: trayMenuRetryTimer
    interval: 50
    onTriggered: root._tryShowTrayMenu()
  }

  function activateTray(item) {
    if (dying || !item) return
    close()
    Qt.callLater(function() {
      if (root.dying) return
      try { item.activate() } catch (e) {}
    })
  }

  // One row of the menus, in the exact layout and style of the rows in the
  // Omarchy tray menu (plugins/bar/widgets/Tray.qml): 30 px rows, hover
  // fill from Style.hoverFillFor, check column, icon, label in the bar font,
  // submenu chevron, separator lines at 45% of the popup border.
  component CubbyMenuRow: Item {
    id: row
    property string text: ""
    property bool separator: false
    property bool rowEnabled: true
    property bool showCheck: false
    property bool checked: false
    property string iconSource: ""
    property bool submenu: false
    signal triggered()

    implicitHeight: separator ? Style.space(11) : Style.space(30)
    opacity: rowEnabled ? 1.0 : 0.45

    Rectangle {
      visible: row.separator
      anchors.left: parent.left
      anchors.leftMargin: Style.space(10)
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      height: 1
      color: Commons.Color.popups.border
      opacity: 0.45
    }
    Rectangle {
      visible: !row.separator
      anchors.fill: parent
      radius: Math.max(2, Style.cornerRadius)
      color: rowMouse.containsMouse && row.rowEnabled ? Style.hoverFillFor(root.foreground, root.foreground) : "transparent"
    }
    Text {
      visible: !row.separator && row.showCheck
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      width: Style.space(22)
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: row.checked ? "\uf00c" : ""
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
    Image {
      id: rowIcon
      visible: !row.separator && row.iconSource !== ""
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      anchors.leftMargin: Style.space(24)
      width: Style.space(16)
      height: Style.space(16)
      fillMode: Image.PreserveAspectFit
      sourceSize.width: width * Screen.devicePixelRatio
      sourceSize.height: height * Screen.devicePixelRatio
      source: row.iconSource
    }
    Text {
      visible: !row.separator
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      anchors.leftMargin: rowIcon.visible ? Style.space(46) : Style.space(28)
      anchors.right: rowChevron.left
      anchors.rightMargin: Style.space(8)
      textFormat: Text.PlainText
      text: row.text
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
    }
    Text {
      id: rowChevron
      visible: !row.separator && row.submenu
      anchors.verticalCenter: parent.verticalCenter
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      textFormat: Text.PlainText
      text: Commons.I18n.rightToLeft ? "\u2039" : "\u203a"
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }
    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: !row.separator && row.rowEnabled
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: row.triggered()
    }
  }
}
