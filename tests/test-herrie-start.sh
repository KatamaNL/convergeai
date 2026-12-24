#!/usr/bin/env bash
# Test voor ops/herrie-bot-start.sh (issue-3): venster, instantieslot, vreemde bot, token, argv.
# Een nep-repo met een start.sh-stub; ops/ wijst naar de echte ops-map. ps-stub: -axo geeft een
# fixture (zo telt een echte bot op deze machine niet mee), de rest gaat naar de echte ps.
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/test-hstart.XXXXXX") && TMP=$(cd "$TMP" && pwd) || exit 1
opruimen() { case "$TMP" in */test-hstart.*) rm -rf "$TMP" ;; esac; }
trap opruimen EXIT
FOUT=0
ok()   { printf 'ok    %s\n' "$1"; }
fout() { printf 'FOUT  %s\n' "$1"; FOUT=$((FOUT + 1)); }
REAL_PS=$(command -v ps)

mkdir -p "$TMP/repo" "$TMP/bin" "$TMP/secrets" "$TMP/cwd"
ln -s "$ROOT/ops" "$TMP/repo/ops"
cat > "$TMP/repo/start.sh" <<'STUB'
#!/bin/bash
printf '%s\n' "$$" > "$STUB_OUT.pid"
: > "$STUB_OUT.argv"; for a in "$@"; do printf '%s\n' "$a" >> "$STUB_OUT.argv"; done
printf '%s\n' "${DISCORD_BOT_TOKEN:-}" > "$STUB_OUT.token"
printf '%s\n' "${CONVERGEAI_HEARTBEAT:-}" > "$STUB_OUT.hb"
pwd > "$STUB_OUT.cwd"
sleep "${STUB_SLAAP:-0}"
STUB
cat > "$TMP/bin/ps" <<'STUB'
#!/bin/sh
for a in "$@"; do case "$a" in -axo*) cat "$PS_FIXTURE" 2>/dev/null; exit 0 ;; esac; done
exec "$REAL_PS" "$@"
STUB
chmod +x "$TMP/bin/ps"
printf 'DISCORD_BOT_TOKEN=nep-token-ZZQ\n' > "$TMP/secrets/token.env"
printf 'ANDERS=1\n' > "$TMP/secrets/leeg.env"
printf 'spelregels\n' > "$TMP/spelregels.md"
: > "$TMP/ps-leeg"
printf '99999 claude claude --dangerously-load-development-channels plugin:convergeai@convergeai\n' > "$TMP/ps-vreemd"
printf '99999 bash bash -c echo plugin:convergeai@convergeai\n' > "$TMP/ps-geen-claude"

# draai <naam> [VAR=waarde...]: zet RC en OUT. STATE kiest de state-map.
draai() {
  local naam=$1; shift
  OUT="$TMP/uit-$naam"
  env HERRIE_BOT_REPO="$TMP/repo" HERRIE_BOT_STATE="$TMP/state-$STATE" HERRIE_BOT_PATH_VOOR="$TMP/bin:" \
    HERRIE_BOT_TOKENBESTAND="$TMP/secrets/token.env" HERRIE_BOT_SPELREGELS="$TMP/spelregels.md" \
    HERRIE_BOT_CWD="$TMP/cwd" HERRIE_BOT_NU=1000 PS_FIXTURE="$TMP/ps-leeg" REAL_PS="$REAL_PS" \
    STUB_OUT="$OUT" DISCORD_BOT_TOKEN= "$@" /bin/bash "$ROOT/ops/herrie-bot-start.sh" > "$OUT.log" 2>&1
  RC=$?
}
inst() { printf '%s' "$TMP/state-$STATE/herrie-bot.instantie"; }
niet_gestart() { [ ! -e "$OUT.pid" ] && [ ! -e "$(inst)" ]; }

# 1. gewone start
STATE=1; draai gewoon
if [ "$RC" -eq 0 ] && [ -s "$OUT.pid" ]; then ok "start: stub gestart"; else fout "start: exit $RC, $(cat "$OUT.log")"; fi
verwacht=$(printf '%s\n' --tools ToolSearch --append-system-prompt-file "$TMP/spelregels.md" -- "$(cat "$ROOT/ops/startinstructie.txt")")
if [ "$(cat "$OUT.argv")" = "$verwacht" ]; then ok "start: argv"; else fout "start: argv $(tr '\n' '|' < "$OUT.argv")"; fi
if [ "$(cat "$OUT.token")" = nep-token-ZZQ ]; then ok "start: token in env"; else fout "start: token niet in env"; fi
if grep -q ZZQ "$OUT.argv" "$OUT.log"; then fout "start: token in argv of log"; else ok "start: token niet in argv of log"; fi
if [ "$(cat "$OUT.hb")" = "$(inst)/heartbeat" ]; then ok "start: heartbeatpad in de instantiemap"; else fout "start: heartbeat $(cat "$OUT.hb")"; fi
cwd=$(cat "$OUT.cwd")
if [ "$cwd" = "$TMP/cwd" ] || [ "$cwd" = "$(cd "$TMP/cwd" && pwd -P)" ]; then ok "start: cwd"; else fout "start: cwd $cwd"; fi
eig=$(cut -f1 "$(inst)/eigenaar" 2>/dev/null)
if [ -n "$eig" ] && [ "$eig" = "$(cat "$OUT.pid")" ]; then ok "start: eigenaar = pid die exec't"; else fout "start: eigenaar '$eig' is niet $(cat "$OUT.pid")"; fi
if [ -s "$(inst)/gestart" ]; then ok "start: gestart gezet"; else fout "start: geen gestart"; fi

