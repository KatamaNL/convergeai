#!/usr/bin/env bash
# Test voor ops/herrie-bot-tick.sh (issue-3). Alles gestubd: tmux, ps, kill en sleep via PATH.
#   tmux: has-session volgt $TMUX_HAS, list-panes en capture-pane lezen fixtures, new-window geeft
#         %99, elke aanroep komt in $TMP/tmux.log.
#   ps:   -axo leest $PS_LIJST; -o lstart=/comm= -p <pid> leest $PS_PROCS (pid<TAB>lstart<TAB>comm).
#   kill: schrijft naar $TMP/kill.log. sleep: doet niets.
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/test-tick.XXXXXX") && TMP=$(cd "$TMP" && pwd) || exit 1
opruimen() { case "$TMP" in */test-tick.*) rm -rf "$TMP" ;; esac; }
trap opruimen EXIT
FOUT=0
ok()   { printf 'ok    %s\n' "$1"; }
fout() { printf 'FOUT  %s\n' "$1"; FOUT=$((FOUT + 1)); }

mkdir -p "$TMP/bin" "$TMP/repo"
ln -s "$ROOT/ops" "$TMP/repo/ops"
cat > "$TMP/bin/tmux" <<'STUB'
#!/bin/bash
printf '%s\n' "$*" >> "$TMP_T/tmux.log"
case "$1" in
  has-session) exit "${TMUX_HAS:-0}" ;;
  list-panes) cat "$TMP_T/panes" 2>/dev/null ;;
  capture-pane) cat "$TMP_T/scherm" 2>/dev/null ;;
  new-window) echo "%99" ;;
esac
exit 0
STUB
cat > "$TMP/bin/ps" <<'STUB'
#!/bin/bash
veld=""; pid=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -axo) awk -F'\t' '{print $1, $3, $4}' "$TMP_T/procs" 2>/dev/null; exit 0 ;;
    -o) veld=$2; shift ;;
    -p) pid=$2; shift ;;
  esac
  shift
done
r=$(awk -F'\t' -v p="$pid" '$1 == p' "$TMP_T/procs" 2>/dev/null)
# Onbekende pid (zoals de tik zelf, voor zijn tikslot): de echte ps.
[ -n "$r" ] || exec /bin/ps -o "$veld" -p "$pid"
case "$veld" in
  lstart=) printf '%s\n' "$r" | cut -f2 ;;
  comm=) printf '%s\n' "$r" | cut -f3 ;;
esac
STUB
printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> "$TMP_T/kill.log"\n' > "$TMP/bin/kill"
printf '#!/bin/bash\nexit 0\n' > "$TMP/bin/sleep"
chmod +x "$TMP/bin/"*

LS="Wed Dec 9 10:00:00 2026"
NU=1765274400          # vaste klok (seconden)
DIALOOG=$'  WARNING: Loading development channels\n  ❯ 1. I am using this for local development\n    2. Exit\n  Enter to confirm · Esc to cancel'

# nieuw <naam>: verse state en fixtures, geen instantie, geen processen
nieuw() {
  T="$TMP/g-$1"
  mkdir -p "$T/state"
  : > "$T/tmux.log"; : > "$T/kill.log"; : > "$T/panes"; : > "$T/scherm"; : > "$T/procs"
}
# instantie <pid> <comm> <gestart-epoch>: levende instantie in de state, proces in de fixture
instantie() {
  mkdir -p "$T/state/herrie-bot.instantie"
  printf '%s\t%s\n' "$1" "$LS" > "$T/state/herrie-bot.instantie/eigenaar"
  printf '%s\n' "$3" > "$T/state/herrie-bot.instantie/gestart"
  printf '%s\t%s\t%s\tclaude --dangerously-load-development-channels plugin:convergeai@convergeai\n' "$1" "$LS" "$2" >> "$T/procs"
}
hart() { printf '%s 1 40\n' "$1" > "$T/state/herrie-bot.instantie/heartbeat"; }   # <epoch-ms>
# tik <hhmm> [epoch] [extra env...]
tik() {
  local hhmm=$1 ep=${2:-$NU}
  shift; [ "$#" -gt 0 ] && shift
  env TMP_T="$T" PATH="$TMP/bin:$PATH" HERRIE_BOT_REPO="$TMP/repo" HERRIE_BOT_STATE="$T/state" \
    HERRIE_BOT_NU="$hhmm" HERRIE_BOT_EPOCH="$ep" HERRIE_BOT_CWD=/werkmap HERRIE_BOT_KILL="$TMP/bin/kill" DISCORD_BOT_TOKEN=nep-token-ZZQ \
    "$@" /bin/bash "$ROOT/ops/herrie-bot-tick.sh" >> "$T/log" 2>&1
  RC=$?
}
heeft() { grep -q -- "$2" "$T/$1"; }
telt() { grep -c -- "$2" "$T/$1" | tr -d ' '; }

