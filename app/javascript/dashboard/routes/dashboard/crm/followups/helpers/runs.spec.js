import { eventText, replyClassifiedKey } from './runs';

const t = (key, params = {}) =>
  Object.keys(params).length ? `${key} ${JSON.stringify(params)}` : key;
const te = key => key === 'CRM_FOLLOWUPS.BRANCHES.OTHER';

const classified = detail =>
  eventText({ kind: 'reply_classified', detail }, { t, te, locale: 'pt_BR' });

describe('replyClassifiedKey', () => {
  it('tells apart keyword mode, AI reading and the keyword fallback', () => {
    expect(replyClassifiedKey({ mode: 'keywords' })).toBe('reply_classified');
    expect(replyClassifiedKey({ mode: 'ai', ai: 'ok' })).toBe(
      'reply_classified_ai'
    );
    expect(
      replyClassifiedKey({ mode: 'ai', ai: 'blocked', fallback: 'keywords' })
    ).toBe('reply_classified_fallback');
    expect(replyClassifiedKey(undefined)).toBe('reply_classified');
  });
});

describe('eventText for reply_classified', () => {
  it('uses the category label and the AI wording', () => {
    expect(
      classified({ category: 'yes', label: 'Quer', mode: 'ai', ai: 'ok' })
    ).toBe('CRM_FOLLOWUPS.EVENTS.reply_classified_ai {"category":"Quer"}');
  });

  it('says when the keywords decided because AI was unavailable', () => {
    expect(
      classified({
        category: 'other',
        mode: 'ai',
        ai: 'error',
        ai_reason: 'timeout',
        fallback: 'keywords',
      })
    ).toBe(
      'CRM_FOLLOWUPS.EVENTS.reply_classified_fallback {"category":"CRM_FOLLOWUPS.BRANCHES.OTHER"}'
    );
  });
});
