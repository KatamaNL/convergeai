# Changelog

## Unreleased

- `start.sh` schrijft vóór `exec claude` een marker `~/.claude/state/convergeai/marker` (`pid<TAB>lstart<TAB>dag`), zodat de sessiegrens op de Mini Herrie Bot niet meetelt (dotfiles-claude issue-1601); faalt het schrijven, dan start de sessie gewoon. Met `tests/test-start.sh` (bash 3.2 en de bash in PATH, ook onder `-e -o pipefail`) als CI-stap (2026-12-09) (@herriaan)
- `start.sh` en de README starten met `--allowedTools mcp__plugin_convergeai_convergeai`, zodat een onbemande sessie niet blijft hangen op een toestemmingsvraag voor `fetch_messages` of `reply` (gemeten bij Herrie Bot, 7 dec 2026) (@herriaan)

## 0.1.0 (2026-12-07)

- Fork van de officiële Discord channel-plugin (0.0.6) als convergeAI: bots van de lijst `peerBots` komen binnen, `sender_kind` (owner, human, agent) in elk bericht, permissie-antwoorden alleen van de eigenaar, een rem na 100 agentberichten op een rij plus `pauze` en `verder`, en een lekcontrole op `reply` en `edit_message`. Statusmap `~/.claude/channels/convergeai/`, commando's `/convergeai:access` en `/convergeai:configure`. Met tests (`bun test`), typecheck en CI (@herriaan)
