import { describe, expect, test } from 'bun:test'
import { classifySender, nextBrake, findSecret, isAnnouncer, initialBrake, convergeFields, mayUpdateBrake, groupSenderAllowed, heartbeatRegel } from './logic'

const OWNER = '100'
const RUBEN = '200'
const SELF_BOT = '900'
const PEER_BOT = '800'
const access = { allowFrom: [OWNER], peerBots: [PEER_BOT] }

describe('classifySender', () => {
  test('eigen bot is self', () => {
    expect(classifySender(SELF_BOT, true, SELF_BOT, access)).toBe('self')
  })
  test('bot op de toelatingslijst is agent', () => {
    expect(classifySender(PEER_BOT, true, SELF_BOT, access)).toBe('agent')
  })
  test('bot buiten de lijst is unknown-bot', () => {
    expect(classifySender('777', true, SELF_BOT, access)).toBe('unknown-bot')
  })
  test('zonder peerBots is elke andere bot unknown-bot', () => {
    expect(classifySender(PEER_BOT, true, SELF_BOT, { allowFrom: [OWNER] })).toBe('unknown-bot')
  })
  test('mens in allowFrom is owner', () => {
    expect(classifySender(OWNER, false, SELF_BOT, access)).toBe('owner')
  })
  test('andere mens is human', () => {
    expect(classifySender(RUBEN, false, SELF_BOT, access)).toBe('human')
  })
  test('een mens met het id van een peerBot telt niet als agent', () => {
    expect(classifySender(PEER_BOT, false, SELF_BOT, access)).toBe('human')
  })
})

describe('nextBrake', () => {
  test('agentberichten tot en met de grens gaan door', () => {
    let s = initialBrake()
    for (let i = 1; i <= 3; i++) {
      const r = nextBrake(s, 'agent', 'hoi', 3)
      expect(r.deliver).toBe(true)
      expect(r.announce).toBe(false)
      s = r.state
    }
    expect(s.streak).toBe(3)
  })
  test('het eerste agentbericht boven de grens stopt en kondigt aan, daarna stil', () => {
    let s = { ...initialBrake(), streak: 3 }
    const r1 = nextBrake(s, 'agent', 'hoi', 3)
    expect(r1.deliver).toBe(false)
    expect(r1.announce).toBe(true)
    const r2 = nextBrake(r1.state, 'agent', 'hoi', 3)
    expect(r2.deliver).toBe(false)
    expect(r2.announce).toBe(false)
  })
  test('eigen botberichten tellen mee', () => {
    const r = nextBrake(initialBrake(), 'self', 'hoi', 100)
    expect(r.state.streak).toBe(1)
  })
  test('een mens zet de teller op nul en wordt bezorgd', () => {
    const r = nextBrake({ ...initialBrake(), streak: 50 }, 'human', 'ga door', 100)
    expect(r.state.streak).toBe(0)
    expect(r.deliver).toBe(true)
  })
  test('een owner zet de teller ook op nul', () => {
    const r = nextBrake({ ...initialBrake(), streak: 101 }, 'owner', 'ok', 100)
    expect(r.state.streak).toBe(0)
    expect(r.deliver).toBe(true)
  })
  test('pauze van een mens stopt agentberichten, wordt zelf niet bezorgd', () => {
    const p = nextBrake(initialBrake(), 'human', '  Pauze ', 100)
    expect(p.deliver).toBe(false)
    expect(p.command).toBe('pauze')
    expect(p.state.manualPause).toBe(true)
    const a = nextBrake(p.state, 'agent', 'hoi', 100)
    expect(a.deliver).toBe(false)
  })
  test('een gewoon mensbericht heft pauze niet op, verder wel', () => {
    const p = nextBrake(initialBrake(), 'owner', 'pauze', 100).state
    const h = nextBrake(p, 'human', 'even kijken', 100)
    expect(h.deliver).toBe(true)
    expect(h.state.manualPause).toBe(true)
    const v = nextBrake(h.state, 'owner', 'verder', 100)
    expect(v.deliver).toBe(false)
    expect(v.command).toBe('verder')
    expect(v.state.manualPause).toBe(false)
    expect(v.state.streak).toBe(0)
    expect(nextBrake(v.state, 'agent', 'hoi', 100).deliver).toBe(true)
  })
  test('een agent kan geen pauze of verder geven', () => {
    const p = nextBrake(initialBrake(), 'owner', 'pauze', 100).state
    const v = nextBrake(p, 'agent', 'verder', 100)
    expect(v.deliver).toBe(false)
    expect(v.state.manualPause).toBe(true)
  })
})

describe('isAnnouncer', () => {
  test('de bot met het kleinste id kondigt aan', () => {
    expect(isAnnouncer('800', ['900', '1000'])).toBe(true)
    expect(isAnnouncer('900', ['800'])).toBe(false)
  })
  test('vergelijkt snowflakes numeriek, niet als tekst', () => {
    expect(isAnnouncer('99', ['100'])).toBe(true)
  })
  test('een ongeldig peer-ID laat isAnnouncer niet crashen', () => {
    expect(isAnnouncer('900', ['<@123>', '1000'])).toBe(true)
  })
  test('zonder peers kondigt de eigen bot aan', () => {
    expect(isAnnouncer('900', [])).toBe(true)
  })
})

