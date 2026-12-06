.pragma library

// User-facing copy, one place, for Bruno to review. Keys stay in English.
// Language is picked once, at load time, from the environment the shell
// itself runs in (LC_ALL / LC_MESSAGES / LANG), falling back to Qt.locale()
// -- never from Omarchy's own Commons.I18n / ~/.config/omarchy/language, so
// this file stays self-contained (0.3.3 decision, see RELATORIO.md).
function pickLanguage() {
  function fromEnv(name) {
    try {
      return String(Quickshell.env(name) || "")
    } catch (e) { return "" }
  }
  var candidates = [fromEnv("LC_ALL"), fromEnv("LC_MESSAGES"), fromEnv("LANG")]
  for (var i = 0; i < candidates.length; i++) {
    var v = candidates[i]
    if (v && /^pt([_.-]|$)/i.test(v)) return "pt"
    if (v && /^en([_.-]|$)/i.test(v)) return "en"
  }
  try {
    var name = String(Qt.locale().name || "")
    if (/^pt/i.test(name)) return "pt"
  } catch (e2) {}
  return "en"
}

// {0}, {1}... substitution, so one template serves both languages without
// caring which order a translation needs its values in.
function fmt(template, args) {
  var s = String(template || "")
  for (var i = 0; i < args.length; i++) {
    s = s.split("{" + i + "}").join(String(args[i]))
  }
  return s
}

// ------------------------------------------------------------------
// Texto do botão "Pular por enquanto" da tela de primeira vez / "Trazer
// ícones": ÚNICO ponto para trocar o botão (NOT_NOW_PT / NOT_NOW_EN). A frase
// pequena embaixo é própria (notNowHint em cada idioma), não repete o botão.
// Texto final revisado pelo Bruno (05/12/2026).
// ------------------------------------------------------------------
var NOT_NOW_PT = "Pular por enquanto"
var NOT_NOW_EN = "Skip for now"

var en = {
  cubby: "Cubby",
  manage: "Manage",
  manageTitle: "Manage Cubby",
  manageSubtitle: "Drag or switch",
  back: "Back",
  onBar: "On your bar",
  inCubby: "In Cubby",
  barSeg: "Bar",
  cubbySeg: "Cubby",
  appsSection: "Apps",
  changesApply: "Changes apply right away",
  bringMore: "Bring more from my bar",
  undo: "Undo",

  emptyTitle: "Cubby is empty",
  emptyBody: "Keep the icons you rarely use in here, one click away, so your bar stays clean.",
  emptyButton: "Bring icons from my bar",
  emptyHint: "or drag any bar icon onto the Cubby arrow",

  tooltipOpen: "Open {0} \u00b7 right-click for options",
  moveBackToBar: "Move back to bar",

  bringScreenTitle: "Bring icons from my bar",
  firstRunTitle: "Tidy up your bar",
  firstRunBody: "Cubby moves the icons you pick into one arrow on your bar. Nothing leaves your bar until you click Move, and nothing is uninstalled.",
  foundIcons: "We found {0} icons on your bar",
  selectAll: "Select all",
  moveButton: "Move {0} icons to Cubby",
  notNow: NOT_NOW_EN,
  notNowHint: "Your bar stays as it is.",
  cancel: "Cancel",
  noIconsToBring: "Everything is already in Cubby",

  movedToCubby: "{0} moved to Cubby",
  movedToBar: "{0} moved to your bar",
  importedToast: "{0} icons moved to Cubby",
  moveFailed: "Couldn't move: {0}",
  partialMoved: "Only {0} of {1} icons moved: {2}",
  undoFailed: "Couldn't undo: {0}",
  undoPartial: "Only {0} of {1} steps undone: {2}",

  newIconTitle: "New icon: {0}",
  moveToCubby: "Move to Cubby",
  keepOnBar: "Keep on bar",
  cannotOpenPanel: "Cubby can't open this panel. Keep it on the bar?",

  cannotSave: "Could not save",
  ok: "OK",
  busy: "Working\u2026"
}

var pt = {
  cubby: "Cubby",
  manage: "Gerenciar",
  manageTitle: "Gerenciar o Cubby",
  manageSubtitle: "Arraste ou alterne",
  back: "Voltar",
  onBar: "Na sua barra",
  inCubby: "No Cubby",
  barSeg: "Barra",
  cubbySeg: "Cubby",
  appsSection: "Programas",
  changesApply: "As mudan\u00e7as valem na hora",
  bringMore: "Trazer mais da barra",
  undo: "Desfazer",

  emptyTitle: "O Cubby est\u00e1 vazio",
  emptyBody: "Guarde aqui os \u00edcones que voc\u00ea quase n\u00e3o usa, a um clique, para a barra ficar limpa.",
  emptyButton: "Trazer \u00edcones da barra",
  emptyHint: "ou arraste um \u00edcone da barra para a seta do Cubby",

  tooltipOpen: "Abrir {0} \u00b7 clique direito para op\u00e7\u00f5es",
  moveBackToBar: "Devolver para a barra",

  bringScreenTitle: "Trazer \u00edcones da barra",
  firstRunTitle: "Organize sua barra",
  firstRunBody: "O Cubby move os \u00edcones que voc\u00ea escolher para uma seta s\u00f3 na barra. Nada sai da sua barra at\u00e9 voc\u00ea clicar em Mover, e nada \u00e9 desinstalado.",
  foundIcons: "Encontramos {0} \u00edcones na sua barra",
  selectAll: "Selecionar tudo",
  moveButton: "Mover {0} \u00edcones para o Cubby",
  notNow: NOT_NOW_PT,
  notNowHint: "Sua barra continua como est\u00e1.",
  cancel: "Cancelar",
  noIconsToBring: "Tudo j\u00e1 est\u00e1 no Cubby",

  movedToCubby: "{0} foi para o Cubby",
  movedToBar: "{0} voltou para a barra",
  importedToast: "{0} \u00edcones foram para o Cubby",
  moveFailed: "N\u00e3o deu para mover: {0}",
  partialMoved: "S\u00f3 {0} de {1} \u00edcones foram: {2}",
  undoFailed: "N\u00e3o deu para desfazer: {0}",
  undoPartial: "S\u00f3 {0} de {1} passos foram desfeitos: {2}",

  newIconTitle: "Novo \u00edcone: {0}",
  moveToCubby: "Mover para o Cubby",
  keepOnBar: "Deixar na barra",
  cannotOpenPanel: "A Cubby n\u00e3o conseguiu abrir este painel. Deixar na barra?",

  cannotSave: "N\u00e3o deu para salvar",
  ok: "OK",
  busy: "Trabalhando\u2026"
}

var language = pickLanguage()
var text = language === "pt" ? pt : en
