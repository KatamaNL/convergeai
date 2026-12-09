# Plan issue-3: Herrie Bot als LaunchAgent in werktijd, zonder toestemmingsvraag (v3)

Issue KatamaNL/convergeai#3 (besluit Herriaan 9 dec 2026). Herrie Bot moet tussen 08:00 en 22:00 NL
zelf reageren in #claude-code, onbemand. v3 verwerkt auditronde 1 en 2 (§9).

## 0. Diagnose (bewijs)

Transcript van de draaiende bot (`4706d39c`, Claude Code 2.1.339, gestart met
`--permission-mode plan --allowedTools mcp__plugin_convergeai_convergeai`):
- de eerste `fetch_messages` (tool_use 09:21:35 UTC) kreeg pas om 09:51:49 een resultaat: dertig
  minuten op een toestemmingsvraag; drie latere calls werden afgewezen;
- na Herriaans "doe gewoon automode" (09:52:49) liepen `fetch_messages` en `reply` direct.

Plan mode laat een tool die niet als alleen-lezen gemarkeerd is niet zonder vraag door, ook niet met
een allow-regel. **Besluit Herriaan (9 dec 2026, keuzevenster in de sessie): `dontAsk`**, met als
toelichting in de vraag: alleen de convergeAI-tools plus de spelregels, al het andere stil geweigerd.

Tweede fout in `start.sh` (gemeten): zonder `--` leest Claude Code de prompt als waarde van
`--dangerously-load-development-channels` (`"…" was read as a value of
--dangerously-load-development-channels, not as a prompt`). De startinstructie kwam nooit aan.

## 1. Metingen (9 dec 2026, Mini, Claude Code 2.1.339, bash 3.2.57)

1. `claude -p --permission-mode dontAsk --tools ToolSearch …`: init `permissionMode dontAsk`,
   ingebouwde tools alleen `ToolSearch`.
2. **PreToolUse-hook via `--settings` is een gesloten allowlist**: met `--allowedTools
   'mcp__context7__*' mcp__brain__zoek` en een hook die alleen `ToolSearch|mcp__context7__*`
   doorlaat, slaagde context7 en kreeg `mcp__brain__zoek` "herrie-bot: alleen convergeAI-tools".
   De hook wint dus van elke allow-regel, ook geërfde uit `~/.claude/settings.json` (486) en de
   projectsettings (319), en van servers uit plugins, connectors of managed settings.
3. Interactieve start (tijdelijk tmux-venster, zonder token): de dialoog `WARNING: Loading
   development channels` met `❯ 1. I am using this for local development` en `Enter to confirm`.
   Na één Enter: prompt, statusregel `don't ask on`. Docs: met `-p` negeert Claude Code de vlag, dus
   alleen een interactieve start bewijst de echte route.
4. `tmux new-window "exec /bin/bash -c 'exec sleep 30'"`: `pane_pid` = pid van het eindproces.
6. `onFailure: "block"` op de hook met een niet-bestaand scriptpad: de tool wordt geblokkeerd
   (`failed; blocking because onFailure is "block"`).
7. Interactief (tijdelijk venster, zonder token): `--append-system-prompt-file` komt in de context
   (codewoord uit het bestand werd genoemd) en de guard-hook weigert `mcp__brain__zoek` ook daar.
5. De plugin draait als kindproces van de bot: `bun run --cwd
   ~/.claude/plugins/cache/convergeai/convergeai/<versie> … start`. Zonder `DISCORD_BOT_TOKEN`
   stopt hij (`server.ts` r.67-73); `~/.claude/channels/convergeai/.env` bestaat niet, het token
   komt uit `~/.secrets/discord-drie-chat.env` (bevat alleen die ene variabele).

## 2. `start.sh` (gedeeld met Ruben en Stijn): bugfix plus veilige standaard

- `--permission-mode plan` → `dontAsk`, allow `mcp__plugin_convergeai_convergeai__*`.
- **Kanaalguard standaard aan** (`ops/kanaal-guard.sh`, §3) via `--settings` met `onFailure: "block"`:
  dontAsk zou anders ieders eigen allow-regels zonder vraag laten lopen in een bot die berichten van
  derden leest (Fable r2). Uit met `CONVERGEAI_GUARD=uit` (README: alleen als je weet wat je eigen
  allow-regels toestaan). Vóór de exec een zelftest: guard met een `Bash`-invoer moet deny geven en
  met `fetch_messages` door; faalt dat → exit 4, geen start.
- Argumenten: alles vóór een losse `--` zijn claude-vlaggen, alles erna de prompt. Zonder `--`:
  begint het eerste argument met `-`, dan zijn alle argumenten vlaggen (`--continue`, `--resume <id>`
  blijven werken), anders is alles de prompt. Meerdere promptargumenten worden met spaties tot één
  prompt. De prompt komt altijd na een eigen `--`; zonder prompt geen kale `--`.