# 2. eigenaar dood (de stub is klaar) → overname bij de volgende start
draai overname
if [ "$RC" -eq 0 ] && [ -s "$OUT.pid" ]; then ok "dode eigenaar: overgenomen en gestart"; else fout "dode eigenaar: exit $RC $(cat "$OUT.log")"; fi
if ls -A "$TMP/state-$STATE" | grep -q dood; then fout "dode eigenaar: restant"; else ok "dode eigenaar: geen restant"; fi

# 3. levende eigenaar → exit 3, niet gestart
STATE=3; draai levend STUB_SLAAP=3 &
sleep 1
draai tweede
if [ "$RC" -eq 3 ] && [ ! -e "$OUT.pid" ]; then ok "levende eigenaar: exit 3, niet gestart"; else fout "levende eigenaar: exit $RC"; fi
wait

# 4. twee tegelijk → precies één start
STATE=4
( draai p1 STUB_SLAAP=2; echo "$RC" > "$TMP/rc-p1" ) &
( draai p2 STUB_SLAAP=2; echo "$RC" > "$TMP/rc-p2" ) &
wait
n=0; for p in p1 p2; do [ -e "$TMP/uit-$p.pid" ] && n=$((n + 1)); done
if [ "$n" -eq 1 ]; then ok "tegelijk: precies één start (exit $(cat "$TMP/rc-p1") en $(cat "$TMP/rc-p2"))"; else
  fout "tegelijk: $n starts"
  for p in p1 p2; do printf 'DIAG %s pid=%s rc=%s log=%s\n' "$p" "$(cat "$TMP/uit-$p.pid")" "$(cat "$TMP/rc-$p")" "$(cat "$TMP/uit-$p.log")"; done
  ls -laR "$TMP/state-4"; cat "$TMP/state-4/herrie-bot.instantie/eigenaar"
fi
# DIAG: hoe stabiel is lstart van een vaste pid?
sleep 5 & v=$!; for i in $(seq 1 400); do TZ=UTC LC_ALL=C ps -o lstart= -p $v; done | sort | uniq -c | sed 's/^/DIAG lstart /'; wait

# 4b. overnameslot van een andere starter: vers → exit 3; verlopen (ouder dan 10 s) → overname
STATE=4b; draai dood-eerst
ln -s "$(date +%s).1" "$(inst).overname"
draai vers-overnameslot
if [ "$RC" -eq 3 ] && [ ! -e "$OUT.pid" ]; then ok "vers overnameslot: exit 3"; else fout "vers overnameslot: exit $RC"; fi
rm -f "$(inst).overname"; ln -s "$(( $(date +%s) - 60 )).1" "$(inst).overname"
draai oud-overnameslot
if [ "$RC" -eq 0 ] && [ -e "$OUT.pid" ] && [ ! -L "$(inst).overname" ]; then ok "verlopen overnameslot: overgenomen en opgeruimd"; else fout "verlopen overnameslot: exit $RC"; fi

# 5. venster
for t in 0759 2200 0000; do
  STATE=5$t; draai buiten-$t HERRIE_BOT_NU=$t
  if [ "$RC" -eq 5 ] && niet_gestart; then ok "buiten $t: exit 5"; else fout "buiten $t: exit $RC"; fi
done
for t in 0800 0930 2159; do
  STATE=6$t; draai binnen-$t HERRIE_BOT_NU=$t
  if [ "$RC" -eq 0 ] && [ -e "$OUT.pid" ]; then ok "binnen $t: gestart"; else fout "binnen $t: exit $RC"; fi
done
for t in 9x 800 12345; do
  STATE=7$t; draai ongeldig-$t HERRIE_BOT_NU=$t
  if [ "$RC" -ne 0 ] && niet_gestart; then ok "ongeldige tijd $t: niet gestart"; else fout "ongeldige tijd $t: exit $RC"; fi
done

# 6. vreemde bot → exit 3, geen instantie; een niet-claude-proces met dezelfde tekst telt niet
STATE=8; draai vreemd PS_FIXTURE="$TMP/ps-vreemd"
if [ "$RC" -eq 3 ] && niet_gestart; then ok "vreemde bot: exit 3, geen instantie"; else fout "vreemde bot: exit $RC"; fi
STATE=9; draai geen-claude PS_FIXTURE="$TMP/ps-geen-claude"
if [ "$RC" -eq 0 ]; then ok "niet-claude met de tekst: geen vreemde bot"; else fout "niet-claude telt als vreemd (exit $RC)"; fi

# 7. token of spelregels ontbreken → exit 4, geen instantie
STATE=10; draai geen-token HERRIE_BOT_TOKENBESTAND="$TMP/secrets/weg.env"
if [ "$RC" -eq 4 ] && niet_gestart; then ok "geen tokenbestand: exit 4"; else fout "geen tokenbestand: exit $RC"; fi
STATE=11; draai leeg-token HERRIE_BOT_TOKENBESTAND="$TMP/secrets/leeg.env"
if [ "$RC" -eq 4 ] && niet_gestart; then ok "geen token in bestand: exit 4"; else fout "geen token in bestand: exit $RC"; fi
STATE=12; draai geen-spelregels HERRIE_BOT_SPELREGELS="$TMP/weg.md"
if [ "$RC" -eq 4 ] && niet_gestart; then ok "geen spelregels: exit 4"; else fout "geen spelregels: exit $RC"; fi

if [ "$FOUT" -eq 0 ]; then echo "GESLAAGD (bash $BASH_VERSION)"; exit 0; fi
echo "MISLUKT: $FOUT fout(en) (bash $BASH_VERSION)"; exit 1