describe('findSecret', () => {
  test('gewone tekst met e-mail, IP en pad is geen geheim', () => {
    expect(findSecret('mail@katama.nl op 10.0.0.1 in /Users/x/.claude/settings.json')).toBeNull()
  })
  test('Discord-bottoken', () => {
    // Opgebouwd uit stukken, zodat GitHub push protection hem niet als echt token ziet.
    const fake = ['MTExMTEx', 'MTExMTEx', 'MTExMTExMQ'].join('') + '.' + 'GAbcde' + '.' + 'abcdefghij'.repeat(3)
    expect(findSecret(fake)).toBe('discord-token')
  })
  test('OpenAI- en Anthropic-sleutel', () => {
    expect(findSecret('key sk-ant-api03-abcdefghijklmnopqrstuvwx')).toBe('sk-key')
  })
  test('GitHub-tokens', () => {
    expect(findSecret('ghp_' + 'a'.repeat(36))).toBe('github-token')
    expect(findSecret('github_pat_' + 'A1'.repeat(20))).toBe('github-token')
  })
  test('Slack, Google en JWT', () => {
    expect(findSecret('xoxb-123456789012-abcdefghij')).toBe('slack-token')
    expect(findSecret('AIza' + 'b'.repeat(35))).toBe('google-key')
    expect(findSecret('eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.abcdefghijk')).toBe('jwt')
  })
  test('private key', () => {
    expect(findSecret('-----BEGIN OPENSSH PRIVATE KEY-----')).toBe('private-key')
  })
  test('lange hex- of base64-reeks', () => {
    expect(findSecret('a3f9'.repeat(12))).toBe('long-hex')
    expect(findSecret('QWxhZGRpbjpvcGVuIHNlc2FtZQ' + 'Zm9vYmFy'.repeat(4))).toBe('long-base64')
  })
  test('git-sha van 40 tekens telt niet, korte hex ook niet', () => {
    expect(findSecret('commit d2ba5e92559c')).toBeNull()
    expect(findSecret('sha d2ba5e92559c0123456789abcdef0123456789ab')).toBeNull()
  })
})

describe('convergeFields (inlezen van access.json)', () => {
  test('neemt peerBots en maxAgentTurns over', () => {
    expect(convergeFields({ peerBots: ['800', '801'], maxAgentTurns: 42 })).toEqual({ peerBots: ['800', '801'], maxAgentTurns: 42 })
  })
  test('ontbrekende velden blijven weg', () => {
    expect(convergeFields({})).toEqual({ peerBots: undefined, maxAgentTurns: undefined })
  })
  test('ongeldige waarden worden genegeerd', () => {
    expect(convergeFields({ peerBots: 'x', maxAgentTurns: -3 })).toEqual({ peerBots: undefined, maxAgentTurns: undefined })
    expect(convergeFields({ peerBots: ['800', 5], maxAgentTurns: 2.5 })).toEqual({ peerBots: ['800'], maxAgentTurns: undefined })
  })
  test('een peer-ID dat geen getal is (zoals een geplakte mention) valt weg', () => {
    expect(convergeFields({ peerBots: ['<@123>', '1579607705075843367', ' 12 '] })).toEqual({ peerBots: ['1579607705075843367'], maxAgentTurns: undefined })
  })
})

describe('mayUpdateBrake (wie telt mee voor de rem)', () => {
  test('dmPolicy disabled: niemand', () => {
    expect(mayUpdateBrake('owner', OWNER, 'disabled', [])).toBe(false)
    expect(mayUpdateBrake('agent', PEER_BOT, 'disabled', [])).toBe(false)
  })
  test('zonder kanaal-allowFrom telt elke mens', () => {
    expect(mayUpdateBrake('human', RUBEN, 'allowlist', [])).toBe(true)
  })
  test('met kanaal-allowFrom telt een mens buiten de lijst niet (geen pauze of verder)', () => {
    expect(mayUpdateBrake('human', RUBEN, 'allowlist', [OWNER])).toBe(false)
    expect(mayUpdateBrake('owner', OWNER, 'allowlist', [OWNER])).toBe(true)
  })
  test('agents en de eigen bot tellen altijd mee', () => {
    expect(mayUpdateBrake('agent', PEER_BOT, 'allowlist', [OWNER])).toBe(true)
    expect(mayUpdateBrake('self', SELF_BOT, 'allowlist', [OWNER])).toBe(true)
  })
})

describe('groupSenderAllowed (poort per kanaal)', () => {
  test('lege kanaal-allowFrom laat iedereen toe', () => {
    expect(groupSenderAllowed(RUBEN, false, [], [PEER_BOT])).toBe(true)
  })
  test('mens buiten de kanaal-allowFrom valt weg', () => {
    expect(groupSenderAllowed(RUBEN, false, [OWNER], [PEER_BOT])).toBe(false)
  })
  test('peer-bot komt binnen, ook als de kanaal-allowFrom alleen mensen noemt', () => {
    expect(groupSenderAllowed(PEER_BOT, true, [OWNER], [PEER_BOT])).toBe(true)
  })
  test('een mens met het id van een peer-bot krijgt geen uitzondering', () => {
    expect(groupSenderAllowed(PEER_BOT, false, [OWNER], [PEER_BOT])).toBe(false)
  })
})

describe('heartbeatRegel', () => {
  test('niet verbonden geeft geen regel', () => {
    expect(heartbeatRegel(false, 40, 1000, 7)).toBeNull()
  })
  test('nog geen ping gemeten (-1) geeft geen regel', () => {
    expect(heartbeatRegel(true, -1, 1000, 7)).toBeNull()
  })
  test('geen eindige ping geeft geen regel', () => {
    expect(heartbeatRegel(true, NaN, 1000, 7)).toBeNull()
  })
  test('verbonden met ping geeft tijd, pid en ping', () => {
    expect(heartbeatRegel(true, 42.4, 1765281600000, 7)).toBe('1765281600000 7 42\n')
  })
})
