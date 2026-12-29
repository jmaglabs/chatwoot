import {
  ALL_VIEW,
  SUMMARY_TILES,
  activeTileOf,
  isAllView,
  isTileActive,
  shouldShowFilterChips,
  summaryTiles,
  tileClickView,
} from '../inboxSummary';
import { INBOX_REASONS, isInboxTab } from '../inboxFilters';
import en from 'dashboard/i18n/locale/en/inbox.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/inbox.json';

const SUMMARY = {
  unread: { total: 9, conversations: 5, emails: 3, mentions: 1 },
  assigned_to_me: 4,
  waiting: { count: 2, oldest_since: null, buckets: [] },
  whatsapp_window: 2,
  ai_alerts: 1,
  followups_today: 0,
  missed_calls: 6,
  ai_failures: 0,
};

const tile = key => SUMMARY_TILES.find(item => item.key === key);

describe('SUMMARY_TILES', () => {
  it('reads each number of the summary', () => {
    const counts = Object.fromEntries(
      SUMMARY_TILES.map(item => [item.key, item.count(SUMMARY)])
    );
    expect(counts).toEqual({
      unread: 9,
      conversations: 5,
      emails: 3,
      mentions: 1,
      waiting: 2,
      assigned: 4,
      followups: 0,
      whatsapp_window: 2,
      ai_alerts: 1,
      missed_calls: 6,
      ai_failures: 0,
    });
  });

  it('has no number before the summary loads', () => {
    SUMMARY_TILES.forEach(item => expect(item.count(null)).toBeUndefined());
  });

  it('opens only tabs and reasons the list knows', () => {
    SUMMARY_TILES.filter(item => !item.page).forEach(item => {
      expect(isInboxTab(item.view.tab)).toBe(true);
      item.view.reasons.forEach(reason =>
        expect(INBOX_REASONS).toContain(reason)
      );
    });
  });
});

describe('cards that count conversations', () => {
  // Notification::InboxSummaryService counts them with ConversationFinder, so
  // imported conversations and the ones of colleagues show up too.
  it('open the Conversas page with the same filter', () => {
    expect(
      ['unread', 'conversations', 'waiting', 'assigned'].map(
        key => tile(key).page
      )
    ).toEqual([
      { name: 'home', query: { summary: 'unread' } },
      { name: 'home', query: { summary: 'unread' } },
      { name: 'conversation_waiting' },
      { name: 'home', query: { summary: 'mine' } },
    ]);
  });

  it('show before the numbers arrive and never mark as the filter in use', () => {
    expect(summaryTiles().map(item => item.key)).toEqual([
      'unread',
      'conversations',
      'emails',
      'mentions',
      'waiting',
      'assigned',
      'followups',
    ]);
    ['unread', 'conversations', 'assigned'].forEach(key =>
      expect(isTileActive(tile(key), { tab: key, reasons: [] })).toBe(false)
    );
  });
});

describe('cards of other pages', () => {
  const keys = tiles => tiles.map(item => item.key);
  const others = [
    'whatsapp_window',
    'ai_alerts',
    'missed_calls',
    'ai_failures',
  ];

  it('open the page with the filter the server counted', () => {
    expect(others.map(key => tile(key).page)).toEqual([
      { name: 'conversation_whatsapp_window' },
      { name: 'crm_attendance', query: { tab: 'guidance' } },
      { name: 'call_log', query: { situation: 'unreturned', period: 'week' } },
      { name: 'crm_ai_runs', query: { failures: '1' } },
    ]);
  });

  it('show with a number, zero included, and stay out without one', () => {
    expect(keys(summaryTiles({ summary: SUMMARY })).slice(-4)).toEqual(others);
    expect(
      keys(
        summaryTiles({
          summary: {
            ...SUMMARY,
            whatsapp_window: null,
            ai_alerts: null,
            missed_calls: null,
            ai_failures: null,
          },
        })
      )
    ).toEqual(
      keys(SUMMARY_TILES.filter(item => !item.page || item.alwaysShown))
    );
    expect(summaryTiles()).toHaveLength(7);
  });

  it('never mark as the filter in use', () => {
    others.forEach(key =>
      expect(isTileActive(tile(key), { tab: 'all', reasons: [] })).toBe(false)
    );
  });

  it('turn E-mails into the Webmail number for who has email accounts', () => {
    const view = { tab: 'emails', reasons: [] };
    const find = tiles => tiles.find(item => item.key === 'emails');
    const tiles = summaryTiles({ summary: SUMMARY, webmailUnread: 120 });

    expect(find(tiles).count(SUMMARY)).toBe(120);
    expect(find(tiles).page).toEqual({ name: 'webmail_dashboard' });
    expect(activeTileOf(view, tiles)).toBeNull();
    expect(find(summaryTiles({ summary: SUMMARY })).view).toEqual(view);
  });
});

