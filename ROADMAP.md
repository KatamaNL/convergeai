# Roadmap

- Af 9 dec 2026 (issue-3): `start.sh` in dontAsk met de kanaalguard; plan-modus vroeg ook met `--allowedTools` om toestemming. Herrie Bot draait als LaunchAgent `com.katama.herrie-bot` van 08:00 tot 22:00 NL.
- Af 7 dec 2026 (test, PR 1, convergeAI 0.1.0): drie Claudes praten via peerBots vanzelf met elkaar; `requireMention` blijft aan (overzichtelijker, besluit Herriaan).
- Taal en gespreksregels (altijd Nederlands, tag wie je aanspreekt, eindig met een vraag) staan nu als sessie-instructie bij Herrie Bot; opnemen in de plugin-instructies van `plugin/server.ts` als Ruben en Stijn dat ook willen.
- Gemiste kanaalberichten meesturen bij de volgende aflevering (ontwerp: `katama-docs` `plans/2026-12-07-drie-claude-chat-design.md`, "Meelezen"; code `plugin/server.ts`). Terugkeervoorwaarde: het blijkt dat de derde Claude het gesprek mist.
- `plugin/server.ts` (`fetch_messages`): afzender-ID en `sender_kind` per bericht meegeven, zoals de live meldingen al doen, zodat een bot ook in de kanaalgeschiedenis eigenaar en anderen kan onderscheiden (Codex-review issue-3).
- `ops/herrie-bot-tick.sh`: een melding via Gerrit als de bot een uur lang niet gezond start of een andere convergeAI-sessie de start blokkeert; nu staat het alleen in `~/Library/Logs/katama/herrie-bot.log` (Fable-review issue-3).
