import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { reactive } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAiBackgroundRunsAPI from 'dashboard/api/crmAiBackgroundRuns';
import AiBackgroundRunsList from '../components/AiBackgroundRunsList.vue';

// Real messages: also proves every text of the list exists.
withFullI18n();

const route = reactive({ query: {} });
vi.mock('vue-router', async original => ({
  ...(await original()),
  useRoute: () => route,
  useRouter: () => ({
    replace: ({ query }) => {
      route.query = query;
    },
  }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/crmAiBackgroundRuns', () => ({
  default: { list: vi.fn() },
}));

// Fictional rows, as the API sends them.
const run = attributes => ({
  key: 'run-1',
  grouped: false,
  kind: 'self_learning',
  status: 'ok',
  duration_seconds: 75,
  items_processed: 42,
  items_created: 3,
  calls: 42,
  failed_calls: 0,
  input_tokens: 9000,
  output_tokens: 1000,
  cost_cents: 1.5,
  error_code: null,
  skip_reason: null,
  details: { knowledge: 2, contact_memory: 1 },
  day: '2026-12-20',
  started_at: '2026-12-20T10:10:00Z',
  finished_at: '2026-12-20T10:11:15Z',
  ...attributes,
});

const mountList = async (rows = [run()], kinds = ['self_learning']) => {
  CrmAiBackgroundRunsAPI.list.mockResolvedValue({
    data: { payload: rows, meta: { kinds, timezone: 'America/Sao_Paulo' } },
  });
  const wrapper = mount(AiBackgroundRunsList, {
    global: { stubs: { RouterLink: RouterLinkStub, Icon: true } },
  });
  await flushPromises();
  return wrapper;
};

const texts = (wrapper, id) =>
  wrapper.findAll(`[data-testid="${id}"]`).map(node => node.text());

describe('AI background runs', () => {
  beforeEach(() => {
    route.query = {};
    CrmAiBackgroundRunsAPI.list.mockReset();
  });

  it('says what the daily learning read and suggested, with the numbers', async () => {
    const wrapper = await mountList();

    expect(CrmAiBackgroundRunsAPI.list).toHaveBeenCalledWith({
      kind: '',
      date: '',
      days: 7,
    });
    expect(texts(wrapper, 'background-run-summary')).toEqual([
      'Read 42 conversations and suggested 3 learnings',
    ]);
    expect(texts(wrapper, 'background-run-status')).toEqual(['Ok']);
    expect(texts(wrapper, 'background-run-when')[0]).toContain('1 min 15 s');
    const numbers = texts(wrapper, 'background-run-numbers')[0];
    expect(numbers).toContain('42 items processed');
    expect(numbers).toContain('10,000 tokens');
    const link = wrapper.findComponent(RouterLinkStub);
    expect(link.props('to')).toMatchObject({
      name: 'crm_ai_knowledge',
      query: { aba: 'aprovar' },
    });
    expect(link.text()).toBe('See suggestions to approve');
  });

  it('explains skipped and failed runs, and sums the single calls of a day', async () => {
    const wrapper = await mountList([
      run({
        key: 'run-2',
        status: 'skipped',
        skip_reason: 'blocked_budget',
        items_processed: 0,
        items_created: 0,
      }),
      run({
        key: 'run-3',
        kind: 'instruction_coach',
        status: 'error',
        error_code: 'timeout',
        items_created: 0,
      }),
      run({
        key: 'calls-reply_suggestion-2026-12-20',
        grouped: true,
        kind: 'reply_suggestion',
        calls: 5,
        items_processed: 5,
        items_created: 0,
      }),
    ]);

    // The skipped row says its type once, as the summary.
    expect(texts(wrapper, 'background-run-kind')).toEqual([
      'Review of what the AI could not solve',
      'Reply suggestions for the team',
    ]);
    expect(texts(wrapper, 'background-run-status')).toEqual([
      'Skipped',
      'Error',
      'Ok',
    ]);
    expect(texts(wrapper, 'background-run-summary')).toEqual([
      'Reading conversations for learnings',
      'Reviewed 42 conversations the AI could not solve and suggested no instructions',
      'Suggested 5 replies for the team',
    ]);
    const notes = texts(wrapper, 'background-run-note');
    expect(notes[0]).toBe('The monthly AI limit was reached.');
    expect(notes[1]).toBe('Provider took too long');
    expect(notes[2]).toBe("Sum of the day's calls, made one at a time.");
    expect(wrapper.find('[data-testid="background-run-link"]').exists()).toBe(
      false
    );
    expect(wrapper.findComponent(RouterLinkStub).props('to').query).toEqual({
      aba: 'custos',
    });
  });

  it('shows a reading that stopped before the end as partly done, with the reason', async () => {
    const wrapper = await mountList([
      run({ stopped: 'payment_required', failed_calls: 0 }),
      run({ key: 'run-2', stopped: 'daily_limit' }),
    ]);

    expect(texts(wrapper, 'background-run-status')).toEqual([
      'Partly done',
      'Ok',
    ]);
    expect(texts(wrapper, 'background-run-note')).toEqual([
      'Stopped before the end: the account at the AI provider has no credit. Add credit on the provider website.',
      'Reached the daily limit of conversations you chose.',
    ]);
  });

  it('says which conversations of a run have no score', async () => {
    const wrapper = await mountList([
      run({ without_score: { no_customer: 4, errors: 1 } }),
      run({
        key: 'run-2',
        status: 'skipped',
        skip_reason: 'nothing_new',
        without_score: { no_customer: 2 },
      }),
      run({ key: 'run-3', without_score: {} }),
    ]);

    expect(texts(wrapper, 'background-run-without-score')).toEqual([
      'No score: 4 with no customer message · 1 failed',
      'No score: 2 with no customer message',
    ]);
  });

  it('links an audit to where its result is', async () => {
    const wrapper = await mountList(
      [
        run({ key: 'a', kind: 'daily_audit', items_created: 0 }),
        run({ key: 'b', kind: 'audit_on_demand', items_created: 0 }),
      ],
      ['daily_audit', 'audit_on_demand']
    );

    expect(texts(wrapper, 'background-run-kind')).toEqual([
      'Reading of the day: rate and learn',
      'Audit of a period',
    ]);
    const links = wrapper
      .findAll('[data-testid="background-run-link"]')
      .map(link => link.findComponent(RouterLinkStub).props('to').query);
    expect(links).toEqual([{ aba: 'resumo' }, { aba: 'conversas' }]);
  });

  it('filters by type and by day through the address', async () => {
    const wrapper = await mountList([], ['self_learning', 'daily_audit']);
    expect(wrapper.find('[data-testid="background-empty"]').exists()).toBe(
      true
    );
    const kinds = wrapper
      .findAll('[data-testid="background-kind"] option')
      .map(option => option.text());
    expect(kinds).toEqual([
      'All types',
      'Reading conversations for learnings',
      'Reading of the day: rate and learn',
    ]);

    await wrapper
      .get('[data-testid="background-kind"]')
      .setValue('daily_audit');
    await wrapper.get('[data-testid="background-day"]').setValue('2026-12-19');
    await flushPromises();

    expect(route.query).toEqual({ tipo: 'daily_audit', dia: '2026-12-19' });
    expect(CrmAiBackgroundRunsAPI.list).toHaveBeenLastCalledWith({
      kind: 'daily_audit',
      date: '2026-12-19',
      days: 7,
    });
    // With a day chosen, the period gives way to "See all days".
    expect(wrapper.find('[data-testid="background-period"]').exists()).toBe(
      false
    );
    await wrapper.get('[data-testid="background-clear-day"]').trigger('click');
    expect(route.query).toEqual({ tipo: 'daily_audit' });
  });

  it('shows an error with a way to try again', async () => {
    CrmAiBackgroundRunsAPI.list.mockRejectedValue(new Error('offline'));
    const wrapper = mount(AiBackgroundRunsList, {
      global: { stubs: { RouterLink: RouterLinkStub, Icon: true } },
    });
    await flushPromises();

    expect(wrapper.get('[role="alert"]').text()).toBe(
      'Could not load the background runs.'
    );
  });
});