- Marker (sessiegrens, PR 4) ongewijzigd; die is geen eigenaarschap (zie §3 instantie).

## 3. Herrie Bot-vorm in `ops/`

**`ops/kanaal-guard.sh`** (PreToolUse-hook, bash + `/usr/bin/python3 -I`): door (exit 0, geen
uitvoer) alleen `ToolSearch` en
`mcp__plugin_convergeai_convergeai__{fetch_messages,reply,react,edit_message,list_emojis,create_thread}`;
`reply` alleen met `files` afwezig, `null` of `[]` (`reply(files)` leest elk lokaal pad).
Al het andere: deny-JSON met exit 0; een interne fout: exit 2 (blokkeert). Ontbrekend of hangend
script blokkeert via `onFailure: "block"` (meting 1.6), `timeout` 10 s.

**Plugin-heartbeat** (opt-in): staat `CONVERGEAI_HEARTBEAT=<pad>` in de omgeving, dan schrijft
`server.ts` elke 30 s `<epoch-ms> <pid> <ping-ms>` naar dat pad, alleen als `client.isReady()` en de
gateway-ping ≥ 0. Pure functie `heartbeatRegel` in `logic.ts` met bun-tests. Zonder de variabele:
niets (Ruben en Stijn merken het niet).

**`ops/herrie-bot-start.sh`** (geen argumenten, absolute paden, `set -u`, geen tracing):
1. PATH/HOME/LANG expliciet; `cd /Users/herriaan/projects/katama` (vertrouwde map).
2. Buiten 08:00-22:00 NL → exit 5 (geen start na 22:00, ook niet via een late tik).
3. **Instantie = slot**: `mkdir ~/.claude/state/convergeai/herrie-bot.instantie`; daarin `eigenaar`
   = `pid<TAB>lstart` van deze shell, die via exec de bot wordt. Bestaat de map: eigenaar levend (pid
   met die lstart, comm `bash` of `claude`) → exit 3. Eigenaar dood: overname via `mv` naar een
   unieke naam, daarna controleren dat de verplaatste `eigenaar` de dode is (anders terugzetten en
   exit 3), dan opnieuw `mkdir`; faalt die → exit 3. Geen overname op leeftijd. Schrijven van
   `eigenaar` faalt → map weg, exit 4. Het slot leeft zo lang als de bot.
4. `vreemd` (§4) niet leeg → exit 3.
5. Token (`set -a; . ~/.secrets/discord-drie-chat.env; set +a`) en spelregels leesbaar, anders
   exit 4 (instantiemap weg). `CONVERGEAI_HEARTBEAT=<instantiemap>/heartbeat`.
6. `exec /bin/bash <repo>/start.sh --tools ToolSearch --append-system-prompt-file <spelregels> --
   "$(cat <repo>/ops/startinstructie.txt)"` (guard komt uit `start.sh`).

`<repo>` = `/Users/herriaan/projects/tools/convergeai` (hoofdcheckout op main). Gevolg (bekend bij
het besluit): de bot kan niets anders lezen of narekenen.

**`ops/startinstructie.txt`**, **`ops/com.katama.herrie-bot.plist`**: als in v2 (`StartInterval 60`,
geen RunAtLoad/KeepAlive, absolute paden, log in `~/Library/Logs/katama/herrie-bot.log`).

## 4. De tik (`ops/herrie-bot-tick.sh`)

Testbaar met stubs (`tmux`, `ps`, `kill`, `sleep` via PATH; `HERRIE_BOT_NU=HHMM` gevalideerd,
`HERRIE_BOT_EPOCH`, state-map via env). `t=$((10#$HHMM))`, binnen = `800 <= t < 2200`.
- `instantie`: pid en lstart uit `herrie-bot.instantie/eigenaar`, geldig als `ps` comm `claude` met
  die lstart geeft. Alleen deze bot wordt ooit gestopt of krijgt toetsen.
- `vreemd`: andere processen met comm `claude` en `plugin:convergeai@convergeai` in de args.
- `pane`: de pane met `pane_pid` = instantie-pid, vlak vóór elke `send-keys` opnieuw opgezocht.
- `gezond`: `heartbeat` jonger dan 120 s en jonger dan de instantie.
- Staat per instantie (bestanden in de instantiemap, dus weg met de instantie): `gestart` (epoch),
  `enter` (dialoog al bevestigd), `ongezond` (teller), `stop-begin`.

