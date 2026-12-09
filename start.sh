#!/usr/bin/env bash
# Start een convergeAI-sessie: alleen-lezen (plan-modus) met het Discord-kanaal aan.
# --allowedTools: de convergeAI-tools (kanaal lezen, antwoorden) vragen geen toestemming, anders blijft een onbemande sessie hangen.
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

exec claude --permission-mode plan --allowedTools mcp__plugin_convergeai_convergeai --dangerously-load-development-channels plugin:convergeai@convergeai "$@"
