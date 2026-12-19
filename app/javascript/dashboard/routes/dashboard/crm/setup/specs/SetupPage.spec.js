import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import CrmSetupAPI from 'dashboard/api/crmSetup';
import CrmAiAPI from 'dashboard/api/crmAi';
import SetupPage from '../SetupPage.vue';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  push: vi.fn(),
  resolve: vi.fn(location => ({ href: `/app/${location.name}` })),
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', () => ({
  useRouter: () => ({ push: mocks.push, resolve: mocks.resolve }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    currentAccount: ref({ id: 1, features: {} }),
  }),
}));
vi.mock('dashboard/helper/accountModules', () => ({
  isChannelCardOn: (_account, key) => key !== 'telegram',
}));
vi.mock('dashboard/api/crmSetup', () => ({
  default: { get: vi.fn(), finish: vi.fn() },
}));
vi.mock('dashboard/api/crmAi', () => ({
  default: { getSettings: vi.fn(), updateSettings: vi.fn() },
}));
vi.mock('dashboard/routes/dashboard/settings/crmAi/Provider.vue', () => ({
  default: {
    name: 'CrmAiProvider',
    props: ['showAgentless'],
    emits: ['updated'],
    template: '<div data-testid="provider-stub" />',
  },
}));
vi.mock('../SetupAssistant.vue', () => ({
  default: {
    name: 'SetupAssistantStub',
    props: ['providers'],
    emits: ['created'],
    template: '<div data-testid="setup-assistant-stub" />',
  },
}));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<header><h1>{{ title }}</h1><slot name="actions" /></header>',
  },
}));

const summary = (overrides = {}) => ({
  status: 'pending',
  inboxes: [],
  ai_providers: [],
  monthly_budget_cents: null,
  ai_agents_count: 0,
  ...overrides,
});

const mountPage = async () => {
  const wrapper = mount(SetupPage, {
    global: { stubs: { Spinner: true, RouterLink: true } },
  });
  await flushPromises();
  return wrapper;
};

const click = async (wrapper, testId) => {
  await wrapper.get(`[data-testid="${testId}"]`).trigger('click');
  await flushPromises();
};

