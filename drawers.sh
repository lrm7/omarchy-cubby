#!/bin/bash
# Cubby drawers.sh -- moves icons held in ANOTHER bar drawer (Pocket, Bar
# Folder, or any drawer that keeps its list inside its own bar item, in the
# same format) into Cubby, and reverses exactly that move. Nothing here knows
# a plugin id: a drawer is recognised by the shape of its item in bar.layout --
#   - "members": a string of comma-separated ids that stay on the bar, only
#     hidden (the Pocket way);
#   - "widgets": a list of ids (or {"id": ..., settings} objects) that left the
#     bar and live inside the drawer (the Bar Folder way; the settings of a
#     plain id live in "widgetSettings").
#
# Usage:
#   drawers.sh import '<json>' [journal]
#       json = [{"id": "...", "drawer": "...", "kind": "pocket"|"folder"}, ...]
#       Writes a small journal (only what this import changed) to <journal>.
#   drawers.sh undo <journal>
#       Reverses only what that import changed, against the CURRENT config.
#       Every other key is left alone. If something the import touched has
#       been changed since, nothing is written: exit status 3 and a message
#       on stderr.
#
# shell.json is written in one go through Omarchy's official helper
# (omarchy-shell-config: new file next to it + rename, then reload the bar),
# so the change either lands whole or not at all.
set -eo pipefail

cmd="${1:-}"
arg="${2:-}"
journal="${3:-}"

helper="$(command -v omarchy-shell-config 2>/dev/null || true)"
[[ -z $helper && -n ${OMARCHY_PATH:-} && -f $OMARCHY_PATH/bin/omarchy-shell-config ]] && helper="$OMARCHY_PATH/bin/omarchy-shell-config"
[[ -z $helper && -f /usr/share/omarchy/bin/omarchy-shell-config ]] && helper=/usr/share/omarchy/bin/omarchy-shell-config
[[ -n $helper ]] || { echo "cubby: omarchy-shell-config not found" >&2; exit 1; }
# shellcheck disable=SC1090
source "$helper"

# jq helpers shared by import, the journal and undo.
DEFS='
  def secs: ["left", "centerBegin", "center", "centerEnd", "right"];
  def wid: if type == "object" then (.id // "") else . end;
  def trim: gsub("^\\s+|\\s+$"; "");
  def members_list: if type == "string" then (split(",") | map(trim) | map(select(. != ""))) else [] end;
  # Insert $item into $list right after the element whose id is $prev; if that
  # neighbour is gone, at $idx (clamped to the end).
  def put($list; $item; $prev; $idx):
    ([range(0; ($list | length)) | select(($list[.] | wid) == $prev)] | first) as $p
    | (if $prev != null and $p != null then $p + 1 else ([$idx, ($list | length)] | min) end) as $at
    | $list[0:$at] + [$item] + $list[$at:];
  def entries_of($id): [secs[] as $s | (.bar.layout[$s] // [])[] | select(.id == $id)];
'

# The import itself (needs $m).
IMPORT='
  def apply:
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
               .members = (.members | split(",") | map(trim)
                 | map(select(. != "" and ((. as $i | $ids | index($i)) == null))) | join(","))
             else . end)
            | (if (.widgets | type) == "array" then
                 .widgets = (.widgets | map(select((wid as $i | $ids | index($i)) == null)))
               else . end)
            | (if (.widgetSettings | type) == "object" then
                 .widgetSettings = (.widgetSettings | with_entries(select((.key as $k | $ids | index($k)) == null)))
               else . end)
          end)));
'

