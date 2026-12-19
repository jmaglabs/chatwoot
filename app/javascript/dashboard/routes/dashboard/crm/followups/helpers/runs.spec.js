import {
  eventText,
  nextStepText,
  replyClassifiedKey,
  runSituation,
} from './runs';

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

describe('eventText for a pause', () => {
  it('names who paused, when known', () => {
    const text = detail =>
      eventText({ kind: 'paused', detail }, { t, te, locale: 'pt_BR' });
    expect(text({ user: 'Bia' })).toBe(
      'CRM_FOLLOWUPS.EVENTS.paused_by {"name":"Bia"}'
    );
    expect(text({})).toBe('CRM_FOLLOWUPS.EVENTS.paused');
  });
});

describe('what comes next', () => {
  const now = new Date('2026-12-18T12:00:00Z').getTime();
  const later = '2026-12-19T12:00:00Z';
  const text = run => nextStepText(run, { t, locale: 'pt_BR', now });

  it('says the step and the time', () => {
    const line = text({ next_step: { type: 'send_message', at: later } });
    expect(line).toContain('CRM_FOLLOWUPS.NEXT_STEP.AT');
    expect(line).toContain('CRM_FOLLOWUPS.STEP_TYPES.send_message');
    expect(line).toContain('2026');
  });

  it('names the action and says when it is due now', () => {
    expect(
      text({
        next_step: { type: 'action', action: 'add_label', at: '2026-12-18' },
      })
    ).toBe(
      'CRM_FOLLOWUPS.NEXT_STEP.NOW {"step":"CRM_FOLLOWUPS.ACTION_KINDS.add_label"}'
    );
  });

  it('tells that it only happens without a reply', () => {
    const run = {
      next_step: { type: 'send_message', at: later, awaiting_reply: true },
    };
    expect(text(run)).toContain('CRM_FOLLOWUPS.NEXT_STEP.NO_REPLY');
    expect(runSituation(run)).toBe('awaiting_reply');
  });

  it('gives the time left after resuming while it is paused', () => {
    const paused = remaining => ({
      paused_at: '2026-12-18T10:00:00Z',
      next_step: { type: 'end', at: null, remaining, awaiting_reply: true },
    });
    expect(text(paused(7200))).toContain(
      'CRM_FOLLOWUPS.NEXT_STEP.AFTER_RESUME {'
    );
    expect(text(paused(0))).toContain(
      'CRM_FOLLOWUPS.NEXT_STEP.AFTER_RESUME_NOW'
    );
    expect(runSituation(paused(0))).toBe('paused');
  });

  it('says when the step was removed from the flow', () => {
    expect(text({ next_step: null })).toBe('CRM_FOLLOWUPS.NEXT_STEP.NONE');
    expect(runSituation({ next_step: null })).toBe('scheduled');
  });
});
