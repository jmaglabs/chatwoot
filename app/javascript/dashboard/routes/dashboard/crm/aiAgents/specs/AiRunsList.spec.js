import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { reactive } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiRunsAPI from 'dashboard/api/crmAiRuns';
import en from 'dashboard/i18n/locale/en/crmAiRuns.json';
import pt from 'dashboard/i18n/locale/pt_BR/crmAiRuns.json';
import AiRunsList from '../components/AiRunsList.vue';
import { CODES_TO_EXPLAIN, CODES_TO_SOLVE, runLink, runStatus } from '../runs';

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
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmAiAgents', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/crmAiRuns', () => ({
  default: { list: vi.fn(), show: vi.fn() },
}));

const run = attributes => ({
  id: 1,
  kind: 'message',
  outcome: 'replied',
  problem: null,
  failed: false,
  delivery: { status: 'sent', sent_at: '2026-12-18T10:00:00Z' },
  agent_id: 3,
  agent_name: 'Luna',
  conversation_id: 42,
  contact_name: 'Maria',
  inbox_name: 'WhatsApp',
  reason: null,
  created_at: '2026-12-18T10:00:00Z',
  cost_cents: 0.25,
  ...attributes,
});

const answer = (payload, nextPage = null) => ({
  data: { payload, meta: { current_page: 1, next_page: nextPage } },
});

const mountPage = async (runs = [run()], nextPage = null) => {
  CrmAiRunsAPI.list.mockResolvedValue(answer(runs, nextPage));
  const wrapper = mount(AiRunsList, {
    global: { stubs: { RouterLink: RouterLinkStub, Icon: true } },
  });
  await flushPromises();
  return wrapper;
};
const id = name => `[data-testid="${name}"]`;

