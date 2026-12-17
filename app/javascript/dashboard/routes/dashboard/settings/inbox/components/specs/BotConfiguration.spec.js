import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import BotConfiguration from '../BotConfiguration.vue';

const mocks = vi.hoisted(() => ({ alert: vi.fn(), unlinkAll: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock(
  'dashboard/routes/dashboard/crm/aiAgents/components/InboxAiAgents.vue',
  async () => {
    const { defineComponent: define, h: render } = await import('vue');
    return {
      default: define({
        name: 'InboxAiAgents',
        props: { inboxId: [Number, String], locked: Boolean },
        emits: ['linkedCount'],
        setup(_, { expose }) {
          expose({ unlinkAll: mocks.unlinkAll });
          return () => render('section', { 'data-testid': 'agents-stub' });
        },
      }),
    };
  }
);

const buildStore = ({
  activeBot = {},
  flag = true,
  dialogflowHooks = [],
} = {}) => {
  const actions = {
    get: vi.fn(),
    fetchAgentBotInbox: vi.fn(),
    setAgentBotInbox: vi.fn(),
    disconnectBot: vi.fn(),
  };
  const store = createStore({
    getters: { getCurrentAccountId: () => 1 },
    modules: {
      accounts: {
        namespaced: true,
        getters: { isFeatureEnabledonAccount: () => () => flag },
      },
      integrations: {
        namespaced: true,
        getters: {
          getIntegration: () => id =>
            id === 'dialogflow' ? { id, hooks: dialogflowHooks } : {},
        },
        actions: { get: vi.fn() },
      },
      agentBots: {
        namespaced: true,
        getters: {
          getBots: () => [{ id: 9, name: 'Claude' }],
          getUIFlags: () => ({}),
          getActiveAgentBot: () => () => activeBot,
        },
        actions,
      },
    },
  });
  return { store, actions };
};

const mountTab = async options => {
  const { store, actions } = buildStore(options);
  const wrapper = mount(BotConfiguration, {
    props: { inbox: { id: 7 } },
    global: {
      plugins: [store],
      mocks: {
        $t: (key, vars) => (vars ? `${key} ${JSON.stringify(vars)}` : key),
        $route: { params: {} },
      },
      stubs: {
        SelectInput: { template: '<select />' },
        SettingsFieldSection: {
          template: '<div><slot /><slot name="extra" /></div>',
        },
        LoadingState: true,
      },
    },
  });
  await flushPromises();
  return { wrapper, actions };
};

const agentsStub = wrapper => wrapper.findComponent({ name: 'InboxAiAgents' });

describe('Inbox automation mode (internal agents or external bot)', () => {
  beforeEach(() => vi.clearAllMocks());

  it('starts on internal agents when nothing answers yet', async () => {
    const { wrapper } = await mountTab();

    expect(
      wrapper.get('[data-testid="inbox-mode-crm_ai_agents"] input').element
        .checked
    ).toBe(true);
    expect(agentsStub(wrapper).isVisible()).toBe(true);
    expect(agentsStub(wrapper).props('locked')).toBe(false);
    expect(wrapper.find('[data-testid="inbox-external-bot"]').exists()).toBe(
      false
    );
  });

  it('opens on the external bot when one is connected and locks the internal agents', async () => {
    const { wrapper, actions } = await mountTab({
      activeBot: { id: 9, name: 'Claude' },
    });

    expect(
      wrapper.get('[data-testid="inbox-mode-external_bot"] input').element
        .checked
    ).toBe(true);
    expect(wrapper.find('[data-testid="inbox-external-bot"]').exists()).toBe(
      true
    );
    expect(agentsStub(wrapper).props('locked')).toBe(true);

    await wrapper
      .get('[data-testid="inbox-mode-crm_ai_agents"] input')
      .trigger('change');
    expect(
      wrapper.get('[data-testid="inbox-mode-conflict-bot"]').text()
    ).toContain('Claude');
    await wrapper
      .get('[data-testid="inbox-mode-disconnect-bot"]')
      .trigger('click');
    expect(actions.disconnectBot).toHaveBeenCalled();
  });

  it('asks to remove the internal agents before an external bot can be connected', async () => {
    mocks.unlinkAll.mockResolvedValue(true);
    const { wrapper } = await mountTab();
    agentsStub(wrapper).vm.$emit('linkedCount', 2);
    await wrapper.vm.$nextTick();

    await wrapper
      .get('[data-testid="inbox-mode-external_bot"] input')
      .trigger('change');
    expect(wrapper.find('[data-testid="inbox-external-bot"]').exists()).toBe(
      false
    );
    expect(
      wrapper.get('[data-testid="inbox-mode-conflict-agents"]').text()
    ).toContain('"count":2');

    await wrapper
      .get('[data-testid="inbox-mode-unlink-agents"]')
      .trigger('click');
    await flushPromises();
    expect(mocks.unlinkAll).toHaveBeenCalled();
    expect(mocks.alert).toHaveBeenCalledWith('CRM_AI_AGENTS.INBOX.UNLINKED');

    agentsStub(wrapper).vm.$emit('linkedCount', 0);
    await wrapper.vm.$nextTick();
    expect(wrapper.find('[data-testid="inbox-external-bot"]').exists()).toBe(
      true
    );
  });

  it('treats Dialogflow on this inbox as the external mode and locks the internal agents', async () => {
    const { wrapper } = await mountTab({
      dialogflowHooks: [
        { status: true, inbox: { id: 3 } },
        { status: true, inbox: { id: 7 } },
      ],
    });

    expect(
      wrapper.get('[data-testid="inbox-mode-external_bot"] input').element
        .checked
    ).toBe(true);
    expect(agentsStub(wrapper).props('locked')).toBe(true);

    await wrapper
      .get('[data-testid="inbox-mode-crm_ai_agents"] input')
      .trigger('change');
    expect(
      wrapper.find('[data-testid="inbox-mode-conflict-dialogflow"]').exists()
    ).toBe(true);
  });

  it('ignores Dialogflow hooks of other inboxes or turned off', async () => {
    const { wrapper } = await mountTab({
      dialogflowHooks: [
        { status: true, inbox: { id: 3 } },
        { status: false, inbox: { id: 7 } },
      ],
    });

    expect(agentsStub(wrapper).props('locked')).toBe(false);
    expect(
      wrapper.find('[data-testid="inbox-mode-conflict-dialogflow"]').exists()
    ).toBe(false);
  });

  it('shows only the internal agents when external bots are off for the account', async () => {
    const { wrapper } = await mountTab({ flag: false });

    expect(wrapper.find('[data-testid="inbox-automation-mode"]').exists()).toBe(
      false
    );
    expect(agentsStub(wrapper).isVisible()).toBe(true);
  });
});
