import {
  buildThreadRow,
  formatFullDate,
  formatListDate,
  lastPage,
  messageTimestamp,
  paginationRange,
  toIntlLocale,
  truncateSnippet,
} from '../threadFormat';

const toUnix = isoDate => Math.floor(new Date(isoDate).getTime() / 1000);
const now = new Date('2026-12-15T15:30:00Z');

describe('webmail thread formatting', () => {
  describe('formatListDate', () => {
    it('shows the time for messages from today', () => {
      expect(
        formatListDate(toUnix('2026-12-15T09:05:00Z'), {
          locale: 'pt_BR',
          now,
        })
      ).toBe('09:05');
    });

    it('shows the yesterday label', () => {
      expect(
        formatListDate(toUnix('2026-12-14T23:00:00Z'), {
          locale: 'pt_BR',
          now,
          yesterdayLabel: 'Ontem',
        })
      ).toBe('Ontem');
    });

    it('shows day and short month for older dates', () => {
      const timestamp = toUnix('2026-11-15T10:00:00Z');
      expect(formatListDate(timestamp, { locale: 'pt_BR', now })).toBe(
        '15 nov'
      );
      expect(formatListDate(timestamp, { locale: 'en', now })).toBe('Nov 15');
    });

    it('adds the year for dates from another year', () => {
      expect(
        formatListDate(toUnix('2025-12-15T10:00:00Z'), {
          locale: 'pt_BR',
          now,
        })
      ).toBe('15 dez 2025');
    });

    it('returns an empty string without a timestamp', () => {
      expect(formatListDate(null, { now })).toBe('');
    });
  });

  it('formats full dates for titles and message cards', () => {
    expect(
      formatFullDate(toUnix('2026-12-15T09:05:00Z'), { locale: 'en' })
    ).toContain('2026');
    expect(formatFullDate(undefined)).toBe('');
  });

  it('converts Chatwoot locales to Intl locales', () => {
    expect(toIntlLocale('pt_BR')).toBe('pt-BR');
    expect(toIntlLocale(undefined)).toBe('en');
  });

  it('truncates snippets to 140 characters', () => {
    const text = `${'a'.repeat(100)}\n\n${'b'.repeat(100)}`;
    const snippet = truncateSnippet(text);
    expect(snippet).toHaveLength(140);
    expect(snippet.endsWith('…')).toBe(true);
    expect(snippet).not.toContain('\n');
    expect(truncateSnippet('  curto  ')).toBe('curto');
    expect(truncateSnippet(null)).toBe('');
  });

  describe('buildThreadRow', () => {
    const thread = {
      id: 42,
      inbox_id: 3,
      inbox_name: 'Suporte',
      subject: '  Pedido 123 ',
      snippet: 'Olá, tudo bem?',
      unread: true,
      starred: false,
      labels: ['vip'],
      has_attachments: true,
      messages_count: 4,
      last_activity_at: toUnix('2026-12-15T12:00:00Z'),
      last_outgoing_at: toUnix('2026-12-10T12:00:00Z'),
      contact: { name: 'Maria', email: 'maria@example.com', thumbnail: '' },
    };

    it('builds the row data for the inbox folder', () => {
      const row = buildThreadRow(thread, {
        folder: 'inbox',
        locale: 'pt_BR',
        now,
      });
      expect(row).toMatchObject({
        id: 42,
        inboxName: '',
        correspondentName: 'Maria',
        correspondentEmail: 'maria@example.com',
        isRecipient: false,
        subject: 'Pedido 123',
        snippet: 'Olá, tudo bem?',
        unread: true,
        labels: ['vip'],
        hasAttachments: true,
        date: '12:00',
      });
    });

    it('shows the recipient and last sent date in the sent folder', () => {
      const row = buildThreadRow(thread, {
        folder: 'sent',
        locale: 'pt_BR',
        now,
      });
      expect(row.isRecipient).toBe(true);
      expect(row.date).toBe('10 dez');
    });

    it('uses the date written on the newest email, not the import time', () => {
      const imported = {
        ...thread,
        last_activity_at: toUnix('2026-12-15T13:50:00Z'),
        last_message_at: toUnix('2026-12-14T21:40:00Z'),
      };
      const row = buildThreadRow(imported, {
        folder: 'inbox',
        locale: 'pt_BR',
        now,
      });
      expect(row.date).toBe('Yesterday');

      const older = buildThreadRow(
        { ...imported, last_message_at: toUnix('2026-12-01T09:00:00Z') },
        { folder: 'inbox', locale: 'pt_BR', now }
      );
      expect(older.date).toBe('1 dez');
    });

    it('shows the inbox name when all accounts are listed', () => {
      const row = buildThreadRow(thread, { folder: 'inbox', showInbox: true });
      expect(row.inboxName).toBe('Suporte');
    });

    it('falls back to the contact email and safe defaults', () => {
      const row = buildThreadRow({ id: 1, contact: { email: 'a@b.com' } });
      expect(row.correspondentName).toBe('a@b.com');
      expect(row.subject).toBe('');
      expect(row.unread).toBe(false);
      expect(row.labels).toEqual([]);
    });
  });

  describe('messageTimestamp', () => {
    const createdAt = toUnix('2026-12-15T13:50:00Z');
    const withDate = date => ({
      created_at: createdAt,
      content_attributes: { email: { date } },
    });

    it('uses the Date header of the email', () => {
      expect(messageTimestamp(withDate('2026-12-14T21:40:00.000-03:00'))).toBe(
        toUnix('2026-12-15T00:40:00Z')
      );
    });

    it('keeps the import time without a valid header or for future dates', () => {
      expect(messageTimestamp({ created_at: createdAt })).toBe(createdAt);
      expect(messageTimestamp(withDate('not a date'))).toBe(createdAt);
      expect(messageTimestamp(withDate('2027-01-01T00:00:00Z'))).toBe(
        createdAt
      );
      expect(messageTimestamp({})).toBe(null);
    });
  });

  it('computes the pagination range', () => {
    expect(paginationRange({ page: 1, perPage: 25, total: 128 })).toEqual({
      start: 1,
      end: 25,
      total: 128,
    });
    expect(paginationRange({ page: 6, perPage: 25, total: 128 })).toEqual({
      start: 126,
      end: 128,
      total: 128,
    });
    expect(paginationRange({ total: 0 })).toEqual({
      start: 0,
      end: 0,
      total: 0,
    });
    expect(lastPage({ perPage: 25, total: 128 })).toBe(6);
    expect(lastPage({ total: 0 })).toBe(1);
  });
});