describe('AiRunsList', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    route.query = {};
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: {
        payload: [
          { id: 3, name: 'Luna' },
          { id: 4, name: 'Nina' },
        ],
      },
    });
  });

  it('shows an answer that arrived, with a link to the conversation', async () => {
    const wrapper = await mountPage();

    const card = wrapper.get(id('ai-run'));
    expect(card.get(id('ai-run-status')).text()).toBe('Answered');
    expect(card.text()).toContain('Maria');
    expect(card.text()).toContain('WhatsApp · Luna · ');
    expect(card.get(id('ai-run-progress')).text()).toBe(
      'The answer was sent to the customer.'
    );
    expect(card.find(id('ai-run-reason')).exists()).toBe(false);
    expect(
      card.findAllComponents(RouterLinkStub).map(item => item.props('to'))
    ).toEqual([
      { name: 'inbox_conversation', params: { conversation_id: 42 } },
    ]);
  });

  it('says what happened, what to do and where', async () => {
    const wrapper = await mountPage([
      run({
        outcome: 'handoff',
        problem: 'model_not_found',
        reason: 'ai_unavailable',
        failed: true,
        delivery: null,
      }),
    ]);

    expect(wrapper.get(id('ai-run-status')).text()).toBe(
      'Failed and passed to the team'
    );
    expect(wrapper.get(id('ai-run-reason')).text()).toContain(
      'The model chosen in the agent does not exist'
    );
    expect(wrapper.get(id('ai-run-todo')).text()).toBe(
      'What to do: Choose another model in the agent.'
    );
    expect(wrapper.getComponent(id('ai-run-link')).props('to')).toEqual({
      name: 'crm_ai_agents_edit',
      params: { agentId: 3 },
    });
  });

  it('shows both the failure of the AI and the message that did not arrive', async () => {
    const wrapper = await mountPage([
      run({
        outcome: 'handoff',
        reason: 'customer_asked',
        failed: true,
        delivery: {
          status: 'not_sent',
          reason: 'channel_rejected',
          channel_error: '131047',
        },
      }),
    ]);

    expect(wrapper.findAll(id('ai-run-reason'))).toHaveLength(2);
    expect(wrapper.get(id('ai-run-channel-error')).text()).toBe(
      'Channel error: 131047'
    );
  });

  it('keeps a code it does not know', async () => {
    const wrapper = await mountPage([
      run({ outcome: 'not_sent', problem: 'brand_new', delivery: null }),
    ]);
    expect(wrapper.get(id('ai-run-reason')).text()).toContain('(brand_new)');
  });

  it('loads the steps when asked', async () => {
    CrmAiRunsAPI.show.mockResolvedValue({
      data: {
        payload: {
          steps: [
            {
              type: 'context',
              messages: 3,
              articles: 1,
              notes: 0,
              company: 2,
            },
            {
              type: 'context',
              agent: 'Nina',
              messages: 3,
              articles: 2,
              files: 1,
              notes: 0,
            },
            {
              type: 'model',
              agent: 'Luna',
              model: 'gpt-6-luna',
              input_tokens: 900,
              output_tokens: 80,
              cost_cents: 0.25,
              latency_ms: 1500,
            },
            { type: 'model', agent: 'Luna', error: 'provider_error' },
            {
              type: 'audio',
              agent: 'Luna',
              model: 'gpt-transcribe',
              cost_cents: 0.01,
              latency_ms: 900,
            },
            { type: 'audio', agent: 'Luna', error: 'provider_error' },
            { type: 'transfer', agent: 'Luna', to: 'Nina' },
            { type: 'handoff', agent: 'Nina', reason: 'possible_bot' },
            {
              type: 'action',
              agent: 'Nina',
              action: 'move_card',
              result: 'card_moved',
              detail: 'Vendas > Novo',
            },
            { type: 'reply', agent: 'Nina' },
            { type: 'not_used', reason: 'newer_message' },
          ],
        },
      },
    });
    const wrapper = await mountPage();
    await wrapper.get(id('ai-run-toggle')).trigger('click');
    await flushPromises();

    expect(CrmAiRunsAPI.show).toHaveBeenCalledWith(1);
    expect(
      wrapper
        .findAll(id('ai-run-step'))
        .map(item => item.element.firstChild.data.trim())
    ).toEqual([
      'Read the conversation. Messages: 3. Knowledge base articles: 1. Contact notes: 0. Company memory: 2.',
      'Nina read the conversation. Messages: 3. Knowledge base articles: 2. Contact notes: 0. Knowledge base files: 1.',
      'Luna asked the AI.',
      'Luna asked the AI and got an error: Unknown provider error.',
      'Luna heard an audio from the customer.',
      'Luna tried to hear an audio and got an error: Unknown provider error.',
      'Luna passed the conversation to Nina.',
      'Nina called the team. Reason: Possible robot.',
      'Moved the card to Vendas > Novo.',
      'Nina wrote the answer.',
      'The answer was set aside.',
    ]);
    expect(wrapper.get(id('ai-run-steps')).text()).toContain(
      'gpt-6-luna · 900 input tokens and 80 output tokens'
    );
    expect(wrapper.get(id('ai-run-steps')).text()).toMatch(
      /gpt-transcribe · \S+ · 0\.9 s/
    );

    await wrapper.get(id('ai-run-toggle')).trigger('click');
    expect(wrapper.find(id('ai-run-steps')).exists()).toBe(false);
  });

  it('tells whether the answer went in audio and, when not, why', async () => {
    const voice = attributes => ({
      type: 'voice',
      agent: 'Luna',
      provider: 'elevenlabs',
      reason: null,
      ...attributes,
    });
    CrmAiRunsAPI.show.mockResolvedValue({
      data: {
        payload: {
          ...run(),
          steps: [
            voice({
              model: 'eleven_multilingual_v2',
              input_tokens: 120,
              output_tokens: 0,
              cost_cents: 0.96,
              latency_ms: 800,
            }),
            voice({ reason: 'channel_no_audio' }),
            voice({ reason: 'voice_no_credits', model: 'gpt-4o-mini-tts' }),
            voice({ reason: 'voice_weird' }),
          ],
        },
      },
    });
    const wrapper = await mountPage();
    await wrapper.get(id('ai-run-toggle')).trigger('click');
    await flushPromises();

    const steps = wrapper.findAll(id('ai-run-step'));
    expect(steps.map(item => item.element.firstChild.data.trim())).toEqual([
      'Luna replied in audio.',
      'Luna replied in text, not in audio. Reason: this channel does not take audio.',
      'Luna replied in text, not in audio. Reason: the voice service account has no credits.',
      'Luna replied in text, not in audio. Reason: error voice_weird.',
    ]);
    expect(steps[0].text()).toMatch(
      /eleven_multilingual_v2 · 120 characters · \S+ · 0\.8 s/
    );
    expect(steps[1].text()).not.toContain('characters');
  });

  it('tells how many other conversations of the contact the agent had', async () => {
    const context = {
      type: 'context',
      knowledge: 0,
      memories: 2,
      company: false,
    };
    CrmAiRunsAPI.show.mockResolvedValue({
      data: {
        payload: {
          ...run(),
          steps: [{ ...context, conversations: 3 }, context],
        },
      },
    });
    const wrapper = await mountPage();
    await wrapper.get(id('ai-run-toggle')).trigger('click');
    await flushPromises();

    const steps = wrapper.findAll(id('ai-run-step'));
    expect(steps[0].text()).toMatch(/3/);
    expect(steps[0].text()).toContain('conversations');
    expect(steps[1].text()).not.toContain('conversations');
  });

  it('tells what the router chose and why, with the cost of asking', async () => {
    const step = attributes => ({
      type: 'router',
      router: 'Front desk',
      intent: 'Billing',
      confidence: 92,
      agent: 'Nina',
      error: null,
      model: 'gpt-6-luna',
      input_tokens: 90,
      output_tokens: 12,
      cost_cents: 0.01,
      latency_ms: 300,
      ...attributes,
    });
    CrmAiRunsAPI.show.mockResolvedValue({
      data: {
        payload: {
          ...run(),
          steps: [
            step({ reason: 'chosen' }),
            step({ reason: 'switched' }),
            step({ reason: 'kept' }),
            step({ reason: 'low_confidence', confidence: 40 }),
            step({ reason: 'no_intent', intent: null }),
            step({ reason: 'agent_off' }),
            step({ reason: 'failed', error: 'timeout' }),
            step({ reason: 'passed', intent: null, model: null }),
          ],
        },
      },
    });
    const wrapper = await mountPage();
    await wrapper.get(id('ai-run-toggle')).trigger('click');
    await flushPromises();

    const steps = wrapper.findAll(id('ai-run-step'));
    const texts = steps.map(item => item.element.firstChild.data.trim());
    expect(texts.slice(0, 5)).toEqual([
      'The router Front desk chose Nina. Intent: Billing (92% sure).',
      'The router Front desk passed the conversation to Nina. Intent: Billing (92% sure).',
      'The router Front desk kept Nina. Intent: Billing (92% sure).',
      'The router Front desk was in doubt (Billing, 40% sure). Who answered: Nina.',
      'The router Front desk did not recognize the intent. Who answered: Nina.',
    ]);
    expect(texts[5]).toContain('its agent is off. Who answered: Nina.');
    expect(texts[6]).toContain('could not choose (');
    expect(texts[7]).toBe(
      'The router Front desk changed nothing: the conversation was passed to Nina on purpose.'
    );
    expect(steps[0].text()).toContain('90 input tokens');
    expect(steps[7].text()).not.toContain('input tokens');
  });

  it('filters by failure, agent and period through the address', async () => {
    const wrapper = await mountPage();
    expect(CrmAiRunsAPI.list).toHaveBeenLastCalledWith({
      failures: false,
      agentId: '',
      days: 7,
      page: 1,
    });

    await wrapper.get(id('ai-runs-only-failures')).trigger('click');
    await wrapper.get(id('ai-runs-agent')).setValue('4');
    await wrapper.get(id('ai-runs-period')).setValue('30');
    await flushPromises();

    expect(route.query).toEqual({ failures: '1', agent: '4', days: '30' });
    expect(CrmAiRunsAPI.list).toHaveBeenLastCalledWith({
      failures: true,
      agentId: 4,
      days: 30,
      page: 1,
    });
  });

  it('loads more without repeating a run', async () => {
    const wrapper = await mountPage([run()], 2);
    CrmAiRunsAPI.list.mockResolvedValue(answer([run(), run({ id: 2 })]));
    await wrapper.get(id('ai-runs-more')).trigger('click');
    await flushPromises();

    expect(wrapper.findAll(id('ai-run'))).toHaveLength(2);
    expect(wrapper.find(id('ai-runs-more')).exists()).toBe(false);
  });

  it('says when there is nothing and when it could not load', async () => {
    let wrapper = await mountPage([]);
    expect(wrapper.get(id('ai-runs-empty')).text()).toContain(
      'No runs in this period.'
    );

    CrmAiRunsAPI.list.mockRejectedValue(new Error('offline'));
    wrapper = mount(AiRunsList, {
      global: { stubs: { RouterLink: RouterLinkStub, Icon: true } },
    });
    await flushPromises();
    expect(wrapper.get('[role="alert"]').text()).toBe(
      'Could not load the runs.'
    );
  });
});

