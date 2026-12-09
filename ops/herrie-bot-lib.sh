# shellcheck shell=bash
# Gedeelde functies voor ops/herrie-bot-start.sh en ops/herrie-bot-tick.sh (issue-3).
# Testhaken via env: HERRIE_BOT_STATE (state-map), HERRIE_BOT_NU (HHMM), HERRIE_BOT_EPOCH (seconden).

HB_STATE="${HERRIE_BOT_STATE:-$HOME/.claude/state/convergeai}"
HB_INST="$HB_STATE/herrie-bot.instantie"
HB_TAB="$(printf '\t')"

hb_epoch() { printf '%s\n' "${HERRIE_BOT_EPOCH:-$(date +%s)}"; }

# hb_hhmm: de NL-tijd als vier cijfers; faalt bij een ongeldige HERRIE_BOT_NU.
hb_hhmm() {
  local t="${HERRIE_BOT_NU:-$(TZ=Europe/Amsterdam date +%H%M)}"
  case "$t" in
    [0-2][0-9][0-5][0-9]) printf '%s\n' "$t" ;;
    *) return 1 ;;
  esac
}

# hb_binnen: 0 binnen 08:00-22:00 NL, 1 erbuiten, 2 tijd onleesbaar. 10# voorkomt octaal (0800, 0930).
hb_binnen() {
  local t
  t=$(hb_hhmm) || return 2
  t=$((10#$t))
  [ "$t" -ge 2400 ] && return 2
  if [ "$t" -ge 800 ] && [ "$t" -lt 2200 ]; then return 0; fi
  return 1
}

hb_lstart() { TZ=UTC LC_ALL=C ps -o lstart= -p "$1" 2>/dev/null | tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//'; }

hb_comm() {
  local c
  c=$(ps -o comm= -p "$1" 2>/dev/null) || return 1
  c=$(printf '%s' "$c" | sed 's/^ *//; s/ *$//')
  [ -n "$c" ] || return 1
  printf '%s\n' "${c##*/}"
}

# hb_levend <pid> <lstart> [comm...]: pid leeft met die starttijd en, als gegeven, met een van die namen.
hb_levend() {
  local pid=$1 ls=$2 c x
  shift 2
  case "$pid" in '' | *[!0-9]*) return 1 ;; esac
  [ -n "$ls" ] || return 1
  [ "$(hb_lstart "$pid")" = "$ls" ] || return 1
  [ "$#" -eq 0 ] && return 0
  c=$(hb_comm "$pid") || return 1
  for x in "$@"; do [ "$c" = "$x" ] && return 0; done
  return 1
}

# hb_eigenaar <map>: "pid<TAB>lstart" uit <map>/eigenaar, of niets (exit 1) als het ontbreekt of ongeldig is.
hb_eigenaar() {
  local f="$1/eigenaar" r pid ls
  [ -f "$f" ] && [ ! -L "$f" ] || return 1
  r=$(head -c 200 "$f" 2>/dev/null | head -n 1)
  pid=${r%%"$HB_TAB"*}
  ls=${r#*"$HB_TAB"}
  case "$pid" in '' | *[!0-9]*) return 1 ;; esac
  [ "$ls" != "$r" ] && [ -n "$ls" ] || return 1
  printf '%s\t%s\n' "$pid" "$ls"
}

# hb_eigenaar_levend <map>: de eigenaar van het slot leeft nog (als bash vóór de exec, daarna als claude).
hb_eigenaar_levend() {
  local e
  e=$(hb_eigenaar "$1") || return 1
  hb_levend "${e%%"$HB_TAB"*}" "${e#*"$HB_TAB"}" bash claude
}

# hb_slot <map> <pid>: neem het slot (mkdir) voor <pid>. Overname alleen als de eigenaar dood is, onder
# een kort overnameslot zodat twee overnemers elkaar niet raken. Exit 0 genomen, 3 bezet, 4 fout.
hb_slot() {
  local map=$1 pid=$2 ls over="$1.overname" ouder
  ls=$(hb_lstart "$pid")
  [ -n "$ls" ] || return 4
  if ! mkdir "$map" 2>/dev/null; then
    # Een starter die net mkdir deed, schrijft zijn eigenaar binnen milliseconden: even wachten.
    hb_eigenaar "$map" > /dev/null || sleep 1
    hb_eigenaar_levend "$map" && return 3
    # Overnameslot: een symlink met "<epoch>.<pid>" als doel. ln -s is atomair en draagt zijn tijd in
    # één stap, dus een half aangemaakt slot bestaat niet. Een overname duurt milliseconden; een slot
    # ouder dan 10 s is van een gecrashte starter.
    if ! ln -s "$(date +%s).$$" "$over" 2>/dev/null; then
      ouder=$(readlink "$over" 2>/dev/null)
      ouder=${ouder%%.*}
      case "$ouder" in '' | *[!0-9]*) return 3 ;; esac
      [ $(($(date +%s) - ouder)) -gt 10 ] || return 3
      rm -f "$over"
      ln -s "$(date +%s).$$" "$over" 2>/dev/null || return 3
    fi
    if hb_eigenaar_levend "$map" || ! mv "$map" "$map.dood.$$" 2>/dev/null; then
      rm -f "$over"
      return 3
    fi
    rm -rf "$map.dood.$$"
    if ! mkdir "$map" 2>/dev/null; then
      rm -f "$over"
      return 3
    fi
  fi
  # Het overnameslot (als we het hebben) gaat pas weg als de nieuwe eigenaar er staat.
  if printf '%s\t%s\n' "$pid" "$ls" > "$map/eigenaar.nieuw.$$" 2>/dev/null &&
    mv -f "$map/eigenaar.nieuw.$$" "$map/eigenaar" 2>/dev/null; then
    hb_slot_los_overname "$over" "$$"
    return 0
  fi
  rm -rf "$map"
  hb_slot_los_overname "$over" "$$"
  return 4
}

# hb_slot_los_overname <slot> <pid>: haal het overnameslot weg als het van deze pid is.
hb_slot_los_overname() {
  local doel
  doel=$(readlink "$1" 2>/dev/null) || return 0
  [ "${doel#*.}" = "$2" ] && rm -f "$1"
  return 0
}

# hb_vreemd <uitgezonderde pid>: pids van andere claude-processen met het convergeAI-kanaal in de args.
hb_vreemd() {
  ps -axo pid=,comm=,args= 2>/dev/null | awk -v zelf="$1" '{
    c = $2; sub(".*/", "", c)
    if (c == "claude" && $1 != zelf && index($0, "plugin:convergeai@convergeai") > 0) print $1
  }'
}