Per tik onder een tikslot (mkdir met eigenaar-pid, overname alleen als die pid dood is, `trap EXIT`):
1. **Binnen het venster**
   - Instantie jonger dan 3 min, nog geen `enter`, pane gevonden, en de laatste 15 regels van de pane
     tonen de dialoog: één `send-keys -t <pane_id> Enter`, `enter` zetten.
   - Instantie met `stop-begin`: stoproute (een begonnen stop loopt af).
   - Instantie ouder dan 3 min: gezond → `ongezond` = 0; anders +1, bij 3 → stoproute.
   - Geen instantie maar wel `vreemd`: log (elke tik één regel), geen start.
   - Geen instantie en geen `vreemd`: geen tmux-sessie → log; `laatste-start` (state-map) jonger dan
     10 min en niet in de toekomst → log; anders `tmux new-window -d -t Katama-algemeen -n convergeai
     -c /Users/herriaan/projects/katama "exec /bin/bash <repo>/ops/herrie-bot-start.sh"` en
     `laatste-start` = nu. `herrie-bot-tick.sh --reset` wist `laatste-start`.
2. **Buiten het venster**: instantie aanwezig → stoproute. `vreemd` → log.
3. **Stoproute** (alleen de instantie): geen `stop-begin` → zetten; pane gevonden → `Escape`, 1 s,
   `/exit` Enter. Na 60 s nog levend → `kill -TERM` (pid+lstart opnieuw geverifieerd); na 120 s →
   `kill -KILL` (opnieuw geverifieerd). Weg → instantiemap opgeruimd door de tik.
   Grens: om 22:00-22:01 begint het stoppen, uiterlijk rond 22:03 is het proces weg. Die uitloop van
   hooguit drie minuten is bewust (issue: "stopt om 22:00 zoals `stop-om-8.sh`", dat ook alleen
   `/exit` stuurde).

Elke actie één logregel (NL-tijd, actie, pid/pane, reden); nooit omgeving of tokens.

## 5. Tests eerst (rood)

- `tests/test-start.sh`: argv (dontAsk, wildcard-allow, channels vooraan, `--settings` met de guard en
  `onFailure: "block"`, `--` vóór de prompt), argumentvormen (`--continue`, vlaggen + prompt, alleen
  prompt, meerdere promptwoorden, zonder prompt geen kale `--`), `CONVERGEAI_GUARD=uit`, kapotte guard
  → exit 4 zonder start; markergevallen a-d blijven.
- `tests/test-guard.sh`: per tool-JSON de beslissing, `files` afwezig/null/[] door, elk ander type
  deny, kapotte invoer deny.
- `plugin/logic.test.ts`: `heartbeatRegel` (niet ready → null, ping < 0 → null, anders de regel).
- `tests/test-herrie-start.sh`: buiten venster exit 5; levende eigenaar exit 3; dode eigenaar →
  overname; twee gelijktijdige starters → precies één start; vreemd → exit 3; geen token → exit 4 en
  geen instantiemap; argv en env van de `start.sh`-stub (token in env, niet in argv).
- `tests/test-tick.sh`: grenzen 0759/0800/0930/2159/2200/0000; start met exact het verwachte
  commando; backoff, toekomstige `laatste-start`, `--reset`; Enter alleen eerste 3 min, één keer, op
  het pane van de instantie; geciteerde dialoog na 3 min → geen Enter; heartbeat vers/oud, drie
  ongezonde tikken → stoproute; buiten → Escape + /exit naar het juiste pane (niet een ander pane in
  het venster); /exit genegeerd → TERM na 60 s, KILL na 120 s; nieuwe instantie erft geen
  `stop-begin`; vreemd → alleen log; neptoken komt in geen stub-aanroep of logregel voor.
- CI: de scripts met `working-directory: .`.

## 6. Echte runs (G5)

1. Vóór de merge, zonder token (plugin faalt, geen Discord-effecten): de echte `start.sh` met de
   echte guard via `-p` en `--allowedTools mcp__brain__zoek`: de aanroep geeft de guard-weigering.
   (Uitkomst 9 dec: geweigerd. De init-lijst toont alle MCP-tools; die bestaan, de guard is de grens.)
   Afwijking van §4: de tik bevestigt de dialoog bij de volgende tik in plaats van 30 s te pollen.
2. Na de merge, **met akkoord van Herriaan vóór het laden van de plist** (de tik stopt om 22:00 ook
   zijn handgestarte bot, pid 80869): de handbot netjes stoppen (zijn venster); `pgrep -f
   stop-om-8.sh` (een slapende timer zou de nieuwe bot stoppen; alleen als hij er is, met akkoord
   weg); `mkdir -p ~/Library/Logs/katama`; `plutil -lint`; `launchctl bootstrap gui/$(id -u)
   ~/Library/LaunchAgents/com.katama.herrie-bot.plist` (eerste installatie; `launchagent-herlaad.sh`
   weigert een niet geladen agent). Bewijs: tik-log met start en Enter op de dialoog, marker met de
   nieuwe pid, `ps` met de nieuwe vlaggen, bun-kind, en in het nieuwe bottranscript
   `fetch_messages` met resultaat binnen seconden; heartbeat vers.

