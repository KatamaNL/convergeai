#!/usr/bin/env bash
# Start een convergeAI-sessie met het Discord-kanaal aan, in dontAsk-modus: de convergeAI-tools (kanaal lezen,
# antwoorden) mogen zonder vraag, al het andere alleen met je eigen allow-regels en verder stil geweigerd.
# Plan-modus kon niet: die vraagt toestemming voor elke tool die niet alleen-lezen is, ook met een allow-regel,
# en dan blijft een onbemande sessie hangen (issue-3).
# Gebruik vanuit je gewone werkmap, zodat je eigen setup laadt.
# Vóór exec schrijft schrijf_marker pid, starttijd en dag naar ~/.claude/state/convergeai/marker, zodat de sessiegrens op de Mini de bot niet meetelt (dotfiles-claude issue-1601); faalt dat, dan start de sessie gewoon.

schrijf_marker() {
  local mk="${CONVERGEAI_MARKER:-$HOME/.claude/state/convergeai/marker}" ls_ t
  mkdir -p "${mk%/*}" 2>/dev/null || return 0
  ls_=$(TZ=UTC LC_ALL=C ps -o lstart= -p $$ 2>/dev/null | tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//') || return 0
  [ -n "$ls_" ] || return 0
  t=$(mktemp "$mk.nieuw.XXXXXX" 2>/dev/null) || return 0
  if printf '%s\t%s\t%s\n' "$$" "$ls_" "$(TZ=Europe/Amsterdam date +%F)" > "$t" 2>/dev/null; then
    mv -f "$t" "$mk" 2>/dev/null || rm -f "$t" 2>/dev/null
  else
    rm -f "$t" 2>/dev/null
  fi
  return 0
}
schrijf_marker 2>/dev/null || true

# Kanaalguard (ops/kanaal-guard.sh), standaard aan: een PreToolUse-hook die alleen ToolSearch en de
# convergeAI-tools doorlaat. Zonder guard zou dontAsk al je eigen allow-regels zonder vraag laten lopen
# in een sessie die berichten van anderen leest. Uit met CONVERGEAI_GUARD=uit. onFailure "block": een
# ontbrekend of hangend guardscript blokkeert de tool in plaats van hem door te laten.
guard_vlaggen=()
if [ "${CONVERGEAI_GUARD:-aan}" != "uit" ]; then
  guard="${CONVERGEAI_GUARD_PAD:-$(cd "$(dirname "$0")" && pwd)/ops/kanaal-guard.sh}"
  case "$guard" in
    *[!A-Za-z0-9/._-]*) echo "start.sh: guardpad bevat tekens die niet in een hookcommando passen: $guard" >&2; exit 4 ;;
  esac
  # Zelftest: Bash moet geweigerd worden, fetch_messages doorgelaten.
  weigering=$(printf '{"tool_name":"Bash","tool_input":{"command":"true"}}' | "$guard" 2>/dev/null)
  doorlaat_rc=0
  doorlaat=$(printf '{"tool_name":"mcp__plugin_convergeai_convergeai__fetch_messages","tool_input":{}}' | "$guard" 2>/dev/null) || doorlaat_rc=$?
  case "$weigering" in
    *'"permissionDecision":"deny"'*) ;;
    *) echo "start.sh: kanaalguard $guard weigert Bash niet; sessie niet gestart" >&2; exit 4 ;;
  esac
  if [ "$doorlaat_rc" -ne 0 ] || [ -n "$doorlaat" ]; then
    echo "start.sh: kanaalguard $guard laat fetch_messages niet door; sessie niet gestart" >&2; exit 4
  fi
  guard_vlaggen=(--settings '{"hooks":{"PreToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"'"$guard"'","timeout":10,"onFailure":"block"}]}]}}')
fi

# Argumenten: alles vóór een losse -- zijn claude-vlaggen, alles erna is de prompt. Zonder --: begint
# het eerste argument met -, dan zijn alle argumenten vlaggen (--continue, --resume <id>), anders is
# alles de prompt. Meerdere promptwoorden worden één prompt. De prompt komt altijd na een eigen --,
# anders slikt --dangerously-load-development-channels hem in.
vlaggen=()
prompt=""
heeft_streep=0
for a in "$@"; do [ "$a" = "--" ] && { heeft_streep=1; break; }; done
if [ "$heeft_streep" = 1 ]; then
  while [ "$1" != "--" ]; do vlaggen+=("$1"); shift; done
  shift
  prompt="$*"
elif [ "$#" -gt 0 ] && [ "${1#-}" != "$1" ]; then
  vlaggen=("$@")
else
  prompt="$*"
fi
set -- --dangerously-load-development-channels plugin:convergeai@convergeai \
  --permission-mode dontAsk --allowedTools 'mcp__plugin_convergeai_convergeai__*'
[ "${#guard_vlaggen[@]}" -gt 0 ] && set -- "$@" "${guard_vlaggen[@]}"
[ "${#vlaggen[@]}" -gt 0 ] && set -- "$@" "${vlaggen[@]}"
[ -n "$prompt" ] && set -- "$@" -- "$prompt"
exec claude "$@"
