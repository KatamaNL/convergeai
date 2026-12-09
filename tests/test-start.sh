#!/usr/bin/env bash
# Test voor start.sh: de botmarker (dotfiles-claude issue-1601).
# start.sh draait met dezelfde bash als deze test ("$BASH"), dus:
#   /bin/bash tests/test-start.sh   toetst bash 3.2 (macOS)
#   bash tests/test-start.sh        toetst de bash in PATH
# Een claude-stub in PATH (symlink naar een script) schrijft zijn pid, de genormaliseerde
# lstart van die pid en zijn argv weg en stopt. Door exec is de pid van de stub die van start.sh.

ROOT=$(cd "$(dirname "$0")/.." && pwd)
START="$ROOT/start.sh"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/test-start.XXXXXX") || exit 1
opruimen() { case "$TMP" in */test-start.*) rm -rf "$TMP" ;; esac; }
trap opruimen EXIT

REAL_PS=$(command -v ps)
FOUT=0
ok()   { printf 'ok    %s\n' "$1"; }
fout() { printf 'FOUT  %s\n' "$1"; FOUT=$((FOUT + 1)); }

# claude-stub: script plus symlink met de naam claude.
mkdir -p "$TMP/stub" "$TMP/psstub" "$TMP/home"
cat > "$TMP/stub/claude-stub.sh" <<'STUB'
#!/bin/sh
printf '%s\n' "$$" > "$STUB_OUT.pid"
TZ=UTC LC_ALL=C "$REAL_PS" -o lstart= -p $$ | tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//' > "$STUB_OUT.lstart"
: > "$STUB_OUT.argv"
for a in "$@"; do printf '%s\n' "$a" >> "$STUB_OUT.argv"; done
exit 0
STUB
chmod +x "$TMP/stub/claude-stub.sh"
ln -s "$TMP/stub/claude-stub.sh" "$TMP/stub/claude"

# ps-stub die altijd faalt.
printf '#!/bin/sh\nexit 1\n' > "$TMP/psstub/ps"
chmod +x "$TMP/psstub/ps"

VERWACHT_ARGV="$TMP/verwacht-argv"
VAST="--dangerously-load-development-channels plugin:convergeai@convergeai --permission-mode dontAsk --allowedTools mcp__plugin_convergeai_convergeai__*"
GUARD_JSON='{"hooks":{"PreToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"'"$ROOT"'/ops/kanaal-guard.sh","timeout":10,"onFailure":"block"}]}]}}'
# vast_argv: de vaste vlaggen plus de guard, één per regel
vast_argv() { (set -f; printf '%s\n' $VAST --settings "$GUARD_JSON"); }
(vast_argv; printf '%s\n' -- "een twee drie") > "$VERWACHT_ARGV"

# draai <naam> <marker> <PATH-voorvoegsel> [bash-opties...]
# Zet RC, OUT (prefix van de stub-uitvoer) en ERR (stderr-bestand).
draai() {
  local naam=$1 marker=$2 voor=$3
  shift 3
  OUT="$TMP/uit-$naam"
  ERR="$TMP/err-$naam"
  HOME="$TMP/home" STUB_OUT="$OUT" REAL_PS="$REAL_PS" CONVERGEAI_MARKER="$marker" \
    PATH="$voor$TMP/stub:$PATH" "$BASH" "$@" "$START" een "twee drie" 2> "$ERR"
  RC=$?
}

stub_gestart() {
  if [ "$RC" -eq 0 ] && [ -s "$OUT.pid" ] && cmp -s "$OUT.argv" "$VERWACHT_ARGV"; then
    ok "$1: stub gestart, exit 0, argv doorgegeven"
  else
    fout "$1: stub niet (goed) gestart (exit $RC, argv: $(tr '\n' '|' < "$OUT.argv" 2>/dev/null))"
  fi
}

stil() {
  if [ -s "$ERR" ]; then fout "$1: stderr niet leeg: $(cat "$ERR")"; else ok "$1: stderr leeg"; fi
}