## 7. Classifierregel en docs

dotfiles-claude `config/automode.json` r.102 noemt het oude plan-commando. Voorstel-PR met de nieuwe
route (dontAsk, guard-hook, `ops/herrie-bot-start.sh`, de LaunchAgent, Enter op de channels-dialoog in
het eigen botvenster); Herriaan past hem toe met `automode-sync.py --apply`. README-runbook
(installeren, logs, stoppen, terugweg), CHANGELOG, ROADMAP.

## 8. Terugweg

`launchctl bootout gui/$(id -u)/com.katama.herrie-bot` (vraagt akkoord van Herriaan), plist weg,
markerbot stoppen zoals in §4 stap 2, PR reverten.

## 9. Auditlog

Ronde 1 (Codex en Fable, beide NIET AKKOORD), verwerkt:
- deny-lijst niet gesloten → vervangen door de guard-hook (meting 1.2);
- `reply(files)` als leesroute → guard weigert `files` en `download_attachment`;
- channels-dialoog bij interactieve start → tik bevestigt hem (meting 1.3);
- geen atomaire start, handstart zonder marker → startslot plus `vreemd` via procesargs;
- stopdoel niet gekoppeld → pane via `pane_pid` = markerpid, TERM/KILL-escalatie, interval 60 s;
- marker ≠ werkende bot → `gezond` via het bun-kind;
- `respawn-pane -k` kan vreemd werk vernietigen → vervallen, altijd een nieuw venster;
- eerste installatie → `launchctl bootstrap`, akkoord vóór het laden;
- relatieve paden en paneomgeving → `herrie-bot-start.sh` met absolute paden en eigen PATH;
- `start.sh` gedeeld → alleen de bugfix, de rest in `ops/`;
- octaal → `10#`; slapende `stop-om-8.sh` → check bij uitrol; G5 tegenstrijdig → herschreven.

Verworpen: geschiedenis zonder afzendermetadata (Codex 9). Het kanaal is privé (drie mensen en hun
bots) en de bot kan na deze wijziging alleen tekst in dat kanaal zetten; de spelregels blijven gelden.
Ook verworpen: context uit `~/projects/katama` (CLAUDE.md, MEMORY.md): bestaande situatie, en zonder
leestools of andere servers is er geen route naar meer. De 61 geweigerde MCP-servers starten nog wel
(zonder bruikbare tools): geheugen, geen toegang; bestaande situatie.

Ronde 2 (Codex en Fable, beide NIET AKKOORD) plus eigen check:
- guard faalt open als het script niet start → `onFailure: "block"`, gemeten (1.6): nam de blocker
  van beide weg; interne fout exit 2; zelftest vóór de start;
- gedeelde marker ≠ eigenaarschap, slot op leeftijd → instantiemap met eigenaar-pid als slot, alleen
  overname bij een dode eigenaar, via `mv` met controle;
- `start.sh` op dontAsk raakt Ruben en Stijn → guard standaard aan in `start.sh`;
- `--continue`/`--resume` zonder `--` → vlaggen als het eerste argument met `-` begint;
- Enter op geciteerde dialoogtekst → alleen eerste 3 min, één keer per instantie, laatste 15 regels;
- `stop-begin` en tellers niet aan een instantie gekoppeld → staat in de instantiemap;
- `gezond` meet alleen een proces → heartbeat van de plugin bij `isReady()` en ping ≥ 0; drie
  ongezonde tikken nodig;
- backoff na een mislukte poging → begrensd (toekomst genegeerd) plus `--reset`;
- stopdeadline → expliciete uitloop van hooguit 3 min (gekozen), geen start en geen Enter na 22:00;
- `--append-system-prompt-file` interactief → gemeten (1.7).
Verworpen: (Codex 9) geschiedenis zonder afzendermetadata. Geaccepteerd gevolg, beschreven: via een
toegestane tool kan de bot in de toegestane chats tekst plaatsen, reageren, eigen berichten wijzigen
en threads openen, en daarbij context citeren die al geladen is (de user-CLAUDE.md en, met cwd
`~/projects/katama`, de project-CLAUDE.md en MEMORY.md met klantnamen). Dat is de situatie sinds
7 dec; de spelregels gelden en de afzender staat in de live meldingen. Herstel van de metadata in
`fetch_messages` gaat als ROADMAP-item mee. (Fable 4) melding bij een crashlus of een hangend vreemd
proces: er is geen meldscript voor launchd-jobs; de tik logt, en een melding via Gerrit wordt een
ROADMAP-item met pad `ops/herrie-bot-tick.sh`.
