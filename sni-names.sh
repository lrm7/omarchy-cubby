#!/bin/bash
# Cubby 0.3.7 -- nome legível para cada programa da bandeja (StatusNotifier).
# Imprime "<Id do item>\t<nome>" para cada programa cujo nome dá para achar.
# Nada aqui conhece um programa pelo nome: a pista vem do próprio processo
# que registrou o ícone e dos atalhos .desktop instalados, nesta ordem --
#   1. o processo do ícone (dono do nome no D-Bus) e a linha de comando dele:
#      "python3 -m trcc gui" -> "trcc"; ".../pacote/__main__.py" -> "pacote";
#      "/usr/bin/programa" -> "programa";
#   2. um atalho .desktop com esse nome de arquivo, com StartupWMClass igual,
#      ou cujo Exec rode o mesmo programa/módulo -> o Name dele (no idioma da
#      sessão quando houver Name[pt_BR]/Name[pt]);
#   3. sem atalho, o nome do pacote/programa do passo 1.
# Só lê: nada é escrito, nenhum programa é aberto.
set -u

command -v gdbus >/dev/null 2>&1 || exit 0

lang="${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}"
lang="${lang%%.*}"
lang_short="${lang%%_*}"

prop() { # <service> <path> <property>
  gdbus call --session --dest "$1" --object-path "$2" \
    --method org.freedesktop.DBus.Properties.Get org.kde.StatusNotifierItem "$3" 2>/dev/null |
    sed -n "s/^(<'\(.*\)'>,)$/\1/p"
}

app_dirs=()
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
IFS=: read -r -a data_dirs <<<"${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
for d in "$data_home" "${data_dirs[@]}"; do
  [[ -d $d/applications ]] && app_dirs+=("$d/applications")
done

interpreter_re='^(python[0-9.]*|pypy[0-9.]*|perl[0-9.]*|ruby[0-9.]*|node|nodejs|bun|deno|bash|sh|dash|zsh|java|gjs|lua[0-9.]*|electron[0-9]*|env)$'

