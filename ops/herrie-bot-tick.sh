#!/bin/bash
# Tik van de LaunchAgent com.katama.herrie-bot (issue-3), elke 60 s. Houdt Herrie Bot in de lucht van
# 08:00 tot 22:00 NL en stopt hem daarna. Raakt alleen de eigen instantie (herrie-bot.instantie, met
# pid en starttijd); een andere convergeAI-sessie wordt gelogd en nooit gestart of gestopt.
#   herrie-bot-tick.sh          een tik
#   herrie-bot-tick.sh --reset  wis de backoff (laatste-start), bijvoorbeeld na het herstellen van het token
# Start nooit een tmux-server: zonder sessie Katama-algemeen gebeurt er niets.
set -u
REPO="${HERRIE_BOT_REPO:-/Users/herriaan/projects/tools/convergeai}"
# shellcheck source=herrie-bot-lib.sh
. "$REPO/ops/herrie-bot-lib.sh" || exit 1
SESSIE="${HERRIE_BOT_TMUX_SESSIE:-Katama-algemeen}"
CWD="${HERRIE_BOT_CWD:-$HOME/projects/katama}"
STARTER="$REPO/ops/herrie-bot-start.sh"
OPSTART=180     # s: venster voor de channels-dialoog
BACKOFF=600     # s tussen twee startpogingen
TERM_NA=60      # s na /exit
KILL_NA=120
KILL="${HERRIE_BOT_KILL:-/bin/kill}"   # niet de builtin: testbaar

log() { printf '%s herrie-bot: %s\n' "$(TZ=Europe/Amsterdam date '+%F %T')" "$*"; }
getal() { case "$1" in '' | *[!0-9]*) return 1 ;; esac; printf '%s\n' "$1"; }
lees_getal() { local v; v=$(head -c 32 "$1" 2>/dev/null | head -n 1) || return 1; getal "$v"; }

mkdir -p "$HB_STATE" 2>/dev/null || { log "state-map $HB_STATE niet te maken"; exit 1; }

if [ "${1:-}" = "--reset" ]; then
  rm -f "$HB_STATE/laatste-start"
  log "backoff gewist"
  exit 0
fi

case "$REPO" in *"'"*) log "repopad met een aanhalingsteken: $REPO"; exit 1 ;; esac

hb_slot "$HB_STATE/tik.lock" "$$"
case $? in
  0) trap 'rm -rf "$HB_STATE/tik.lock"' EXIT ;;
  3) exit 0 ;;
  *) log "tikslot niet te nemen"; exit 1 ;;
esac

NU=$(hb_epoch)
hb_binnen
VENSTER=$?
[ "$VENSTER" -le 1 ] || { log "tijd onleesbaar, tik overgeslagen"; exit 0; }