# geen_marker <naam> <markermap of leeg> <markerpad>
geen_marker() {
  if [ -e "$3" ]; then fout "$1: marker bestaat toch"; else ok "$1: geen marker"; fi
  if [ -n "$2" ] && [ -d "$2" ] && [ -n "$(ls -A "$2" 2>/dev/null)" ]; then
    fout "$1: restanten in markermap: $(ls -A "$2" | tr '\n' ' ')"
  fi
}

# Elk geval: <label> <achtervoegsel> [bash-opties...]

# (a) geldige marker
geval_a() {
  local naam="$1 (a)" sfx=$2
  shift 2
  local dir="$TMP/a$sfx/state/convergeai"
  local mk="$dir/marker" dag_voor dag_na
  dag_voor=$(TZ=Europe/Amsterdam date +%F)
  draai "a$sfx" "$mk" "" "$@"
  dag_na=$(TZ=Europe/Amsterdam date +%F)
  stub_gestart "$naam"
  stil "$naam"
  if [ ! -f "$mk" ]; then fout "$naam: geen marker geschreven"; return; fi
  local regels velden pid ls dag
  regels=$(wc -l < "$mk" | tr -d ' ')
  velden=$(awk -F'\t' '{print NF}' "$mk")
  pid=$(cut -f1 "$mk"); ls=$(cut -f2 "$mk"); dag=$(cut -f3 "$mk")
  if [ "$regels" = 1 ] && [ "$velden" = 3 ]; then ok "$naam: marker heeft één regel met drie velden"
  else fout "$naam: marker heeft $regels regels, $velden velden"; fi
  if [ "$pid" = "$(cat "$OUT.pid")" ]; then ok "$naam: veld 1 = pid van de stub ($pid)"
  else fout "$naam: veld 1 '$pid' is niet de pid van de stub '$(cat "$OUT.pid")'"; fi
  if [ -n "$ls" ] && [ "$ls" = "$(cat "$OUT.lstart")" ]; then ok "$naam: veld 2 = lstart van de stub-pid ($ls)"
  else fout "$naam: veld 2 '$ls' is niet de lstart '$(cat "$OUT.lstart")'"; fi
  if [ "$dag" = "$dag_voor" ] || [ "$dag" = "$dag_na" ]; then ok "$naam: veld 3 = dag ($dag)"
  else fout "$naam: veld 3 '$dag' is niet $dag_voor"; fi
  if [ -z "$(ls -A "$dir" | grep -v '^marker$')" ]; then ok "$naam: geen tijdelijke bestanden over"
  else fout "$naam: restanten: $(ls -A "$dir" | tr '\n' ' ')"; fi
}

# (b) oudermap van de marker is een gewoon bestand: onschrijfbaar zonder chmod
geval_b() {
  local naam="$1 (b)" sfx=$2
  shift 2
  : > "$TMP/b$sfx-bestand"
  local mk="$TMP/b$sfx-bestand/convergeai/marker"
  draai "b$sfx" "$mk" "" "$@"
  stub_gestart "$naam"
  stil "$naam"
  geen_marker "$naam" "" "$mk"
}

# (c) ps faalt
geval_c() {
  local naam="$1 (c)" sfx=$2
  shift 2
  local dir="$TMP/c$sfx/state/convergeai"
  local mk="$dir/marker"
  draai "c$sfx" "$mk" "$TMP/psstub:" "$@"
  stub_gestart "$naam"
  stil "$naam"
  geen_marker "$naam" "$dir" "$mk"
}