# What an import changed, read off the config before and after it: the bar
# entries lifted into the tray, the entries appended to the tray, and, per
# drawer, what was taken out of its list (with the list before and after).
JOURNAL='
  def journal:
    . as $before
    | apply as $after
    | ($m | map(.id)) as $ids
    | ($m | map(.drawer)) as $drawers
    | {
        v: 1,
        trayExisted: (($before.bar.layout | has("tray"))),
        bar: [
          $m[] | select(.kind == "pocket") | .id as $id
          | ([secs[] as $s | ($before.bar.layout[$s] // []) | to_entries[]
              | select(.value.id == $id)
              | {section: $s, index: .key, entry: .value,
                 prev: (if .key > 0 then (($before.bar.layout[$s][.key - 1]) | wid) else null end)}] | first) as $loc
          | select($loc != null)
          | $loc + {id: $id}
        ],
        trayAdded: (($after.bar.layout.tray // []) as $t
                    | (($before.bar.layout.tray // []) | length) as $n | $t[$n:]),
        drawers: ([
          secs[] as $s | ($before.bar.layout[$s] // [])[]
          | select(.id as $i | ($drawers | index($i)) != null)
          | . as $d
          | ($after | entries_of($d.id) | first) as $a
          | ($d.members | members_list) as $ml
          | (if ($d.widgets | type) == "array" then $d.widgets else [] end) as $wl
          | {
              id: $d.id,
              membersBefore: $d.members,
              membersAfter: $a.members,
              removedMembers: ($ml | to_entries | map(select(.value as $v | ($ids | index($v)) != null)
                | {id: .value, index: .key, prev: (if .key > 0 then $ml[.key - 1] else null end)})),
              widgetsBefore: $d.widgets,
              widgetsAfter: $a.widgets,
              removedWidgets: ($wl | to_entries | map(select((.value | wid) as $v | ($ids | index($v)) != null)
                | {item: .value, index: .key, prev: (if .key > 0 then ($wl[.key - 1] | wid) else null end)})),
              settingsRemoved: (if ($d.widgetSettings | type) == "object"
                                then ($d.widgetSettings | with_entries(select(.key as $k | ($ids | index($k)) != null)))
                                else {} end)
            }
          | select((.removedMembers | length) > 0 or (.removedWidgets | length) > 0 or (.settingsRemoved | length) > 0)
        ] | unique_by(.id))
      };
'

# Undo: reverse only what the journal ($j[0]) says was changed.
UNDO='
  def last_index($arr; $x): [range(0; ($arr | length)) | select($arr[.] == $x)] | last;
  # Take the entries the import appended back out of the tray (last match each).
  def untray($c):
    reduce $j[0].trayAdded[] as $e ({t: ($c.bar.layout.tray // []), bad: []};
      last_index(.t; $e) as $i
      | if $i == null then .bad += ["tray entry changed or gone: " + ($e.id | tostring)]
        else .t |= (.[0:$i] + .[$i + 1:]) end);
  def conflicts:
    . as $c
    | untray($c).bad
    + [ $j[0].bar[] | select(. as $r | ($c | entries_of($r.id) | length) > 0)
        | "already back on the bar: " + .id ]
    + [ $j[0].drawers[] | . as $r
        | ($c | entries_of($r.id) | first) as $d
        | if $d == null then "drawer gone: " + $r.id
          else
            ( (if ($r.removedMembers | length) > 0 and (($d.members | type) != "string")
               then ["drawer list changed: " + $r.id] else [] end)
            + (if ($r.removedWidgets | length) > 0 and (($d.widgets | type) != "array")
               then ["drawer list changed: " + $r.id] else [] end)
            + [ $r.removedMembers[] | select(.id as $i | (($d.members | members_list) | index($i)) != null)
                | "icon is in the drawer again: " + .id ]
            + [ $r.removedWidgets[] | select((.item | wid) as $i | (($d.widgets // []) | map(wid) | index($i)) != null)
                | "icon is in the drawer again: " + (.item | wid) ]
            + [ ($r.settingsRemoved | keys)[] | select(. as $k | (($d.widgetSettings | type) == "object") and ($d.widgetSettings | has($k)))
                | "settings are back: " + . ]
            )[]
          end ];
  def undo:
    . as $c
    | untray($c).t as $t
    | .bar.layout.tray = $t
    | (if ($t | length) == 0 and ($j[0].trayExisted | not) then del(.bar.layout.tray) else . end)
    | reduce ($j[0].bar | sort_by(.index))[] as $r (.;
        .bar.layout[$r.section] = put((.bar.layout[$r.section] // []); $r.entry; $r.prev; $r.index))
    | reduce $j[0].drawers[] as $r (.;
        reduce secs[] as $s (.; .bar.layout[$s] = ((.bar.layout[$s] // []) | map(
          if .id != $r.id then .
          else
            (if ($r.removedMembers | length) > 0 then
               .members = (if .members == $r.membersAfter then $r.membersBefore
                           else (reduce ($r.removedMembers | sort_by(.index))[] as $x ((.members | members_list);
                                   put(.; $x.id; $x.prev; $x.index)) | join(","))
                           end)
             else . end)
            | (if ($r.removedWidgets | length) > 0 then
                 .widgets = (if .widgets == $r.widgetsAfter then $r.widgetsBefore
                             else (reduce ($r.removedWidgets | sort_by(.index))[] as $x (.widgets;
                                     put(.; $x.item; $x.prev; $x.index)))
                             end)
               else . end)
            | (if ($r.settingsRemoved | length) > 0 then .widgetSettings = ((.widgetSettings // {}) + $r.settingsRemoved) else . end)
          end))));
'

case "$cmd" in
  import)
    [[ -n $arg ]] || fail "import needs the list"
    jq -e 'type == "array"' <<<"$arg" >/dev/null || fail "invalid list"
    if [[ -n $journal ]]; then
      mkdir -p "$(dirname "$journal")"
      # Journals are only useful for the few seconds the Undo toast is up.
      find "$(dirname "$journal")" -maxdepth 1 -name 'drawer-*.json' -mtime +1 -delete 2>/dev/null || true
      jq -S -c -e --argjson m "$arg" "$DEFS $IMPORT $JOURNAL journal" "$(source_file)" >"$journal.tmp" \
        || { rm -f "$journal.tmp"; fail "could not prepare the undo journal"; }
      mv "$journal.tmp" "$journal"
    fi
    commit "$DEFS $IMPORT apply" --argjson m "$arg"
    echo ok
    ;;
  undo)
    [[ -f $arg ]] || fail "undo journal not found: $arg"
    jq -e 'type == "object" and .v == 1' "$arg" >/dev/null || fail "invalid undo journal: $arg"
    reasons="$(jq -r --slurpfile j "$arg" "$DEFS $UNDO conflicts | join(\"; \")" "$(source_file)")" \
      || fail "could not read the shell config"
    if [[ -n $reasons ]]; then
      echo "cubby: undo refused, the bar changed since the move ($reasons)" >&2
      exit 3
    fi
    commit "$DEFS $UNDO undo" --slurpfile j "$arg"
    rm -f "$arg"
    echo ok
    ;;
  *)
    echo "usage: drawers.sh import <json> [journal] | undo <journal>" >&2
    exit 2
    ;;
esac
