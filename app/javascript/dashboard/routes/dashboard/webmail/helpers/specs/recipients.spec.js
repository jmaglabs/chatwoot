import {
  buildReplyRecipients,
  dedupeEmails,
  findReplyTarget,
  parseEmailList,
} from '../recipients';

const incoming = {
  message_type: 0,
  sender: { email: 'maria@example.com' },
  content_attributes: {
    email: {
      from: ['Maria@Example.com'],
      to: ['suporte@empresa.com', 'joao@example.com'],
      cc: [
        'ana@example.com',
        'SUPORTE@empresa.com',
        'joao@example.com',
        'FWD@chatwoot.test',
        'reply+0b8a7c3e-1d2f-4a5b-9c8d-7e6f5a4b3c2d@chatwoot.test',
      ],
    },
  },
};

const outgoing = {
  message_type: 1,
  content_attributes: {
    to_emails: ['cliente@example.com', 'socio@example.com'],
    cc_emails: ['financeiro@example.com'],
  },
};

describe('webmail recipient helpers', () => {
  it('parses lists, strings and named addresses', () => {
    expect(parseEmailList('a@b.com, c@d.com; e@f.com')).toEqual([
      'a@b.com',
      'c@d.com',
      'e@f.com',
    ]);
    expect(parseEmailList(['Maria <maria@example.com>', ''])).toEqual([
      'maria@example.com',
    ]);
    expect(parseEmailList(null)).toEqual([]);
  });

  it('dedupes case-insensitively and removes excluded addresses', () => {
    expect(
      dedupeEmails(
        [
          'A@b.com',
          'a@B.com',
          'me@inbox.com',
          'c@d.com',
          'reply+0b8a7c3e-1d2f-4a5b-9c8d-7e6f5a4b3c2d@inbox.com',
        ],
        ['ME@inbox.com']
      )
    ).toEqual(['A@b.com', 'c@d.com']);
  });

  describe('buildReplyRecipients', () => {
    it('replies to the sender of an incoming message', () => {
      expect(
        buildReplyRecipients({
          mode: 'reply',
          message: incoming,
          ownEmails: ['suporte@empresa.com', 'fwd@chatwoot.test'],
        })
      ).toEqual({ to: ['Maria@Example.com'], cc: [], bcc: [] });
    });

    it('replies to all without our own address and keeps cc', () => {
      expect(
        buildReplyRecipients({
          mode: 'reply_all',
          message: incoming,
          ownEmails: ['suporte@empresa.com', 'fwd@chatwoot.test'],
        })
      ).toEqual({
        to: ['Maria@Example.com', 'joao@example.com'],
        cc: ['ana@example.com'],
        bcc: [],
      });
    });

    it('replies to the recipients of our own outgoing message', () => {
      expect(
        buildReplyRecipients({
          mode: 'reply_all',
          message: outgoing,
          ownEmails: ['suporte@empresa.com', 'fwd@chatwoot.test'],
        })
      ).toEqual({
        to: ['cliente@example.com', 'socio@example.com'],
        cc: ['financeiro@example.com'],
        bcc: [],
      });
    });

    it('falls back to the contact email', () => {
      expect(
        buildReplyRecipients({
          mode: 'reply',
          message: { message_type: 1, content_attributes: {} },
          contactEmail: 'contato@example.com',
        }).to
      ).toEqual(['contato@example.com']);
    });

    it('starts forwards without recipients', () => {
      expect(
        buildReplyRecipients({ mode: 'forward', message: incoming })
      ).toEqual({ to: [], cc: [], bcc: [] });
    });
  });

  it('finds the latest message that is not an internal note', () => {
    const messages = [
      { id: 1, private: false },
      { id: 2, private: false },
      { id: 3, private: true },
    ];
    expect(findReplyTarget(messages).id).toBe(2);
    expect(findReplyTarget([])).toBeNull();
  });
});