# (e) argumentvorm: vlaggen vóór een losse --, de prompt erna; zonder prompt geen kale --
# arg_geval <naam> <verwacht-na-vast, één per regel> -- <args voor start.sh...>
arg_geval() {
  local naam="argv (e) $1" verwacht=$2 uit="$TMP/uit-e-$1"
  shift 3
  (vast_argv; [ -n "$verwacht" ] && printf '%s\n' "$verwacht") > "$uit.verwacht"
  HOME="$TMP/home" STUB_OUT="$uit" REAL_PS="$REAL_PS" CONVERGEAI_MARKER="$TMP/e-marker" \
    PATH="$TMP/stub:$PATH" "$BASH" "$START" "$@" 2> "$uit.err"
  if [ $? -eq 0 ] && cmp -s "$uit.argv" "$uit.verwacht"; then ok "$naam"
  else fout "$naam: argv $(tr '\n' '|' < "$uit.argv" 2>/dev/null), verwacht $(tr '\n' '|' < "$uit.verwacht")"; fi
}
NL='
'
arg_geval geen-args "" --
arg_geval alleen-prompt "--${NL}hallo wereld" -- "hallo wereld"
arg_geval meerdere-woorden "--${NL}een twee drie" -- een "twee drie"
arg_geval continue-zonder-streep "--continue" -- --continue
arg_geval resume-zonder-streep "--resume${NL}abc" -- --resume abc
arg_geval prompt-met-streepje "--${NL}-x is geen vlag" -- -- "-x is geen vlag"
arg_geval vlaggen-en-prompt "--tools${NL}ToolSearch${NL}--${NL}doe iets" -- --tools ToolSearch -- "doe iets"
arg_geval vlaggen-zonder-prompt "--tools${NL}ToolSearch" -- --tools ToolSearch --
arg_geval prompt-met-dubbelstreep "--model${NL}x${NL}--${NL}a -- b" -- --model x -- a -- b

# (f) guard uit: geen --settings
uit="$TMP/uit-f"
HOME="$TMP/home" STUB_OUT="$uit" REAL_PS="$REAL_PS" CONVERGEAI_MARKER="$TMP/f-marker" CONVERGEAI_GUARD=uit \
  PATH="$TMP/stub:$PATH" "$BASH" "$START" -- hoi 2> "$uit.err"
(set -f; printf '%s\n' $VAST -- hoi) > "$uit.verwacht"
if cmp -s "$uit.argv" "$uit.verwacht"; then ok "guard uit (f): geen --settings"
else fout "guard uit (f): argv $(tr '\n' '|' < "$uit.argv" 2>/dev/null)"; fi

# (g) guard die de zelftest niet doorstaat (laat alles door, of bestaat niet): exit 4, geen start
printf '#!/bin/bash\nexit 0\n' > "$TMP/guard-open.sh"; chmod +x "$TMP/guard-open.sh"
for g in "$TMP/guard-open.sh" "$TMP/bestaat-niet.sh" "$TMP/met spatie.sh"; do
  uit="$TMP/uit-g-$(basename "$g" | tr -c 'a-z\n' x)"
  HOME="$TMP/home" STUB_OUT="$uit" REAL_PS="$REAL_PS" CONVERGEAI_MARKER="$TMP/g-marker" CONVERGEAI_GUARD_PAD="$g" \
    PATH="$TMP/stub:$PATH" "$BASH" "$START" -- hoi 2> "$uit.err"
  rc=$?
  if [ "$rc" -eq 4 ] && [ ! -e "$uit.pid" ] && [ -s "$uit.err" ]; then ok "kapotte guard (g) $(basename "$g"): exit 4, niet gestart, melding"
  else fout "kapotte guard (g) $(basename "$g"): exit $rc, gestart: $([ -e "$uit.pid" ] && echo ja || echo nee)"; fi
done

echo "bash: $BASH ($BASH_VERSION)"
geval_a gewoon 1
geval_b gewoon 1
geval_c gewoon 1
# (d) dezelfde drie onder bash -e -o pipefail
geval_a "-e -o pipefail" 2 -e -o pipefail
geval_b "-e -o pipefail" 2 -e -o pipefail
geval_c "-e -o pipefail" 2 -e -o pipefail

if [ "$FOUT" -eq 0 ]; then
  echo "GESLAAGD (bash $BASH_VERSION)"
  exit 0
fi
echo "MISLUKT: $FOUT fout(en) (bash $BASH_VERSION)"
exit 1
