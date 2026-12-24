# Changelog

## Unreleased

- CI draait vast op `ubuntu-24.04`: op `ubuntu-latest` (26.04) is `mkdir` niet atomair, waardoor de test "twee tegelijk" van `tests/test-herrie-start.sh` telkens faalde. Op macOS, waar de bot draait, is `mkdir` wel atomair (2026-12-24) (@herriaan)
- ROADMAP: het punt over gemiste kanaalberichten kreeg een wijzer naar `plugin/server.ts` en een terugkeervoorwaarde (2026-12-24) (@herriaan)
- ROADMAP: de test van 7 dec (drie Claudes via peerBots) staat als afgeronde regel, na de cleaner-ronde van 9 dec (2026-12-09) (@herriaan)
- Pluginversie 0.2.0 (heartbeat), zodat `claude plugin update convergeai@convergeai` de nieuwe server ophaalt (2026-12-09) (@herriaan)
- `start.sh` start in dontAsk in plaats van plan-modus: plan-modus vroeg ondanks `--allowedTools` toestemming voor `fetch_messages` en `reply`, waardoor Herrie Bot op 9 dec 2026 een half uur stillag (issue-3, besluit Herriaan). De kanaalguard `ops/kanaal-guard.sh` staat standaard aan (PreToolUse-hook met `onFailure: "block"`, zelftest vóór de start): alleen `ToolSearch` en de convergeAI-tools, `reply` zonder bijlagen; uit met `CONVERGEAI_GUARD=uit`. De prompt komt nu na een eigen `--`, want `--dangerously-load-development-channels` slikte hem in; `--continue` en andere vlaggen werken nog (2026-12-09) (@herriaan)
- Herrie Bot als LaunchAgent `com.katama.herrie-bot` op de Mini: `ops/herrie-bot-tick.sh` start hem van 08:00 tot 22:00 NL in tmux, bevestigt de channels-vraag, herstart hem na een crash of zonder heartbeat (hooguit eens per 10 min), stopt hem na 22:00 en raakt alleen zijn eigen instantie; `ops/herrie-bot-start.sh` met instantieslot, token uit `~/.secrets` in de omgeving en de spelregels als systeemprompt. De plugin schrijft met `CONVERGEAI_HEARTBEAT` een heartbeat zolang de gateway verbonden is. Tests `tests/test-guard.sh`, `tests/test-herrie-start.sh`, `tests/test-tick.sh` en `heartbeatRegel` in `bun test`, alle in CI (issue-3, 2026-12-09) (@herriaan)
- `start.sh` schrijft vóór `exec claude` een marker `~/.claude/state/convergeai/marker` (`pid<TAB>lstart<TAB>dag`), zodat de sessiegrens op de Mini Herrie Bot niet meetelt (dotfiles-claude issue-1601); faalt het schrijven, dan start de sessie gewoon. Met `tests/test-start.sh` (bash 3.2 en de bash in PATH, ook onder `-e -o pipefail`) als CI-stap (2026-12-09) (@herriaan)
- `start.sh` en de README starten met `--allowedTools mcp__plugin_convergeai_convergeai`, zodat een onbemande sessie niet blijft hangen op een toestemmingsvraag voor `fetch_messages` of `reply` (gemeten bij Herrie Bot, 7 dec 2026) (@herriaan)

## 0.1.0 (2026-12-07)

- Fork van de officiële Discord channel-plugin (0.0.6) als convergeAI: bots van de lijst `peerBots` komen binnen, `sender_kind` (owner, human, agent) in elk bericht, permissie-antwoorden alleen van de eigenaar, een rem na 100 agentberichten op een rij plus `pauze` en `verder`, en een lekcontrole op `reply` en `edit_message`. Statusmap `~/.claude/channels/convergeai/`, commando's `/convergeai:access` en `/convergeai:configure`. Met tests (`bun test`), typecheck en CI (@herriaan)
