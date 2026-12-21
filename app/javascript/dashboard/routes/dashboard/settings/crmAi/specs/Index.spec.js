import { mount, flushPromises } from '@vue/test-utils';
import Index from '../Index.vue';
import CrmAiAPI from 'dashboard/api/crmAi';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/crmAi', () => ({
  default: {
    getSettings: vi.fn(),
    updateSettings: vi.fn(),
    getUsages: vi.fn(),
  },
}));

const settingsResponse = ({ settings = {}, usage = {} } = {}) => ({
  data: {
    settings: {
      id: 1,
      enabled: true,
      monthly_budget_cents: null,
      provider: null,
      model: null,
      alert_threshold_percent: 80,
      ...settings,
    },
    usage: {
      timezone: 'America/Sao_Paulo',
      budget_cents: null,
      spent_cents: 0,
      remaining_cents: null,
      percent_used: null,
      threshold_reached: false,
      calls_total: 0,
      features: [],
      ...usage,
    },
  },
});

const usageRow = (overrides = {}) => ({
  id: 1,
  feature: 'agent',
  status: 'ok',
  error_code: null,
  provider: 'openai',
  model: 'gpt-6-luna',
  input_tokens: 1200,
  output_tokens: 300,
  cost_cents: 0.162,
  latency_ms: 850,
  source_type: null,
  source_id: null,
  conversation_id: 42,
  created_at: '2026-12-16T12:00:00Z',
  ...overrides,
});

const usagesResponse = (rows, nextPage = null) => ({
  data: { payload: rows, meta: { current_page: 1, next_page: nextPage } },
});

