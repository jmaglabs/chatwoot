import { workLink, workName, workPercent, workText } from '../backgroundWork';

const t = (key, values) => (values ? `${key} ${JSON.stringify(values)}` : key);
const route = (name, params, query) => ({ name, params, query });
const ai = (kind, extra = {}) => ({
  type: 'ai',
  kind,
  state: 'running',
  ...extra,
});

describe('backgroundWork', () => {
  it('names a reading by what was asked for', () => {
    const name = (kind, extra) => workName(t, ai(kind, extra));
    expect(name('pending_analysis')).toBe(
      'CRM_AI_TEAM.CURATOR.PENDING_READING.TITLE'
    );
    expect(name('self_learning', { total: 9 })).toBe(
      'CRM_AI_TEAM.CURATOR.LEARN_AND_EVALUATE'
    );
    expect(name('self_learning', { total: 9, only: 'learn' })).toBe(
      'CRM_AI_TEAM.CURATOR.LEARN'
    );
    expect(name('self_learning', { total: 9, only: 'evaluate' })).toBe(
      'CRM_AI_TEAM.CURATOR.EVALUATE'
    );
    expect(name('self_learning')).toBe('CRM_AI_BACKGROUND.KINDS.SELF_LEARNING');
    expect(name('daily_audit')).toBe('CRM_AI_BACKGROUND.KINDS.DAILY_AUDIT');
    expect(workName(t, { type: 'import', name: 'Contatos' })).toBe('Contatos');
  });

  it('tells how far it got, with and without a total', () => {
    expect(workText(t, ai('self_learning', { done: 3, total: 9 }))).toBe(
      'CRM_AI_TEAM.CURATOR.PROGRESS {"read":"3","requested":"9"}'
    );
    expect(workText(t, ai('daily_audit', { done: 3, total: null }))).toContain(
      'INBOX.WORK.READ_SO_FAR'
    );
    expect(workText(t, ai('audit_on_demand', { done: 0 }))).toBe(
      'INBOX.WORK.RUNNING'
    );
    expect(
      workText(t, { type: 'export', state: 'running', done: 1, total: 2 })
    ).toContain('INBOX.WORK.EXPORTING');
  });

  it('speaks of reviews, not of conversations, and opens the answers', () => {
    const item = state =>
      ai('google_review_replies', { state, done: 3, total: 9 });
    ['running', 'done', 'stopped', 'cancelled'].forEach(state =>
      expect(workText(t, item(state))).toBe(
        `INBOX.WORK.REVIEWS.${state.toUpperCase()} {"done":"3","total":"9"}`
      )
    );
    expect(workLink(t, item('done'), route).to).toMatchObject({
      name: 'google_business_reviews',
      query: { status: 'suggested' },
    });
  });

  it('speaks of comments and opens what was left for a person', () => {
    const item = state => ai('comment_replies', { state, done: 3, total: 9 });
    ['running', 'done', 'stopped', 'cancelled'].forEach(state =>
      expect(workText(t, item(state))).toBe(
        `INBOX.WORK.COMMENTS.${state.toUpperCase()} {"done":"3","total":"9"}`
      )
    );
    expect(workLink(t, item('done'), route)).toEqual({
      to: {
        name: 'instagram_comments',
        params: {},
        query: { filter: 'needs_you' },
      },
      label: 'INBOX.WORK.LINKS.COMMENTS',
    });
  });

  it('has a percentage only with a total, and never above 100', () => {
    expect(workPercent({ done: 673, total: 2922 })).toBe(23);
    expect(workPercent({ done: 12, total: 9 })).toBe(100);
    expect(workPercent({ done: 12, total: null })).toBeNull();
  });

  it('opens the page with the result of each one', () => {
    const to = item => workLink(t, item, route).to;
    expect(to(ai('pending_analysis'))).toMatchObject({
      name: 'crm_attendance',
      query: { tab: 'pending' },
    });
    expect(to(ai('self_learning'))).toMatchObject({
      name: 'crm_ai_knowledge',
      query: { aba: 'aprovar' },
    });
    expect(to(ai('self_learning', { only: 'evaluate' }))).toMatchObject({
      name: 'crm_ai_activity',
      query: { aba: 'conversas' },
    });
    expect(to(ai('self_learning', { state: 'stopped' }))).toMatchObject({
      name: 'crm_ai_activity',
      query: { aba: 'execucoes', ver: 'segundo-plano', tipo: 'self_learning' },
    });
    expect(to({ type: 'import', id: 4 })).toMatchObject({
      name: 'settings_data_import_show',
      params: { dataImportId: 4 },
    });
    expect(to({ type: 'export', id: 5 })).toMatchObject({
      name: 'settings_data_export_show',
      params: { dataExportId: 5 },
    });
  });
});
