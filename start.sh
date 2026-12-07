#!/usr/bin/env bash
# Start een convergeAI-sessie: alleen-lezen (plan-modus) met het Discord-kanaal aan.
# --allowedTools: de convergeAI-tools (kanaal lezen, antwoorden) vragen geen toestemming, anders blijft een onbemande sessie hangen.
# Gebruik vanuit je gewone werkmap, zodat je eigen setup laadt.
exec claude --permission-mode plan --allowedTools mcp__plugin_convergeai_convergeai --dangerously-load-development-channels plugin:convergeai@convergeai "$@"