describe('run helpers', () => {
  it.each([
    [{}, 'REPLIED'],
    [{ delivery: { status: 'queued' } }, 'QUEUED'],
    [{ delivery: { status: 'partial' } }, 'PARTIAL'],
    [{ delivery: { status: 'not_sent' } }, 'NOT_DELIVERED'],
    [{ outcome: 'handoff' }, 'HANDOFF'],
    [{ outcome: 'handoff', problem: 'timeout' }, 'HANDOFF_FAILED'],
    [{ outcome: 'not_used' }, 'NOT_USED'],
    [{ outcome: 'not_sent', problem: 'timeout' }, 'NOT_SENT'],
    [{ outcome: 'running' }, 'RUNNING'],
    [{ outcome: 'running', problem: 'interrupted' }, 'INTERRUPTED'],
  ])('reads %o as %s', (attributes, status) => {
    expect(runStatus(run(attributes))).toBe(status);
    expect(pt.CRM_AI_RUNS.STATUS[status]).toBeTruthy();
  });

  it('has no link to an agent that is gone', () => {
    expect(
      runLink(run({ problem: 'model_not_found', agent_id: null }))
    ).toBeNull();
  });

  it('has a text in both languages for every code', () => {
    [en, pt].forEach(({ CRM_AI_RUNS: texts }) => {
      const codes = Object.keys(texts.CODES).filter(code => code !== 'OTHER');
      expect(codes.map(code => code.toLowerCase()).sort()).toEqual(
        [...CODES_TO_SOLVE, ...CODES_TO_EXPLAIN].sort()
      );
      CODES_TO_SOLVE.forEach(code =>
        expect(texts.CODES[code.toUpperCase()].DO).toBeTruthy()
      );
    });
  });
});
