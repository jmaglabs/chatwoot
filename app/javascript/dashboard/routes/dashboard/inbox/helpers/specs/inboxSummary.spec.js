import {
  ALL_VIEW,
  SUMMARY_TILES,
  activeTileOf,
  isAllView,
  isTileActive,
  shouldShowFilterChips,
  tileClickView,
} from '../inboxSummary';
import { INBOX_REASONS, isInboxTab } from '../inboxFilters';
import en from 'dashboard/i18n/locale/en/inbox.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/inbox.json';

const SUMMARY = {
  unread: { total: 9, conversations: 5, emails: 3, mentions: 1 },
  assigned_to_me: 4,
  waiting: { count: 2, oldest_since: null, buckets: [] },
  ai_alerts: 1,
  followups_today: 0,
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
      ai_alerts: 1,
      followups: 0,
    });
  });

  it('has no number before the summary loads', () => {
    SUMMARY_TILES.forEach(item => expect(item.count(null)).toBeUndefined());
  });

  it('opens only tabs and reasons the list knows', () => {
    SUMMARY_TILES.forEach(item => {
      expect(isInboxTab(item.view.tab)).toBe(true);
      item.view.reasons.forEach(reason =>
        expect(INBOX_REASONS).toContain(reason)
      );
    });
  });
});

describe('isTileActive', () => {
  it('marks the card while the list shows exactly its filter', () => {
    expect(
      isTileActive(tile('waiting'), { tab: 'all', reasons: ['waiting'] })
    ).toBe(true);
    expect(isTileActive(tile('emails'), { tab: 'emails', reasons: [] })).toBe(
      true
    );
  });

  it('stops marking it when another filter joins in', () => {
    expect(
      isTileActive(tile('waiting'), {
        tab: 'all',
        reasons: ['waiting', 'mention'],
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

  it('has a card for every filter the old tabs offered', () => {
    ['conversations', 'emails', 'mentions', 'assigned', 'unread'].forEach(tab =>
      expect(activeTileOf({ tab, reasons: [] })?.view.tab).toBe(tab)
    );
  });

  it('goes back to "Tudo" when the marked card is clicked again', () => {
    const emails = tile('emails');
    expect(tileClickView(emails, ALL_VIEW)).toEqual(emails.view);
    expect(tileClickView(emails, { tab: 'emails', reasons: [] })).toEqual(
      ALL_VIEW
    );
    expect(
      tileClickView(tile('waiting'), { tab: 'emails', reasons: [] })
    ).toEqual({ tab: 'all', reasons: ['waiting'] });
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