PID=""; LS=""; LEVEND=0; CLAUDE=0
if E=$(hb_eigenaar "$HB_INST"); then
  PID=${E%%"$HB_TAB"*}
  LS=${E#*"$HB_TAB"}
  hb_levend "$PID" "$LS" bash claude && LEVEND=1
  [ "$LEVEND" = 1 ] && hb_levend "$PID" "$LS" claude && CLAUDE=1
fi
VREEMD=$(hb_vreemd "${PID:-0}" | tr '\n' ' ' | sed 's/ $//')

# pane_van <pid>: het tmux-pane waarvan het eerste proces deze pid is (de bot zelf, via exec).
pane_van() { tmux list-panes -a -F '#{pane_id} #{pane_pid}' 2>/dev/null | awk -v p="$1" '$2 == p { print $1; exit }'; }

# zelfde_bot: de instantie is nog precies dezelfde claude (pid plus starttijd).
zelfde_bot() { hb_levend "$PID" "$LS" claude; }

stoproute() {
  local f="$HB_INST/stop-begin" sb el pane
  sb=$(lees_getal "$f") || sb=""
  if [ -z "$sb" ] || [ "$sb" -gt "$NU" ]; then
    printf '%s\n' "$NU" > "$f"
    pane=$(pane_van "$PID")
    if [ -n "$pane" ]; then
      tmux send-keys -t "$pane" Escape
      sleep 1
      if zelfde_bot && [ "$(pane_van "$PID")" = "$pane" ]; then
        tmux send-keys -t "$pane" /exit Enter
        log "stop ($1): /exit naar $pane, pid $PID"
      fi
    else
      log "stop ($1): pid $PID heeft geen tmux-pane, TERM na $TERM_NA s"
    fi
    return 0
  fi
  el=$((NU - sb))
  if [ "$el" -ge "$KILL_NA" ]; then
    zelfde_bot && "$KILL" -KILL "$PID" && log "stop ($1): KILL pid $PID na $el s"
  elif [ "$el" -ge "$TERM_NA" ]; then
    zelfde_bot && "$KILL" -TERM "$PID" && log "stop ($1): TERM pid $PID na $el s"
  fi
  return 0
}

gezond() {
  local r hb gestart
  r=$(head -c 100 "$HB_INST/heartbeat" 2>/dev/null) || return 1
  hb=$(getal "${r%% *}") || return 1
  gestart=$(lees_getal "$HB_INST/gestart") || return 1
  [ "$hb" -ge $((gestart * 1000)) ] || return 1
  [ $((NU * 1000 - hb)) -lt 120000 ] && [ $((hb - NU * 1000)) -lt 60000 ]
}

dialoog_bevestigen() {
  local pane scherm
  [ -e "$HB_INST/enter" ] && return 0
  pane=$(pane_van "$PID")
  [ -n "$pane" ] || return 0
  # De laatste 15 regels met inhoud: in een hoog pane staan onder de dialoog lege regels.
  scherm=$(tmux capture-pane -p -t "$pane" 2>/dev/null | awk '
    { r[NR] = $0; if ($0 ~ /[^[:space:]]/) n = NR }
    END { s = n - 14; if (s < 1) s = 1; for (i = s; i <= n; i++) print r[i] }')
  if printf '%s\n' "$scherm" | grep -q 'Loading development channels' &&
    printf '%s\n' "$scherm" | grep -q 'I am using this for local development'; then
    if zelfde_bot && [ "$(pane_van "$PID")" = "$pane" ]; then
      tmux send-keys -t "$pane" Enter
      : > "$HB_INST/enter"
      log "channels-dialoog bevestigd in $pane, pid $PID"
    fi
  fi
}

if [ "$VENSTER" -eq 1 ]; then
  # Buiten 08:00-22:00: alleen de eigen bot stoppen.
  if [ "$CLAUDE" = 1 ]; then
    stoproute "na 22:00"
  elif [ -n "$VREEMD" ] && [ "$LEVEND" = 0 ]; then
    log "andere convergeAI-sessie actief buiten het venster (pid $VREEMD), niet van de tik"
  fi
  exit 0
fi

# Binnen het venster.
if [ "$LEVEND" = 1 ]; then
  [ "$CLAUDE" = 1 ] || exit 0          # de starter zit nog vóór zijn exec
  if [ -e "$HB_INST/stop-begin" ]; then
    stoproute "afmaken"
    exit 0
  fi
  gestart=$(lees_getal "$HB_INST/gestart") || gestart=0
  if [ $((NU - gestart)) -lt "$OPSTART" ]; then
    dialoog_bevestigen
    exit 0
  fi
  if gezond; then
    printf '0\n' > "$HB_INST/ongezond"
  else
    n=$(lees_getal "$HB_INST/ongezond") || n=0
    n=$((n + 1))
    printf '%s\n' "$n" > "$HB_INST/ongezond"
    log "geen verse heartbeat van pid $PID ($n/3)"
    [ "$n" -ge 3 ] && stoproute "drie tikken zonder heartbeat"
  fi
  exit 0
fi

if [ -n "$VREEMD" ]; then
  log "andere convergeAI-sessie actief (pid $VREEMD), geen start"
  exit 0
fi
if ! tmux has-session -t "=$SESSIE" 2>/dev/null; then
  log "geen tmux-sessie $SESSIE, geen start"
  exit 0
fi
laatste=$(lees_getal "$HB_STATE/laatste-start") || laatste=""
if [ -n "$laatste" ] && [ "$laatste" -le "$NU" ] && [ $((NU - laatste)) -lt "$BACKOFF" ]; then
  log "vorige startpoging $((NU - laatste)) s geleden, wacht tot $BACKOFF s (of --reset)"
  exit 0
fi
printf '%s\n' "$NU" > "$HB_STATE/laatste-start"
pane=$(tmux new-window -d -t "=$SESSIE:" -n convergeai -c "$CWD" -P -F '#{pane_id}' "exec /bin/bash '$STARTER'" 2>&1)
log "start in $SESSIE ($pane)"
exit 0
