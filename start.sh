#!/usr/bin/env bash
# Start een convergeAI-sessie: alleen-lezen (plan-modus) met het Discord-kanaal aan.
# Gebruik vanuit je gewone werkmap, zodat je eigen setup laadt.
exec claude --permission-mode plan --allowedTools mcp__plugin_convergeai_convergeai --dangerously-load-development-channels plugin:convergeai@convergeai "$@"
