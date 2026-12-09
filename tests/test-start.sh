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
printf '%s\n' --permission-mode plan --allowedTools mcp__plugin_convergeai_convergeai \
  --dangerously-load-development-channels plugin:convergeai@convergeai een "twee drie" > "$VERWACHT_ARGV"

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
