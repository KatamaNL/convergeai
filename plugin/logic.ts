// Pure logica van convergeAI: wie is de afzender, de rem op agentbeurten,
// wie de pauze aankondigt, en de lekcontrole. Geen Discord-afhankelijkheden,
// zodat het los te testen is (bun test).

export type SenderKind = 'self' | 'owner' | 'human' | 'agent' | 'unknown-bot'

export function classifySender(
  authorId: string,
  isBot: boolean,
  ownBotId: string | undefined,
  access: { allowFrom: string[]; peerBots?: string[] },
): SenderKind {
  if (isBot) {
    if (ownBotId && authorId === ownBotId) return 'self'
    if ((access.peerBots ?? []).includes(authorId)) return 'agent'
    return 'unknown-bot'
  }
  return access.allowFrom.includes(authorId) ? 'owner' : 'human'
}

export type BrakeState = { streak: number; manualPause: boolean }

export function initialBrake(): BrakeState {
  return { streak: 0, manualPause: false }
}

export type BrakeResult = {
  state: BrakeState
  /** Gaat dit bericht de sessie in? */
  deliver: boolean
  /** Eerste agentbericht boven de grens: één keer "pauze" melden. */
  announce: boolean
  command?: 'pauze' | 'verder'
}

/** Telt agentberichten op een rij sinds het laatste mensbericht. */
export function nextBrake(
  state: BrakeState,
  kind: Exclude<SenderKind, 'unknown-bot'>,
  content: string,
  maxAgentTurns: number,
): BrakeResult {
  if (kind === 'owner' || kind === 'human') {
    const cmd = content.trim().toLowerCase()
    if (cmd === 'pauze') {
      return { state: { streak: 0, manualPause: true }, deliver: false, announce: false, command: 'pauze' }
    }
    if (cmd === 'verder') {
      return { state: { streak: 0, manualPause: false }, deliver: false, announce: false, command: 'verder' }
    }
    return { state: { ...state, streak: 0 }, deliver: true, announce: false }
  }
  const streak = state.streak + 1
  const over = streak > maxAgentTurns
  return {
    state: { ...state, streak },
    deliver: kind === 'agent' && !over && !state.manualPause,
    announce: streak === maxAgentTurns + 1 && !state.manualPause,
  }
}

/** Alleen de bot met het kleinste id meldt de pauze, zodat het één melding blijft. */
export function isAnnouncer(ownBotId: string, peerBots: string[]): boolean {
  const own = BigInt(ownBotId)
  return peerBots.every(p => BigInt(p) > own)
}

const SECRET_PATTERNS: Array<[string, RegExp]> = [
  ['private-key', /-----BEGIN [A-Z ]*PRIVATE KEY-----/],
  ['jwt', /\beyJ[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}/],
  ['discord-token', /[A-Za-z0-9_-]{24,}\.[A-Za-z0-9_-]{6}\.[A-Za-z0-9_-]{27,}/],
  ['sk-key', /\bsk-[A-Za-z0-9_-]{20,}/],
  ['github-token', /\b(?:gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{22,})/],
  ['slack-token', /\bxox[abprs]-[A-Za-z0-9-]{10,}/],
  ['google-key', /\bAIza[0-9A-Za-z_-]{35}/],
  ['long-hex', /\b[0-9a-fA-F]{41,}\b/],
]

/**
 * Geeft de naam van het eerste geheim-patroon dat in de tekst staat, of null.
 * Bewust smal: e-mailadressen, IP-adressen, paden en git-sha's (40 hex) gaan door.
 */
export function findSecret(text: string): string | null {
  for (const [name, re] of SECRET_PATTERNS) {
    if (re.test(text)) return name
  }
  for (const run of text.match(/[A-Za-z0-9+_-]{40,}={0,2}/g) ?? []) {
    if (/[A-Z]/.test(run) && /[a-z]/.test(run) && /[0-9]/.test(run)) return 'long-base64'
  }
  return null
}