const mountPage = async () => {
  const wrapper = mount(Index, {
    global: {
      stubs: {
        Icon: true,
        Spinner: true,
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const field = (wrapper, testId) => wrapper.get(`[data-testid="${testId}"]`);
// Input repeats its data-testid on the wrapper and on the native field.
const input = (wrapper, testId) =>
  wrapper.get(`input[data-testid="${testId}"]`);
const submit = async wrapper => {
  await wrapper.get('[data-testid="ai-form"]').trigger('submit');
  await flushPromises();
};

describe('CRM AI costs and usage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAPI.getSettings.mockResolvedValue(settingsResponse());
    CrmAiAPI.updateSettings.mockImplementation(data =>
      Promise.resolve(settingsResponse({ settings: data }))
    );
    CrmAiAPI.getUsages.mockResolvedValue(usagesResponse([]));
  });

  it('starts with an empty limit, meaning no limit, and no provider fields', async () => {
    const wrapper = await mountPage();

    expect(input(wrapper, 'ai-budget').element.value).toBe('');
    expect(input(wrapper, 'ai-threshold').element.value).toBe('80');
    expect(wrapper.find('[data-testid="ai-provider"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="ai-model"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="ai-provider-key"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="ai-usage-bar"]').exists()).toBe(false);
    expect(wrapper.text()).toContain('CRM_AI.USAGE_CARD.NO_BUDGET');
    expect(wrapper.find('[data-testid="ai-usages-empty"]').exists()).toBe(true);
  });

  it('saves no limit as null, so the AI is not blocked', async () => {
    const wrapper = await mountPage();

    await submit(wrapper);

    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      monthly_budget_cents: null,
      alert_threshold_percent: 80,
    });
    expect(alert).toHaveBeenCalledWith('CRM_AI.SAVED');
  });

  it('lets the account admin edit the limit and the alert', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(
      settingsResponse({
        settings: { monthly_budget_cents: 10000, alert_threshold_percent: 90 },
      })
    );
    const wrapper = await mountPage();
    expect(input(wrapper, 'ai-budget').element.value).toBe('100.00');
    expect(input(wrapper, 'ai-threshold').element.value).toBe('90');

    await input(wrapper, 'ai-budget').setValue('150,50');
    await input(wrapper, 'ai-threshold').setValue('70');
    await submit(wrapper);

    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      monthly_budget_cents: 15050,
      alert_threshold_percent: 70,
    });
  });

  it('shows the cost of each call in dollars with the fractions of a cent', async () => {
    CrmAiAPI.getUsages.mockResolvedValue(
      usagesResponse([usageRow({ cost_cents: 0.88 })])
    );
    const wrapper = await mountPage();

    expect(wrapper.text()).toContain('$0.0088');
    expect(wrapper.text()).not.toContain('R$');
  });

  it('clears the limit when the field is emptied', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(
      settingsResponse({ settings: { monthly_budget_cents: 10000 } })
    );
    const wrapper = await mountPage();

    await input(wrapper, 'ai-budget').setValue('');
    await submit(wrapper);

    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      monthly_budget_cents: null,
      alert_threshold_percent: 80,
    });
  });

  it.each([
    ['ai-budget', '0', 'CRM_AI.VALIDATION.BUDGET'],
    ['ai-budget', 'cem', 'CRM_AI.VALIDATION.BUDGET'],
    ['ai-budget', 'R$ 150,00', 'CRM_AI.VALIDATION.BUDGET'],
    ['ai-threshold', '101', 'CRM_AI.VALIDATION.THRESHOLD'],
    ['ai-threshold', '0', 'CRM_AI.VALIDATION.THRESHOLD'],
  ])('rejects %s = %s without calling the server', async (id, value, text) => {
    const wrapper = await mountPage();

    await input(wrapper, id).setValue(value);
    await submit(wrapper);

    expect(CrmAiAPI.updateSettings).not.toHaveBeenCalled();
    expect(field(wrapper, 'ai-save-error').text()).toBe(text);
  });

  it('shows the server message when saving fails', async () => {
    CrmAiAPI.updateSettings.mockRejectedValue({
      response: { data: { message: 'Limite inválido' } },
    });
    const wrapper = await mountPage();

    await submit(wrapper);

    expect(field(wrapper, 'ai-save-error').text()).toBe('Limite inválido');
    expect(alert).not.toHaveBeenCalled();
  });

  it.each([
    [40, 'ok', 'bg-n-teal-9'],
    [85, 'alert', 'bg-n-amber-9'],
    [100, 'over', 'bg-n-ruby-9'],
  ])('paints the usage bar at %s%% as %s', async (percent, level, color) => {
    CrmAiAPI.getSettings.mockResolvedValue(
      settingsResponse({
        settings: { monthly_budget_cents: 10000 },
        usage: {
          budget_cents: 10000,
          spent_cents: percent * 100,
          percent_used: percent,
        },
      })
    );
    const wrapper = await mountPage();
    const bar = wrapper.get('[data-testid="ai-usage-bar"]');

    expect(bar.attributes('data-level')).toBe(level);
    expect(bar.classes()).toContain(color);
    expect(wrapper.find('[data-testid="ai-usage-over"]').exists()).toBe(
      level === 'over'
    );
  });

  it('lists recent usage with status badges and loads more', async () => {
    CrmAiAPI.getUsages
      .mockResolvedValueOnce(
        usagesResponse(
          [
            usageRow(),
            usageRow({
              id: 2,
              status: 'error',
              error_code: 'rate_limited',
              input_tokens: 0,
              output_tokens: 0,
              cost_cents: 0,
            }),
          ],
          2
        )
      )
      .mockResolvedValueOnce(
        usagesResponse([
          usageRow({
            id: 3,
            status: 'blocked_budget',
            error_code: 'over_budget',
            model: null,
            conversation_id: null,
          }),
        ])
      );
    const wrapper = await mountPage();

    expect(CrmAiAPI.getUsages).toHaveBeenCalledWith({});
    let badges = wrapper.findAll('[data-testid="ai-usage-status"]');
    expect(badges).toHaveLength(2);
    expect(badges[0].classes()).toContain('bg-n-teal-3');
    expect(badges[1].classes()).toContain('bg-n-ruby-3');
    expect(wrapper.text()).toContain('#42');

    await wrapper.get('[data-testid="ai-usages-load-more"]').trigger('click');
    await flushPromises();

    expect(CrmAiAPI.getUsages).toHaveBeenLastCalledWith({ page: 2 });
    badges = wrapper.findAll('[data-testid="ai-usage-status"]');
    expect(badges).toHaveLength(3);
    expect(badges[2].attributes('data-status')).toBe('blocked_budget');
    expect(badges[2].classes()).toContain('bg-n-slate-3');
    expect(wrapper.find('[data-testid="ai-usages-load-more"]').exists()).toBe(
      false
    );
  });

  it('shows an audio reply with the voice service, its characters and its errors', async () => {
    CrmAiAPI.getUsages.mockResolvedValueOnce(
      usagesResponse([
        usageRow({
          feature: 'voice_reply',
          provider: 'elevenlabs',
          model: 'eleven_multilingual_v2',
          input_tokens: 140,
          output_tokens: 0,
        }),
        usageRow({
          id: 2,
          feature: 'voice_sample',
          provider: 'openai',
          model: 'gpt-4o-mini-tts',
          status: 'error',
          error_code: 'voice_no_credits',
          input_tokens: 0,
          output_tokens: 0,
          cost_cents: 0,
        }),
      ])
    );
    const wrapper = await mountPage();
    const rows = wrapper.findAll('[data-testid="ai-usage-row"]');
    expect(rows[0].text()).toContain('ElevenLabs · eleven_multilingual_v2');
    expect(rows[0].text()).toContain('CRM_AI.USAGE.CHARACTERS');
    expect(rows[0].text()).not.toContain('300');
    expect(rows[1].text()).toContain('OpenAI · gpt-4o-mini-tts');
    expect(rows[1].get('[data-testid="ai-usage-error-code"]').text()).toBe(
      'CRM_AI.VOICE.ERRORS.NO_CREDITS'
    );
  });

  it('shows a retry when the settings fail to load', async () => {
    CrmAiAPI.getSettings.mockRejectedValueOnce(new Error('boom'));
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="ai-form"]').exists()).toBe(false);
    await wrapper.get('[data-testid="ai-retry"]').trigger('click');
    await flushPromises();

    expect(CrmAiAPI.getSettings).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-testid="ai-form"]').exists()).toBe(true);
  });
});
