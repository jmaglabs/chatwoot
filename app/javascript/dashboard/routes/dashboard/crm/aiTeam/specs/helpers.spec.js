import {
  agentNameKey,
  isKnownAction,
  keyOf,
  mergeMessages,
  sortThreads,
  upsertThread,
  whoKey,
} from '../helpers';

describe('Equipe de IA helpers', () => {
  it('names the agents and the @IA assistant, and nothing else', () => {
    expect(agentNameKey('analyst')).toBe('CRM_AI_TEAM.AGENTS.ANALYST.NAME');
    expect(agentNameKey('assistant')).toBe('CRM_AI_TEAM.AGENTS.ASSISTANT.NAME');
    expect(agentNameKey('hacker')).toBe('');
    expect(keyOf('done', ['done'])).toBe('DONE');
    expect(keyOf('other', ['done'])).toBe('');
  });

  it('says who may ask an agent, administrators only when unknown', () => {
    expect(whoKey('report_manage')).toBe(
      'CRM_AI_TEAM.SETTINGS.WHO_OPTIONS.REPORT_MANAGE'
    );
    expect(whoKey('anything')).toBe(
      'CRM_AI_TEAM.SETTINGS.WHO_OPTIONS.ADMINISTRATOR'
    );
  });

  it('keeps the newest chat on top, without its messages', () => {
    const threads = [
      { id: 1, last_message_at: 10, created_at: 1 },
      { id: 2, last_message_at: null, created_at: 20 },
    ];
    expect(sortThreads(threads).map(t => t.id)).toEqual([2, 1]);
    const updated = upsertThread(threads, {
      id: 1,
      last_message_at: 30,
      created_at: 1,
      messages: [{ id: 9 }],
    });
    expect(updated.map(t => t.id)).toEqual([1, 2]);
    expect(updated[0].messages).toBeUndefined();
  });

  it('adds only the new messages', () => {
    expect(
      mergeMessages([{ id: 1 }], [{ id: 1 }, { id: 2 }]).map(m => m.id)
    ).toEqual([1, 2]);
  });

  it('runs only the buttons it knows', () => {
    expect(isKnownAction({ type: 'link', route: 'home' })).toBe(true);
    expect(isKnownAction({ type: 'schedule', prompt: 'Resumo' })).toBe(true);
    expect(isKnownAction({ type: 'link' })).toBe(false);
    expect(isKnownAction({ type: 'send_whatsapp' })).toBe(false);
    expect(isKnownAction(null)).toBe(false);
  });
});
