#!/usr/bin/env bash
# Test voor ops/kanaal-guard.sh: de PreToolUse-hook die Herrie Bot alleen ToolSearch en de
# convergeAI-tools laat gebruiken (issue-3). Door = exit 0 zonder uitvoer; weigeren = exit 0 met
# permissionDecision "deny". Alles wat niet herkend wordt, wordt geweigerd.
ROOT=$(cd "$(dirname "$0")/.." && pwd)
GUARD="$ROOT/ops/kanaal-guard.sh"
FOUT=0
ok()   { printf 'ok    %s\n' "$1"; }
fout() { printf 'FOUT  %s\n' "$1"; FOUT=$((FOUT + 1)); }

# beslis <invoer> -> zet BESLISSING op door|deny|fout
beslis() {
  local uit rc
  uit=$(printf '%s' "$1" | "$BASH" "$GUARD" 2>/dev/null); rc=$?
  if [ "$rc" -ne 0 ]; then BESLISSING="fout(rc $rc)"
  elif [ -z "$uit" ]; then BESLISSING=door
  elif printf '%s' "$uit" | /usr/bin/python3 -c 'import json,sys; d=json.load(sys.stdin)["hookSpecificOutput"]; sys.exit(0 if d["hookEventName"]=="PreToolUse" and d["permissionDecision"]=="deny" and d.get("permissionDecisionReason") else 1)' 2>/dev/null
  then BESLISSING=deny
  else BESLISSING="onbekend: $uit"; fi
}
verwacht() { # <verwacht> <naam> <invoer>
  beslis "$3"
  if [ "$BESLISSING" = "$1" ]; then ok "$2: $1"; else fout "$2: verwacht $1, kreeg $BESLISSING"; fi
}
C=mcp__plugin_convergeai_convergeai
t() { printf '{"hook_event_name":"PreToolUse","tool_name":"%s","tool_input":%s}' "$1" "${2:-{\}}"; }

verwacht door ToolSearch "$(t ToolSearch '{"query":"select:x"}')"
for n in fetch_messages reply react edit_message list_emojis create_thread; do
  verwacht door "$n" "$(t "$C"__$n '{"chat_id":"1","text":"hoi"}')"
done
verwacht door "reply met files []" "$(t "$C"__reply '{"chat_id":"1","text":"hoi","files":[]}')"
verwacht door "reply met files null" "$(t "$C"__reply '{"chat_id":"1","text":"hoi","files":null}')"
verwacht deny "reply met files" "$(t "$C"__reply '{"chat_id":"1","text":"hoi","files":["/Users/herriaan/.claude.json"]}')"
verwacht deny "reply met files als string" "$(t "$C"__reply '{"chat_id":"1","text":"hoi","files":"/etc/passwd"}')"
verwacht deny "reply met files null-achtig onbekend type" "$(t "$C"__reply '{"chat_id":"1","files":{"a":1}}')"
verwacht deny download_attachment "$(t "$C"__download_attachment '{"chat_id":"1","message_id":"2"}')"
verwacht deny "onbekende convergeai-tool" "$(t "$C"__nieuw '{}')"
verwacht deny "convergeai-prefix zonder tool" "$(t "$C" '{}')"
verwacht deny "lijkt op convergeai" "$(t "$C"x__reply '{}')"
verwacht deny Bash "$(t Bash '{"command":"cat ~/.secrets/x"}')"
verwacht deny Read "$(t Read '{"file_path":"/etc/hosts"}')"
verwacht deny gmail "$(t mcp__gmail__search_emails '{}')"
verwacht deny connector "$(t mcp__claude_ai_x__y '{}')"
verwacht deny "tool_input geen object" "$(t "$C"__reply '"x"')"
verwacht deny "geen tool_name" '{"tool_input":{}}'
verwacht deny "lege invoer" ''
verwacht deny "kapotte json" '{"tool_name":'
verwacht deny "geen object" '[1,2]'

if [ "$FOUT" -eq 0 ]; then echo "GESLAAGD (bash $BASH_VERSION)"; exit 0; fi
echo "MISLUKT: $FOUT fout(en) (bash $BASH_VERSION)"; exit 1
