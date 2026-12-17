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

const providers = [
  { id: 'openai', configured: true, models: ['gpt-6-luna', 'gpt-6-sol'] },
  { id: 'anthropic', configured: false, models: ['claude-sonnet-5'] },
  { id: 'gemini', configured: false, models: ['gemini-3.5-flash'] },
];

const settingsResponse = ({
  settings = {},
  usage = {},
  providerStatus = {},
} = {}) => ({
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
    provider_status: {
      configured: true,
      default_provider: 'openai',
      effective_provider: 'openai',
      effective_model: 'gpt-6-luna',
      providers,
      ...providerStatus,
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
        'woot-loading-state': true,
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const select = (wrapper, testId) =>
  wrapper.get(`[data-testid="${testId}"] select`);
const submit = async wrapper => {
  await wrapper.get('[data-testid="ai-form"]').trigger('submit');
  await flushPromises();
};

describe('CRM AI settings page', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAPI.getSettings.mockResolvedValue(settingsResponse());
    CrmAiAPI.updateSettings.mockImplementation(data =>
      Promise.resolve(settingsResponse({ settings: data }))
    );
    CrmAiAPI.getUsages.mockResolvedValue(usagesResponse([]));
  });

  it('starts with nothing preselected and no on/off switch', async () => {
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="ai-enabled"]').exists()).toBe(false);
    expect(select(wrapper, 'ai-provider').element.value).toBe('');
    expect(select(wrapper, 'ai-model').element.value).toBe('');
    expect(select(wrapper, 'ai-provider').findAll('option')[0].text()).toBe(
      'CRM_AI.FORM.DEFAULT_OPTION'
    );
    expect(wrapper.find('[data-testid="ai-provider-missing"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="ai-usage-bar"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="ai-usages-empty"]').exists()).toBe(true);
  });

  it('shows the budget and the alert read-only, set by the platform administrator', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(
      settingsResponse({
        settings: {
          monthly_budget_cents: 15050,
          provider: 'openai',
          model: 'gpt-6-sol',
          alert_threshold_percent: 70,
        },
        usage: { budget_cents: 15050, spent_cents: 2500, percent_used: 16.6 },
      })
    );
    const wrapper = await mountPage();
    const card = wrapper.get('[data-testid="ai-budget-card"]');

    expect(card.findAll('input')).toHaveLength(0);
    expect(wrapper.find('[data-testid="ai-budget"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="ai-threshold"]').exists()).toBe(false);
    expect(wrapper.get('[data-testid="ai-budget-limit"]').text()).toMatch(
      /R\$\s?150\.50/
    );
    expect(wrapper.get('[data-testid="ai-budget-alert"]').text()).toBe(
      'CRM_AI.BUDGET_CARD.ALERT_VALUE'
    );
    expect(wrapper.get('[data-testid="ai-budget-managed"]').text()).toBe(
      'CRM_AI.BUDGET_CARD.MANAGED'
    );
    expect(wrapper.get('[data-testid="ai-usage-spent"]').text()).toBe(
      'CRM_AI.USAGE_CARD.SPENT_OF'
    );
    expect(select(wrapper, 'ai-provider').element.value).toBe('openai');
    expect(select(wrapper, 'ai-model').element.value).toBe('gpt-6-sol');
  });

  it('shows the missing budget in amber, without asking the admin to set it', async () => {
    const wrapper = await mountPage();
    const limit = wrapper.get('[data-testid="ai-budget-limit"]');

    expect(limit.text()).toBe('CRM_AI.BUDGET_CARD.NO_LIMIT');
    expect(limit.classes()).toContain('text-n-amber-11');
    expect(limit.classes()).not.toContain('text-n-ruby-11');
  });

  it('saves only the provider and model, never the budget', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(
      settingsResponse({
        settings: { monthly_budget_cents: 10000, alert_threshold_percent: 90 },
      })
    );
    const wrapper = await mountPage();

    await submit(wrapper);

    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      provider: null,
      model: null,
    });
    expect(alert).toHaveBeenCalledWith('CRM_AI.SAVED');
  });

  it('resets the model when the provider changes', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(
      settingsResponse({
        settings: {
          monthly_budget_cents: 10000,
          provider: 'openai',
          model: 'gpt-6-sol',
        },
      })
    );
    const wrapper = await mountPage();

    await select(wrapper, 'ai-provider').setValue('anthropic');
    expect(select(wrapper, 'ai-model').element.value).toBe('');
    const models = select(wrapper, 'ai-model')
      .findAll('option')
      .map(option => option.element.value);
    expect(models).toEqual(['', 'claude-sonnet-5']);

    await select(wrapper, 'ai-model').setValue('claude-sonnet-5');
    await submit(wrapper);
    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      provider: 'anthropic',
      model: 'claude-sonnet-5',
    });
  });

  it('shows the server message when saving fails', async () => {
    CrmAiAPI.updateSettings.mockRejectedValue({
      response: { data: { message: 'Provedor inválido' } },
    });
    const wrapper = await mountPage();

    await submit(wrapper);

    expect(wrapper.get('[data-testid="ai-save-error"]').text()).toBe(
      'Provedor inválido'
    );
    expect(alert).not.toHaveBeenCalled();
  });

  it('asks for the key in Super Admin when no provider is configured', async () => {
    CrmAiAPI.getSettings.mockResolvedValue(
      settingsResponse({
        providerStatus: { configured: false, effective_model: null },
      })
    );
    const wrapper = await mountPage();

    expect(wrapper.get('[data-testid="ai-provider-missing"]').text()).toBe(
      'CRM_AI.PROVIDER_MISSING'
    );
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
