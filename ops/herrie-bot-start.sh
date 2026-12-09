#!/bin/bash
# Start Herrie Bot (issue-3): de vorm voor de Mini van Herriaan, aangeroepen door ops/herrie-bot-tick.sh
# in een eigen tmux-venster. Geen argumenten. Exitcodes: 3 er draait al een bot (of een start is
# bezig), 4 iets ontbreekt (token, spelregels, startinstructie, map), 5 buiten 08:00-22:00 NL.
# Het instantieslot (herrie-bot.instantie) hoort bij deze pid; via exec wordt die pid de bot, dus het
# slot leeft zo lang als de bot. Het token komt uit het bestand in de omgeving, nooit in argv of log.
set -u
REPO="${HERRIE_BOT_REPO:-/Users/herriaan/projects/tools/convergeai}"
export PATH="${HERRIE_BOT_PATH_VOOR:-}/Users/herriaan/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
export HOME="${HOME:-/Users/herriaan}"
export LANG="${LANG:-en_US.UTF-8}"
# shellcheck source=herrie-bot-lib.sh
. "$REPO/ops/herrie-bot-lib.sh" || exit 4
TOKENBESTAND="${HERRIE_BOT_TOKENBESTAND:-$HOME/.secrets/discord-drie-chat.env}"
SPELREGELS="${HERRIE_BOT_SPELREGELS:-$HOME/.claude/projects/-Users-herriaan-projects-katama/memory/feedback/feedback_convergeai-kanaal-spelregels.md}"
CWD="${HERRIE_BOT_CWD:-$HOME/projects/katama}"
INSTRUCTIE="$REPO/ops/startinstructie.txt"

meld() { printf 'herrie-bot-start: %s\n' "$*" >&2; }
afbreken() { rm -rf "$HB_INST"; exit "$1"; }

hb_binnen
case $? in
  0) ;;
  1) meld "buiten 08:00-22:00 NL, geen start"; exit 5 ;;
  *) meld "tijd onleesbaar, geen start"; exit 4 ;;
esac

mkdir -p "$HB_STATE" 2>/dev/null || { meld "state-map $HB_STATE niet te maken"; exit 4; }
hb_slot "$HB_INST" "$$"
rc=$?
case "$rc" in
  0) ;;
  3) meld "er draait al een Herrie Bot, of een start is bezig"; exit 3 ;;
  *) meld "instantieslot niet te nemen"; exit 4 ;;
esac

v=$(hb_vreemd "$$")
[ -z "$v" ] || { meld "er draait al een andere convergeAI-sessie (pid $(printf '%s' "$v" | tr '\n' ' '))"; afbreken 3; }

unset DISCORD_BOT_TOKEN
[ -f "$TOKENBESTAND" ] && [ -r "$TOKENBESTAND" ] || { meld "tokenbestand ontbreekt of is onleesbaar"; afbreken 4; }
set -a
# shellcheck disable=SC1090
. "$TOKENBESTAND"
set +a
[ -n "${DISCORD_BOT_TOKEN:-}" ] || { meld "geen DISCORD_BOT_TOKEN in het tokenbestand"; afbreken 4; }
[ -f "$SPELREGELS" ] && [ -r "$SPELREGELS" ] || { meld "spelregels ontbreken: $SPELREGELS"; afbreken 4; }
[ -s "$INSTRUCTIE" ] || { meld "startinstructie ontbreekt: $INSTRUCTIE"; afbreken 4; }
cd "$CWD" 2>/dev/null || { meld "werkmap ontbreekt: $CWD"; afbreken 4; }

hb_epoch > "$HB_INST/gestart" || afbreken 4
export CONVERGEAI_HEARTBEAT="$HB_INST/heartbeat"
exec /bin/bash "$REPO/start.sh" --tools ToolSearch --append-system-prompt-file "$SPELREGELS" -- "$(cat "$INSTRUCTIE")"
