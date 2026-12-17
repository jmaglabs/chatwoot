import { SUMMARY_TILES, isTileActive } from '../inboxSummary';
import { INBOX_REASONS, isInboxTab } from '../inboxFilters';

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