START_CMD="exec /bin/bash '$TMP/repo/ops/herrie-bot-start.sh'"

# 1. binnen, geen bot → nieuw venster met het verwachte commando, laatste-start gezet
for t in 0800 0930 2159; do
  nieuw start-$t; tik $t
  if heeft tmux.log "new-window -d -t =Katama-algemeen: -n convergeai -c /werkmap -P -F #{pane_id} $START_CMD"; then ok "start $t: new-window met het verwachte commando"
  else fout "start $t: $(cat "$T/tmux.log" | tr '\n' '|')"; fi
done
[ "$(cat "$T/state/laatste-start" 2>/dev/null)" = "$NU" ] && ok "start: laatste-start gezet" || fout "start: laatste-start '$(cat "$T/state/laatste-start" 2>/dev/null)'"

# 2. buiten, geen bot → niets
for t in 0759 2200 0000; do
  nieuw buiten-$t; tik $t
  if heeft tmux.log new-window || [ -s "$T/kill.log" ]; then fout "buiten $t: toch actie"; else ok "buiten $t zonder bot: niets"; fi
done

# 3. ongeldige tijd → niets, exit 0
nieuw ongeldig; tik 9x
if [ "$RC" -eq 0 ] && ! heeft tmux.log new-window; then ok "ongeldige tijd: niets"; else fout "ongeldige tijd: exit $RC"; fi

# 4. backoff 10 min, toekomstige laatste-start genegeerd, --reset
nieuw backoff; echo $((NU - 300)) > "$T/state/laatste-start"; tik 1000
heeft tmux.log new-window && fout "backoff: toch gestart" || ok "backoff: geen start binnen 10 min"
nieuw backoff-oud; echo $((NU - 601)) > "$T/state/laatste-start"; tik 1000
heeft tmux.log new-window && ok "backoff: na 10 min weer starten" || fout "backoff: na 10 min geen start"
nieuw toekomst; echo $((NU + 9999)) > "$T/state/laatste-start"; tik 1000
heeft tmux.log new-window && ok "toekomstige laatste-start: genegeerd" || fout "toekomstige laatste-start blokkeert"
nieuw reset; echo $((NU - 30)) > "$T/state/laatste-start"
env TMP_T="$T" PATH="$TMP/bin:$PATH" HERRIE_BOT_REPO="$TMP/repo" HERRIE_BOT_STATE="$T/state" /bin/bash "$ROOT/ops/herrie-bot-tick.sh" --reset >> "$T/log" 2>&1
[ ! -e "$T/state/laatste-start" ] && ok "--reset: laatste-start weg" || fout "--reset: staat er nog"

# 5. geen tmux-sessie → geen start, nooit new-session
nieuw geen-tmux; tik 1000 "" TMUX_HAS=1
if heeft tmux.log new-window || heeft tmux.log new-session; then fout "geen tmux-sessie: toch gestart"; else ok "geen tmux-sessie: geen start"; fi

# 6. vreemde bot → alleen log, geen start, geen kill
nieuw vreemd; printf '777\t%s\tclaude\tclaude --dangerously-load-development-channels plugin:convergeai@convergeai\n' "$LS" > "$T/procs"; tik 1000
if ! heeft tmux.log new-window && [ ! -s "$T/kill.log" ] && heeft log 777; then ok "vreemde bot binnen: log, geen start"; else fout "vreemde bot binnen"; fi
nieuw vreemd-nacht; printf '777\t%s\tclaude\tclaude --dangerously-load-development-channels plugin:convergeai@convergeai\n' "$LS" > "$T/procs"; tik 2300
if ! heeft tmux.log send-keys && [ ! -s "$T/kill.log" ]; then ok "vreemde bot na 22:00: niet aangeraakt"; else fout "vreemde bot na 22:00 aangeraakt"; fi

