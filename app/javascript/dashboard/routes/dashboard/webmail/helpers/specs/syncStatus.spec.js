import {
  formatSyncAgo,
  formatSyncTime,
  syncReasonKey,
  syncedAccounts,
} from '../syncStatus';

const toUnix = isoDate => Math.floor(new Date(isoDate).getTime() / 1000);
const now = new Date('2026-12-16T14:00:00Z');

describe('webmail sync status helpers', () => {
  it('says how long ago the last sync was', () => {
    const options = { locale: 'pt_BR', now, justNow: 'agora mesmo' };
    expect(formatSyncAgo(toUnix('2026-12-16T13:59:30Z'), options)).toBe(
      'agora mesmo'
    );
    expect(formatSyncAgo(toUnix('2026-12-16T13:55:00Z'), options)).toMatch(
      /^há 5 min/
    );
    expect(formatSyncAgo(toUnix('2026-12-16T11:00:00Z'), options)).toMatch(
      /^há 3 h/
    );
    expect(formatSyncAgo(toUnix('2026-12-14T12:00:00Z'), options)).toMatch(
      /^há 2 dias/
    );
    expect(formatSyncAgo(null, options)).toBe('');
  });

  it('shows the time today and the date on other days', () => {
    expect(
      formatSyncTime(toUnix('2026-12-16T13:55:00Z'), { locale: 'pt_BR', now })
    ).toBe('13:55');
    expect(
      formatSyncTime(toUnix('2026-12-15T21:40:00Z'), { locale: 'pt_BR', now })
    ).toMatch(/^15 de dez\.?,? 21:40$/);
  });

  it('maps reason codes to messages and unknown codes to the generic one', () => {
    expect(syncReasonKey('auth')).toBe('WEBMAIL.SYNC.REASONS.AUTH');
    expect(syncReasonKey('ssl')).toBe('WEBMAIL.SYNC.REASONS.SSL');
    expect(syncReasonKey('<script>')).toBe('WEBMAIL.SYNC.REASONS.UNKNOWN');
  });

  it('keeps only accounts that report a sync', () => {
    expect(
      syncedAccounts([{ id: 1 }, { id: 2, sync: {} }, null]).map(a => a.id)
    ).toEqual([2]);
  });
});
