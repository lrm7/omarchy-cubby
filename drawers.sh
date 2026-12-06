#!/bin/bash
# Cubby 0.3.7 -- traz para o Cubby ícones guardados em OUTRA gaveta da barra
# (Pocket, Bar Folder e qualquer outra que guarde a lista no próprio item da
# barra, no mesmo formato). Nada aqui conhece um id de plugin: a gaveta é
# reconhecida pelo formato do seu item em bar.layout --
#   - "members": texto com ids separados por vírgula, ids que continuam na
#     barra, só escondidos (o jeito do Pocket);
#   - "widgets": lista de ids (ou objetos {"id": ..., ajustes}) que saíram da
#     barra e moram dentro da gaveta (o jeito do Bar Folder; os ajustes de um
#     id simples ficam em "widgetSettings").
#
# Uso:
#   drawers.sh import '<json>'   json = [{"id": "...", "drawer": "...", "kind": "pocket"|"folder"}, ...]
#   drawers.sh restore <arquivo> devolve o shell.json salvo antes (Desfazer)
#
# Escreve o shell.json de uma vez só, pelo helper oficial do Omarchy
# (omarchy-shell-config: arquivo novo ao lado + rename, e recarrega a barra),
# então ou a troca entra inteira ou nada muda.
set -eo pipefail

cmd="${1:-}"
arg="${2:-}"

helper="$(command -v omarchy-shell-config 2>/dev/null || true)"
[[ -z $helper && -n ${OMARCHY_PATH:-} && -f $OMARCHY_PATH/bin/omarchy-shell-config ]] && helper="$OMARCHY_PATH/bin/omarchy-shell-config"
[[ -z $helper && -f /usr/share/omarchy/bin/omarchy-shell-config ]] && helper=/usr/share/omarchy/bin/omarchy-shell-config
[[ -n $helper ]] || { echo "cubby: omarchy-shell-config não encontrado" >&2; exit 1; }
# shellcheck disable=SC1090
source "$helper"

case "$cmd" in
  import)
    [[ -n $arg ]] || fail "import precisa da lista"
    jq -e 'type == "array"' <<<"$arg" >/dev/null || fail "lista inválida"
    commit '
      def secs: ["left", "centerBegin", "center", "centerEnd", "right"];
      def wid: if type == "object" then (.id // "") else . end;
      ($m | map(.id)) as $ids
      | ($m | map(.drawer)) as $drawers
      | reduce $m[] as $x (.;
          if $x.kind == "pocket" then
            ([secs[] as $s | (.bar.layout[$s] // [])[] | select(.id == $x.id)] | first) as $e
            | if $e == null then .
              else
                reduce secs[] as $s (.; .bar.layout[$s] = ((.bar.layout[$s] // []) | map(select(.id != $x.id))))
                | .bar.layout.tray = ((.bar.layout.tray // []) + [$e])
              end
          elif $x.kind == "folder" then
            ([secs[] as $s | (.bar.layout[$s] // [])[] | select(.id == $x.drawer)] | first) as $d
            | if $d == null then .
              else
                [($d.widgets // [])[] | select(wid == $x.id)
                  | if type == "object" then . else ({id: $x.id} + ((($d.widgetSettings // {})[$x.id]) // {})) end] as $entries
                | .bar.layout.tray = ((.bar.layout.tray // []) + $entries)
              end
          else . end)
      | reduce secs[] as $s (.; .bar.layout[$s] = ((.bar.layout[$s] // []) | map(
          . as $entry
          | if ($drawers | index($entry.id)) == null then .
            else
              (if (.members | type) == "string" then
                 .members = (.members | split(",") | map(gsub("^\\s+|\\s+$"; ""))
                   | map(select(. != "" and ((. as $i | $ids | index($i)) == null))) | join(","))
               else . end)
              | (if (.widgets | type) == "array" then
                   .widgets = (.widgets | map(select((wid as $i | $ids | index($i)) == null)))
                 else . end)
              | (if (.widgetSettings | type) == "object" then
                   .widgetSettings = (.widgetSettings | with_entries(select((.key as $k | $ids | index($k)) == null)))
                 else . end)
            end)))
    ' --argjson m "$arg"
    echo ok
    ;;
  restore)
    [[ -f $arg ]] || fail "cópia não encontrada: $arg"
    jq -e 'type == "object"' "$arg" >/dev/null || fail "cópia inválida: $arg"
    commit '$saved[0]' --slurpfile saved "$arg"
    echo ok
    ;;
  *)
    echo "uso: drawers.sh import <json> | restore <arquivo>" >&2
    exit 2
    ;;
esac