# 7. gezonde bot → niets
nieuw gezond; instantie 4242 claude $((NU - 600)); hart $(( (NU - 20) * 1000 ))
printf '%%1 111\n%%5 4242\n' > "$T/panes"; tik 1000
if ! heeft tmux.log new-window && ! heeft tmux.log send-keys && [ ! -s "$T/kill.log" ]; then ok "gezonde bot: niets"; else fout "gezonde bot: actie $(tr '\n' '|' < "$T/tmux.log")"; fi

# 8. dialoog: Enter alleen in de eerste 3 min, één keer, op het pane van de instantie
nieuw dialoog; instantie 4242 claude $((NU - 60)); printf '%%1 111\n%%5 4242\n' > "$T/panes"; printf '%s\n' "$DIALOOG" > "$T/scherm"
tik 0801; tik 0801
if [ "$(telt tmux.log 'send-keys -t %5 Enter')" = 1 ] && ! heeft tmux.log 'send-keys -t %1'; then ok "dialoog: één Enter op %5"; else fout "dialoog: $(grep send-keys "$T/tmux.log" | tr '\n' '|')"; fi
nieuw dialoog-laat; instantie 4242 claude $((NU - 400)); hart $(( (NU - 20) * 1000 )); printf '%%5 4242\n' > "$T/panes"; printf '%s\n' "$DIALOOG" > "$T/scherm"; tik 1000
heeft tmux.log send-keys && fout "geciteerde dialoog na 3 min: toch Enter" || ok "dialoogtekst na 3 min: geen Enter"
nieuw dialoog-geen-pane; instantie 4242 claude $((NU - 60)); printf '%%1 111\n' > "$T/panes"; printf '%s\n' "$DIALOOG" > "$T/scherm"; tik 0801
heeft tmux.log send-keys && fout "dialoog zonder eigen pane: toch Enter" || ok "dialoog zonder eigen pane: geen Enter"
nieuw dialoog-bovenaan; instantie 4242 claude $((NU - 60)); printf '%%5 4242\n' > "$T/panes"
{ printf '%s\n' "$DIALOOG"; for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do echo "regel $i"; done; } > "$T/scherm"; tik 0801
heeft tmux.log send-keys && fout "dialoog buiten de laatste 15 regels: toch Enter" || ok "dialoog buiten de laatste 15 regels: geen Enter"

nieuw dialoog-lege-regels; instantie 4242 claude $((NU - 60)); printf '%%5 4242\n' > "$T/panes"
{ printf '%s\n' "$DIALOOG"; for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do echo "   "; done; } > "$T/scherm"; tik 0801
heeft tmux.log 'send-keys -t %5 Enter' && ok "dialoog met lege regels eronder: Enter" || fout "dialoog met lege regels eronder: geen Enter"

# 9. heartbeat: drie ongezonde tikken → stoproute; vers hart zet de teller terug
nieuw ongezond; instantie 4242 claude $((NU - 600)); hart $(( (NU - 500) * 1000 )); printf '%%5 4242\n' > "$T/panes"
tik 1000; tik 1000
heeft tmux.log '/exit' && fout "ongezond: al na 2 tikken gestopt" || ok "ongezond: 2 tikken geen stop"
tik 1000
heeft tmux.log 'send-keys -t %5 /exit Enter' && ok "ongezond: na 3 tikken /exit naar %5" || fout "ongezond: geen stop na 3 tikken"
nieuw herstel; instantie 4242 claude $((NU - 600)); hart $(( (NU - 500) * 1000 )); printf '%%5 4242\n' > "$T/panes"
tik 1000; tik 1000; hart $(( (NU - 10) * 1000 )); tik 1000; hart $(( (NU - 500) * 1000 )); tik 1000
heeft tmux.log '/exit' && fout "herstel: teller niet teruggezet" || ok "herstel: vers hart zet de teller terug"
nieuw hart-van-vorige; instantie 4242 claude $((NU - 600)); hart $(( (NU - 700) * 1000 )); printf '%%5 4242\n' > "$T/panes"
tik 1000; tik 1000; tik 1000
heeft tmux.log '/exit' && ok "hart van vóór de start telt niet" || fout "hart van vóór de start telde als gezond"