describe('isTileActive', () => {
  it('marks the card while the list shows exactly its filter', () => {
    expect(
      isTileActive(tile('followups'), {
        tab: 'all',
        reasons: ['followup_today'],
      })
    ).toBe(true);
    expect(isTileActive(tile('emails'), { tab: 'emails', reasons: [] })).toBe(
      true
    );
  });

  it('stops marking it when another filter joins in', () => {
    expect(
      isTileActive(tile('followups'), {
        tab: 'all',
        reasons: ['followup_today', 'mention'],
      })
    ).toBe(false);
    expect(
      isTileActive(tile('emails'), { tab: 'emails', reasons: [], inboxId: 3 })
    ).toBe(false);
    expect(isTileActive(tile('emails'), { tab: 'all', reasons: [] })).toBe(
      false
    );
  });
});

describe('the cards as the only filter row', () => {
  it('starts on "Tudo", with no card marked', () => {
    expect(ALL_VIEW).toEqual({ tab: 'all', reasons: [] });
    expect(isAllView({ tab: 'all', reasons: [], inboxId: null })).toBe(true);
    expect(activeTileOf(ALL_VIEW)).toBeNull();
  });

  it('is not "Tudo" while any filter narrows the list', () => {
    expect(isAllView({ tab: 'emails', reasons: [] })).toBe(false);
    expect(isAllView({ tab: 'all', reasons: ['waiting'] })).toBe(false);
    expect(isAllView({ tab: 'all', reasons: [], inboxId: 2 })).toBe(false);
  });

  it('has a card for the E-mails and Menções lists', () => {
    ['emails', 'mentions'].forEach(tab =>
      expect(activeTileOf({ tab, reasons: [] })?.view.tab).toBe(tab)
    );
  });

  it('leaves the other lists to the Filtrar menu', () => {
    ['conversations', 'assigned', 'unread'].forEach(tab =>
      expect(activeTileOf({ tab, reasons: [] })).toBeNull()
    );
  });

  it('goes back to "Tudo" when the marked card is clicked again', () => {
    const emails = tile('emails');
    expect(tileClickView(emails, ALL_VIEW)).toEqual(emails.view);
    expect(tileClickView(emails, { tab: 'emails', reasons: [] })).toEqual(
      ALL_VIEW
    );
    expect(
      tileClickView(tile('followups'), { tab: 'emails', reasons: [] })
    ).toEqual({ tab: 'all', reasons: ['followup_today'] });
  });
});

describe('cards that count only unread', () => {
  // Server: unread.* counts only unread; assigned, waiting, ai_alerts and
  // followups count read ones too (Notification::InboxSummaryService).
  it('are the four numbers of summary.unread', () => {
    expect(
      SUMMARY_TILES.filter(item => item.unreadOnly).map(item => item.key)
    ).toEqual(['unread', 'conversations', 'emails', 'mentions']);
  });

  it('say "não lidas" on the card, in pt_BR and en', () => {
    [
      [ptBR, /não lid[ao]s/i],
      [en, /unread/i],
    ].forEach(([locale, unread]) => {
      const { TILES, HINTS } = locale.INBOX.SUMMARY;
      SUMMARY_TILES.forEach(item => {
        const key = item.key.toUpperCase();
        const text = `${TILES[key]} ${HINTS[key] || ''}`;
        expect(unread.test(text)).toBe(!!item.unreadOnly);
      });
    });
  });
});

describe('shouldShowFilterChips', () => {
  const card = tile('emails');

  it('hides the chips while the marked card is on screen', () => {
    expect(
      shouldShowFilterChips({ activeTile: card, activeTileVisible: true })
    ).toBe(false);
  });

  it('shows the chips when the marked card scrolls out of the list', () => {
    expect(
      shouldShowFilterChips({ activeTile: card, activeTileVisible: false })
    ).toBe(true);
  });

  it('shows the chips with the Resumo hidden or no card marked', () => {
    expect(shouldShowFilterChips({ collapsed: true, activeTile: card })).toBe(
      true
    );
    expect(shouldShowFilterChips({ activeTile: null })).toBe(true);
  });
});