# O programa que uma linha de comando roda, sem o interpretador: "-m pac.mod"
# -> pac; caminho de script -> nome dele (ou do pacote, se __main__/__init__).
program_key() {
  local -a argv=("$@")
  local i=0 base
  while ((i < ${#argv[@]})); do
    base="${argv[i]##*/}"
    if [[ $base =~ $interpreter_re ]]; then
      i=$((i + 1))
      while ((i < ${#argv[@]})) && [[ ${argv[i]} == -* ]]; do
        if [[ ${argv[i]} == -m ]]; then
          printf '%s\n' "${argv[i + 1]%%.*}"
          return
        fi
        [[ ${argv[i]} == -m* && ${#argv[i]} -gt 2 ]] && { local mod="${argv[i]#-m}"; printf '%s\n' "${mod%%.*}"; return; }
        i=$((i + 1))
      done
      continue
    fi
    local path="${argv[i]}" name
    name="${path##*/}"
    name="${name%.*}"
    if [[ $name == __main__ || $name == __init__ ]]; then
      name="${path%/*}"
      name="${name##*/}"
    fi
    printf '%s\n' "$name"
    return
  done
}

# Uma passada só por todos os .desktop (um único awk, não importa quantos
# forem): "<nome do arquivo> <StartupWMClass> <Exec> <Name no idioma da
# sessão, senão Name>" por atalho, separados por \037 (campo vazio precisa
# continuar sendo campo, o que a tabulação não garante). Pasta anterior
# vence, como no XDG.
desktop_index() {
  local d
  for d in "${app_dirs[@]}"; do
    find "$d" -maxdepth 1 -name '*.desktop' -print0 2>/dev/null
  done | xargs -0 -r awk -v lang="$lang" -v short="$lang_short" '
    function flush() {
      if (file != "") {
        n = (nl != "" ? nl : (ns != "" ? ns : nm))
        if (n != "" && !(base in seen)) { seen[base] = 1; printf "%s\037%s\037%s\037%s\n", base, wm, ex, n }
      }
    }
    FNR == 1 { flush(); file = FILENAME; base = FILENAME; sub(/^.*\//, "", base); sub(/\.desktop$/, "", base); sect = ""; nm = ""; nl = ""; ns = ""; wm = ""; ex = "" }
    /^\[/ { sect = $0; next }
    sect != "[Desktop Entry]" { next }
    /^Name=/ && nm == "" { nm = substr($0, 6) }
    lang != "" && index($0, "Name[" lang "]=") == 1 && nl == "" { nl = substr($0, length("Name[" lang "]=") + 1) }
    short != "" && index($0, "Name[" short "]=") == 1 && ns == "" { ns = substr($0, length("Name[" short "]=") + 1) }
    /^StartupWMClass=/ && wm == "" { wm = substr($0, 16) }
    /^Exec=/ && ex == "" { ex = substr($0, 6) }
    END { flush() }
  '
}

# Ids pedidos (os que têm só nome de arquivo como título), pela linha de
# comando; sem nenhum = todos os itens.
declare -A wanted=()
for a in "$@"; do wanted["$a"]=1; done

index_loaded=0
declare -a idx_base=() idx_wm=() idx_key=() idx_name=()
load_index() {
  ((index_loaded)) && return
  index_loaded=1
  local base wm ex name
  while IFS=$'\037' read -r base wm ex name; do
    idx_base+=("${base,,}")
    idx_wm+=("${wm,,}")
    # shellcheck disable=SC2206
    local -a ea=(${ex//%[a-zA-Z]/})
    local k
    k=$(program_key "${ea[@]}")
    idx_key+=("${k,,}")
    idx_name+=("$name")
  done < <(desktop_index)
}

found_name=""
find_name() { # <chave> -> found_name = Name do atalho .desktop que bate
  local lkey="${1,,}" i
  found_name=""
  [[ -n $lkey ]] || return 1
  load_index
  for i in "${!idx_base[@]}"; do
    if [[ ${idx_base[i]} == "$lkey" || ${idx_base[i]} == *."$lkey" ]]; then found_name="${idx_name[i]}"; return 0; fi
  done
  for i in "${!idx_base[@]}"; do
    if [[ ${idx_wm[i]} == "$lkey" || ${idx_key[i]} == "$lkey" ]]; then found_name="${idx_name[i]}"; return 0; fi
  done
  return 1
}

items=$(gdbus call --session --dest org.kde.StatusNotifierWatcher --object-path /StatusNotifierWatcher \
  --method org.freedesktop.DBus.Properties.Get org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems 2>/dev/null |
  grep -o "'[^']*'" | tr -d "'")

while IFS= read -r entry; do
  [[ -n $entry ]] || continue
  service="${entry%%/*}"
  path="/StatusNotifierItem"
  [[ $entry == */* ]] && path="/${entry#*/}"
  id=$(prop "$service" "$path" Id)
  [[ -n $id ]] || continue
  if ((${#wanted[@]} > 0)) && [[ -z ${wanted[$id]:-} ]]; then continue; fi

  pid=$(gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.GetConnectionUnixProcessID "$service" 2>/dev/null |
    sed -n 's/^(uint32 \([0-9]*\),)$/\1/p')
  key=""
  if [[ -n $pid && -r /proc/$pid/cmdline ]]; then
    mapfile -d '' -t argv </proc/"$pid"/cmdline
    ((${#argv[@]} > 0)) && key=$(program_key "${argv[@]}")
  fi
  # O Id do próprio item, quando não é só nome de arquivo, é a segunda pista.
  id_key="${id%.*}"
  [[ $id_key == __* ]] && id_key=""

  name=""
  for k in "$key" "$id_key"; do
    [[ -n $k ]] || continue
    if find_name "$k" && [[ -n $found_name ]]; then
      name="$found_name"
      break
    fi
  done
  [[ -z $name ]] && name="${key:-$id_key}"
  [[ -n $name ]] && printf '%s\t%s\n' "$id" "$name"
done <<<"$items"
exit 0