# 10. buiten met bot → Escape + /exit naar het pane van de instantie, TERM na 60 s, KILL na 120 s
nieuw stop; instantie 4242 claude $((NU - 9000)); hart $(( (NU - 10) * 1000 )); printf '%%1 111\n%%5 4242\n' > "$T/panes"
tik 2200
if heeft tmux.log 'send-keys -t %5 Escape' && heeft tmux.log 'send-keys -t %5 /exit Enter' && ! heeft tmux.log 'send-keys -t %1'; then ok "stop: Escape en /exit naar %5"; else fout "stop: $(grep send-keys "$T/tmux.log" | tr '\n' '|')"; fi
tik 2200 $((NU + 30)); [ -s "$T/kill.log" ] && fout "stop: kill binnen 60 s" || ok "stop: 30 s later nog geen kill"
tik 2201 $((NU + 61)); heeft kill.log '^-TERM 4242$' && ok "stop: TERM na 60 s" || fout "stop: geen TERM ($(cat "$T/kill.log"))"
tik 2202 $((NU + 121)); heeft kill.log '^-KILL 4242$' && ok "stop: KILL na 120 s" || fout "stop: geen KILL ($(cat "$T/kill.log"))"
nieuw stop-zonder-pane; instantie 4242 claude $((NU - 9000)); tik 2300; tik 2300 $((NU + 61))
heeft kill.log '^-TERM 4242$' && ! heeft tmux.log send-keys && ok "stop zonder pane: TERM na 60 s" || fout "stop zonder pane"

# 11. andere pid/lstart dan de eigenaar → niet doden
nieuw lstart-anders; instantie 4242 claude $((NU - 9000)); echo $((NU - 500)) > "$T/state/herrie-bot.instantie/stop-begin"
printf '4242\tThu Dec 10 11:00:00 2026\tclaude\tclaude\n' > "$T/procs"; tik 2300
[ -s "$T/kill.log" ] && fout "andere lstart: toch kill" || ok "andere lstart op dezelfde pid: geen kill"

# 12. een nieuwe instantie erft geen stop-begin (staat in de instantiemap, die de starter vervangt);
#     een stop-begin in de toekomst wordt niet als verlopen gelezen
nieuw stop-toekomst; instantie 4242 claude $((NU - 9000)); echo $((NU + 9999)) > "$T/state/herrie-bot.instantie/stop-begin"; tik 2300
[ -s "$T/kill.log" ] && fout "stop-begin in de toekomst: direct kill" || ok "stop-begin in de toekomst: geen kill"

# 13. instantie die nog als bash opstart: binnen geen start en geen stop
nieuw opstart; instantie 4242 bash $((NU - 5)); tik 1000
if ! heeft tmux.log new-window && ! heeft tmux.log send-keys; then ok "opstartende instantie: niets"; else fout "opstartende instantie: actie"; fi

# 14. dode instantie (pid weg) → geldt als geen bot: start
nieuw dood; instantie 4242 claude $((NU - 9000)); : > "$T/procs"; tik 1000
heeft tmux.log new-window && ok "dode instantie: nieuwe start" || fout "dode instantie: geen start"

# 15. neptoken nergens
nieuw token; tik 1000; instantie 4242 claude $((NU - 9000)); printf '%%5 4242\n' > "$T/panes"; tik 2300
if grep -rq ZZQ "$T"; then fout "neptoken in een stub-aanroep of log"; else ok "neptoken nergens in aanroepen of log"; fi

if [ "$FOUT" -eq 0 ]; then echo "GESLAAGD (bash $BASH_VERSION)"; exit 0; fi
echo "MISLUKT: $FOUT fout(en) (bash $BASH_VERSION)"; exit 1
