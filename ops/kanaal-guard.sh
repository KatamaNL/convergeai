#!/bin/bash
# PreToolUse-hook voor een convergeAI-bot (issue-3), standaard aan via start.sh: een gesloten allowlist. Door gaan alleen ToolSearch en de
# convergeAI-tools om het kanaal te lezen en erin te antwoorden; reply alleen zonder bijlagen, want
# reply(files) leest elk lokaal pad en zet het in Discord. Al het andere, ook onleesbare invoer, wordt
# geweigerd (deny-JSON, exit 0). Een fout in deze hook geeft exit 2 en blokkeert ook; start.sh zet
# onFailure "block", zodat een ontbrekend of hangend script de tool evenmin doorlaat.
weiger() {
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"convergeai-guard: alleen ToolSearch en de convergeAI-tools (reply zonder bijlagen)"}}\n'
  exit 0
}
oordeel=$(/usr/bin/python3 -I -c '
import json, sys
C = "mcp__plugin_convergeai_convergeai__"
TOEGESTAAN = {"fetch_messages", "reply", "react", "edit_message", "list_emojis", "create_thread"}
try:
    d = json.load(sys.stdin)
except Exception:
    print("nee"); sys.exit(0)
if not isinstance(d, dict):
    print("nee"); sys.exit(0)
naam = d.get("tool_name")
inv = d.get("tool_input", {})
if not isinstance(naam, str) or not isinstance(inv, dict):
    print("nee"); sys.exit(0)
if naam == "ToolSearch":
    print("ja"); sys.exit(0)
if naam.startswith(C) and naam[len(C):] in TOEGESTAAN:
    if naam == C + "reply" and inv.get("files") not in (None, []):
        print("nee"); sys.exit(0)
    print("ja"); sys.exit(0)
print("nee")
' 2>/dev/null) || exit 2
case "$oordeel" in
  ja) exit 0 ;;
  nee) weiger ;;
  *) exit 2 ;;
esac