describe('Configuração inicial', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmSetupAPI.get.mockResolvedValue({ data: summary() });
    CrmSetupAPI.finish.mockResolvedValue({ data: summary() });
    window.open = vi.fn();
  });

  it('starts on the channels and opens a channel in another tab', async () => {
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="setup-channels"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="setup-inboxes-empty"]').exists()).toBe(
      true
    );
    // A channel turned off for the account is not offered.
    expect(
      wrapper.find('[data-testid="setup-channel-telegram"]').exists()
    ).toBe(false);

    await click(wrapper, 'setup-channel-whatsapp');

    expect(mocks.resolve).toHaveBeenCalledWith({
      name: 'settings_inboxes_page_channel',
      params: { accountId: 1, sub_page: 'whatsapp' },
    });
    expect(window.open).toHaveBeenCalledWith(
      '/app/settings_inboxes_page_channel',
      '_blank',
      'noopener'
    );
  });

  it('lists the inboxes again after a refresh', async () => {
    const wrapper = await mountPage();
    CrmSetupAPI.get.mockResolvedValue({
      data: summary({ inboxes: [{ id: 3, name: 'WhatsApp Loja' }] }),
    });

    await click(wrapper, 'setup-inboxes-refresh');

    expect(wrapper.get('[data-testid="setup-inboxes"]').text()).toContain(
      'WhatsApp Loja'
    );
  });

  it('shows the keys without the agentless AI on the AI step', async () => {
    const wrapper = await mountPage();

    await click(wrapper, 'setup-next');

    expect(wrapper.find('[data-testid="setup-ai"]').exists()).toBe(true);
    const provider = wrapper.findComponent({ name: 'CrmAiProvider' });
    expect(provider.props('showAgentless')).toBe(false);

    provider.vm.$emit('updated', {
      settings: { monthly_budget_cents: null, alert_threshold_percent: 80 },
      provider_status: {
        providers: [
          { id: 'openai', key_present: false },
          { id: 'anthropic', key_present: true },
        ],
      },
    });
    await flushPromises();

    expect(wrapper.find('[data-testid="setup-ai-ready"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="setup-budget"]').exists()).toBe(true);
  });

  it('saves the monthly limit in cents and refuses an invalid one', async () => {
    CrmAiAPI.updateSettings.mockResolvedValue({
      data: { settings: { monthly_budget_cents: 1000 } },
    });
    const wrapper = await mountPage();
    await click(wrapper, 'setup-next');
    wrapper.findComponent({ name: 'CrmAiProvider' }).vm.$emit('updated', {
      settings: { monthly_budget_cents: null, alert_threshold_percent: 70 },
      provider_status: { providers: [] },
    });
    await flushPromises();
    expect(wrapper.find('[data-testid="setup-ai-not-ready"]').exists()).toBe(
      true
    );

    await wrapper.get('[data-testid="setup-budget-input"] input').setValue('0');
    await wrapper.get('[data-testid="setup-budget"]').trigger('submit');
    await flushPromises();
    expect(CrmAiAPI.updateSettings).not.toHaveBeenCalled();
    expect(wrapper.find('[data-testid="setup-budget-error"]').exists()).toBe(
      true
    );

    await wrapper
      .get('[data-testid="setup-budget-input"] input')
      .setValue('10,00');
    await wrapper.get('[data-testid="setup-budget"]').trigger('submit');
    await flushPromises();
    expect(CrmAiAPI.updateSettings).toHaveBeenCalledWith({
      monthly_budget_cents: 1000,
      alert_threshold_percent: 70,
    });
    expect(mocks.alert).toHaveBeenCalledWith('CRM_SETUP.AI.BUDGET_SAVED');
  });

  it('asks for the key before creating the first agent', async () => {
    const wrapper = await mountPage();

    await click(wrapper, 'setup-step-agent');

    expect(wrapper.find('[data-testid="setup-agent-need-key"]').exists()).toBe(
      true
    );
    expect(
      wrapper.get('[data-testid="setup-agent-new"]').attributes('disabled')
    ).toBeDefined();
  });

  it('opens the agent form in another tab once a key is saved', async () => {
    CrmSetupAPI.get.mockResolvedValue({
      data: summary({ ai_providers: ['gemini'] }),
    });
    const wrapper = await mountPage();

    await click(wrapper, 'setup-step-agent');
    await click(wrapper, 'setup-agent-new');

    expect(mocks.resolve).toHaveBeenCalledWith({
      name: 'crm_ai_agents_new',
      params: { accountId: 1 },
    });
    expect(window.open).toHaveBeenCalled();
  });

  it('offers the assistant once a key is saved and refreshes after it creates', async () => {
    CrmSetupAPI.get.mockResolvedValue({
      data: summary({
        ai_providers: ['gemini'],
        assistant_providers: [{ id: 'gemini', model: 'gemini-3.5-flash-lite' }],
      }),
    });
    const wrapper = await mountPage();

    await click(wrapper, 'setup-step-agent');

    const assistant = wrapper.findComponent({ name: 'SetupAssistantStub' });
    expect(assistant.props('providers')).toEqual([
      { id: 'gemini', model: 'gemini-3.5-flash-lite' },
    ]);
    expect(wrapper.find('[data-testid="setup-agent-manual"]').exists()).toBe(
      true
    );

    CrmSetupAPI.get.mockResolvedValue({
      data: summary({ ai_providers: ['gemini'], ai_agents_count: 1 }),
    });
    const loads = CrmSetupAPI.get.mock.calls.length;
    assistant.vm.$emit('created', { agent_id: 7 });
    await flushPromises();

    expect(CrmSetupAPI.get).toHaveBeenCalledTimes(loads + 1);
    expect(wrapper.text()).toContain('CRM_SETUP.AGENT.HAS_AGENTS');
  });

  it('hides the assistant without a key', async () => {
    const wrapper = await mountPage();

    await click(wrapper, 'setup-step-agent');

    expect(wrapper.findComponent({ name: 'SetupAssistantStub' }).exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="setup-agent-manual"]').exists()).toBe(
      false
    );
  });

  it('shows what is ready on the last step and finishes on the AI agents page', async () => {
    CrmSetupAPI.get.mockResolvedValue({
      data: summary({
        inboxes: [{ id: 3, name: 'Site' }],
        ai_providers: ['openai'],
        ai_agents_count: 0,
      }),
    });
    const wrapper = await mountPage();

    await click(wrapper, 'setup-step-done');

    const check = name =>
      wrapper
        .get(`[data-testid="setup-check-${name}"]`)
        .attributes('data-done');
    expect(check('channels')).toBe('true');
    expect(check('key')).toBe('true');
    expect(check('budget')).toBe('false');
    expect(check('agent')).toBe('false');
    expect(wrapper.get('[data-testid="setup-done-title"]').text()).toBe(
      'CRM_SETUP.DONE.TITLE_PENDING'
    );

    await click(wrapper, 'setup-finish');

    expect(CrmSetupAPI.finish).toHaveBeenCalledWith('done');
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'crm_ai_agents_index',
      params: { accountId: 1 },
    });
  });

  it('says all set when only optional items are missing', async () => {
    CrmSetupAPI.get.mockResolvedValue({
      data: summary({
        inboxes: [{ id: 3, name: 'Site' }],
        ai_providers: ['openai'],
        ai_agents_count: 1,
      }),
    });
    const wrapper = await mountPage();

    await click(wrapper, 'setup-step-done');

    expect(wrapper.get('[data-testid="setup-done-title"]').text()).toBe(
      'CRM_SETUP.DONE.TITLE'
    );
  });

  it('opens the full guide in another tab from the last step', async () => {
    const wrapper = await mountPage();

    await click(wrapper, 'setup-step-done');
    await click(wrapper, 'setup-done-guide');

    expect(mocks.resolve).toHaveBeenCalledWith({
      name: 'crm_setup_guide',
      params: { accountId: 1 },
    });
    expect(window.open).toHaveBeenCalledWith(
      '/app/crm_setup_guide',
      '_blank',
      'noopener'
    );
  });

  it('can be left at any step', async () => {
    const wrapper = await mountPage();

    await click(wrapper, 'setup-exit');

    expect(CrmSetupAPI.finish).toHaveBeenCalledWith('skipped');
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'home',
      params: { accountId: 1 },
    });
  });

  it('stays on the page and warns when leaving fails', async () => {
    CrmSetupAPI.finish.mockRejectedValue(new Error('offline'));
    const wrapper = await mountPage();

    await click(wrapper, 'setup-exit');

    expect(mocks.push).not.toHaveBeenCalled();
    expect(mocks.alert).toHaveBeenCalledWith('CRM_SETUP.SAVE_ERROR');
  });

  it('offers a retry when the setup cannot load', async () => {
    CrmSetupAPI.get.mockRejectedValueOnce(new Error('offline'));
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="setup-channels"]').exists()).toBe(false);

    await click(wrapper, 'setup-retry');

    expect(wrapper.find('[data-testid="setup-channels"]').exists()).toBe(true);
  });
});
