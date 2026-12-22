import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import BotConfiguration from '../BotConfiguration.vue';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  unlinkAll: vi.fn(),
  reload: vi.fn(),
  linked: 0,
  loads: true,
  chatbotUnlinkAll: vi.fn(),
  chatbotReload: vi.fn(),
  chatbots: 0,
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock(
  'dashboard/routes/dashboard/crm/aiAgents/components/InboxAiAgents.vue',
  async () => {
    const {
      defineComponent: define,
      h: render,
      onMounted,
    } = await import('vue');
    return {
      default: define({
        name: 'InboxAiAgents',
        props: { inboxId: [Number, String], locked: Boolean, voice: Boolean },
        emits: ['linkedCount', 'loaded'],
        setup(_, { expose, emit }) {
          expose({ unlinkAll: mocks.unlinkAll, reload: mocks.reload });
          onMounted(() => {
            if (mocks.loads === null) return;
            emit('linkedCount', mocks.linked);
            emit('loaded', mocks.loads);
          });
          return () => render('section', { 'data-testid': 'agents-stub' });
        },
      }),
    };
  }
);

vi.mock(
  'dashboard/routes/dashboard/crm/chatbots/components/InboxChatbots.vue',
  async () => {
    const {
      defineComponent: define,
      h: render,
      onMounted,
    } = await import('vue');
    return {
      default: define({
        name: 'InboxChatbots',
        props: { inboxId: [Number, String], locked: Boolean },
        emits: ['linkedCount', 'loaded'],
        setup(_, { expose, emit }) {
          expose({
            unlinkAll: mocks.chatbotUnlinkAll,
            reload: mocks.chatbotReload,
          });
          onMounted(() => {
            emit('linkedCount', mocks.chatbots);
            emit('loaded', true);
          });
          return () => render('section', { 'data-testid': 'chatbots-stub' });
        },
      }),
    };
  }
);

const DialogStub = {
  name: 'Dialog',
  props: ['isLoading', 'disableClose'],
  emits: ['confirm', 'close'],
  data: () => ({ isOpen: false }),
  methods: {
    open() {
      this.isOpen = true;
    },
    close() {
      this.isOpen = false;
      this.$emit('close');
    },
  },
  template: '<div v-if="isOpen" data-testid="dialog"><slot /></div>',
};

const buildStore = ({
  activeBot = {},
  flag = true,
  dialogflowHooks = [],
  aiAgents = true,
  chatbots = false,
  botsLoad = true,
  integrationsLoad = true,
} = {}) => {
  const actions = {
    get: vi.fn().mockResolvedValue(botsLoad),
    fetchAgentBotInbox: vi.fn(),
    setAgentBotInbox: vi.fn(),
    disconnectBot: vi.fn(),
    turnOffAutomation: vi.fn(),
  };
  const store = createStore({
    getters: { getCurrentAccountId: () => 1 },
    modules: {
      accounts: {
        namespaced: true,
        getters: {
          isFeatureEnabledonAccount: () => () => flag,
          getAccount: () => () => ({
            id: 1,
            features: { ai_agents: aiAgents, chatbots },
          }),
        },
      },
      integrations: {
        namespaced: true,
        getters: {
          getIntegration: () => id =>
            id === 'dialogflow' ? { id, hooks: dialogflowHooks } : {},
        },
        actions: { get: vi.fn().mockResolvedValue(integrationsLoad) },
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
    props: { inbox: options?.inbox || { id: 7 } },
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
        ConfirmDialog: DialogStub,
      },
    },
  });
  await flushPromises();
  return { wrapper, actions };
};

const agentsStub = wrapper => wrapper.findComponent({ name: 'InboxAiAgents' });
const chatbotsStub = wrapper =>
  wrapper.findComponent({ name: 'InboxChatbots' });
const modes = wrapper =>
  wrapper
    .findAll('[data-testid="inbox-automation-mode"] input')
    .map(input => input.element.value);
const dialog = wrapper => wrapper.findComponent({ name: 'Dialog' });
const radio = (wrapper, mode) =>
  wrapper.get(`[data-testid="inbox-mode-${mode}"] input`);
const checkedModes = wrapper =>
  wrapper
    .findAll('[data-testid="inbox-automation-mode"] input')
    .filter(input => input.element.checked)
    .map(input => input.element.value);

describe('Inbox automation mode (internal agents, external bot or none)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.linked = 0;
    mocks.loads = true;
    mocks.chatbots = 0;
  });

  it('opens on "None" when nothing answers in the inbox', async () => {
    const { wrapper } = await mountTab();

    expect(checkedModes(wrapper)).toEqual(['none']);
    expect(wrapper.get('[data-testid="inbox-mode-none"]').text()).toContain(
      'CRM_AI_AGENTS.INBOX.MODE.ACTIVE'
    );
    expect(agentsStub(wrapper).isVisible()).toBe(false);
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

  it('opens on the internal agents when the inbox has one', async () => {
    mocks.linked = 1;
    const { wrapper } = await mountTab();

    expect(checkedModes(wrapper)).toEqual(['crm_ai_agents']);
    expect(agentsStub(wrapper).isVisible()).toBe(true);
    expect(agentsStub(wrapper).props('locked')).toBe(false);
  });

  it('marks nothing until it knows who answers, nor when it cannot know', async () => {
    mocks.loads = null;
    const { wrapper } = await mountTab();
    expect(checkedModes(wrapper)).toEqual([]);
    expect(radio(wrapper, 'none').element.disabled).toBe(true);

    agentsStub(wrapper).vm.$emit('loaded', false);
    await flushPromises();
    expect(checkedModes(wrapper)).toEqual([]);
    expect(wrapper.find('[data-testid="inbox-mode-load-error"]').exists()).toBe(
      true
    );

    await radio(wrapper, 'none').setValue(true);
    expect(dialog(wrapper).text()).toContain(
      'CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.UNKNOWN'
    );
  });

  // The store actions swallow the error and resolve to false.
  it.each([
    ['the bots', { botsLoad: false }],
    ['the integrations', { integrationsLoad: false }],
  ])(
    'does not say "None" is in use when %s could not be loaded',
    async (_name, options) => {
      const { wrapper } = await mountTab(options);

      expect(checkedModes(wrapper)).toEqual([]);
      expect(wrapper.text()).not.toContain('CRM_AI_AGENTS.INBOX.MODE.ACTIVE');
      expect(
        wrapper.find('[data-testid="inbox-mode-load-error"]').exists()
      ).toBe(true);

      await radio(wrapper, 'none').setValue(true);
      expect(dialog(wrapper).text()).toContain(
        'CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.UNKNOWN'
      );
    }
  );

  it('shows the list to choose from, still on "None" until an agent or router is chosen', async () => {
    const { wrapper } = await mountTab();

    await radio(wrapper, 'crm_ai_agents').setValue(true);
    expect(agentsStub(wrapper).isVisible()).toBe(true);
    expect(
      wrapper.find('[data-testid="inbox-mode-nothing-chosen"]').exists()
    ).toBe(true);
    expect(wrapper.get('[data-testid="inbox-mode-none"]').text()).toContain(
      'CRM_AI_AGENTS.INBOX.MODE.ACTIVE'
    );

    // Leaving and coming back.
    const { wrapper: reopened } = await mountTab();
    expect(checkedModes(reopened)).toEqual(['none']);
  });

  it('goes back to "None" without asking when nothing was connected', async () => {
    const { wrapper, actions } = await mountTab();

    await radio(wrapper, 'external_bot').setValue(true);
    await radio(wrapper, 'none').setValue(true);

    expect(checkedModes(wrapper)).toEqual(['none']);
    expect(dialog(wrapper).text()).toBe('');
    expect(actions.turnOffAutomation).not.toHaveBeenCalled();
  });

  it('asks before turning off and changes nothing when cancelled', async () => {
    mocks.linked = 1;
    const { wrapper, actions } = await mountTab();

    await radio(wrapper, 'none').setValue(true);
    expect(dialog(wrapper).text()).toContain(
      'CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.AGENTS'
    );
    expect(checkedModes(wrapper)).toEqual(['none']);

    dialog(wrapper).vm.close();
    await flushPromises();
    expect(checkedModes(wrapper)).toEqual(['crm_ai_agents']);
    expect(agentsStub(wrapper).isVisible()).toBe(true);
    expect(actions.turnOffAutomation).not.toHaveBeenCalled();
  });

  it('turns off the internal agents of the inbox once confirmed', async () => {
    mocks.linked = 1;
    const { wrapper, actions } = await mountTab();
    mocks.reload.mockImplementation(async () =>
      agentsStub(wrapper).vm.$emit('linkedCount', 0)
    );

    await radio(wrapper, 'none').setValue(true);
    dialog(wrapper).vm.$emit('confirm');
    await flushPromises();

    expect(actions.turnOffAutomation).toHaveBeenCalledWith(expect.anything(), {
      inboxId: 7,
    });
    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.DONE'
    );
    expect(dialog(wrapper).text()).toBe('');
    expect(checkedModes(wrapper)).toEqual(['none']);
    expect(agentsStub(wrapper).isVisible()).toBe(false);
  });

  it('names the external bot and Dialogflow, and keeps the mode when it fails', async () => {
    const { wrapper, actions } = await mountTab({
      activeBot: { id: 9, name: 'Claude' },
      dialogflowHooks: [{ status: true, inbox: { id: 7 } }],
    });
    actions.turnOffAutomation.mockRejectedValue(new Error('offline'));

    await radio(wrapper, 'none').setValue(true);
    expect(dialog(wrapper).text()).toContain('{"name":"Claude"}');
    expect(dialog(wrapper).text()).toContain(
      'CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.DIALOGFLOW'
    );
    dialog(wrapper).vm.$emit('confirm');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.ERROR'
    );
    expect(checkedModes(wrapper)).toEqual(['external_bot']);
  });

  it('keeps the list open after the last agent is unchecked', async () => {
    mocks.linked = 1;
    const { wrapper } = await mountTab();

    agentsStub(wrapper).vm.$emit('linkedCount', 0);
    await wrapper.vm.$nextTick();

    expect(checkedModes(wrapper)).toEqual(['crm_ai_agents']);
    expect(agentsStub(wrapper).isVisible()).toBe(true);
  });

  it('asks to remove the internal agents before an external bot can be connected', async () => {
    mocks.unlinkAll.mockResolvedValue(true);
    const { wrapper } = await mountTab();
    agentsStub(wrapper).vm.$emit('linkedCount', 1);
    await wrapper.vm.$nextTick();

    await wrapper
      .get('[data-testid="inbox-mode-external_bot"] input')
      .trigger('change');
    expect(wrapper.find('[data-testid="inbox-external-bot"]').exists()).toBe(
      false
    );
    expect(
      wrapper.get('[data-testid="inbox-mode-conflict-agents"]').text()
    ).toContain('CRM_AI_AGENTS.INBOX.MODE.AGENTS_IN_USE');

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

  it('offers only what the account has, plus "None"', async () => {
    const { wrapper } = await mountTab({ flag: false });
    expect(
      wrapper.find('[data-testid="inbox-mode-external_bot"]').exists()
    ).toBe(false);
    await radio(wrapper, 'crm_ai_agents').setValue(true);
    expect(agentsStub(wrapper).isVisible()).toBe(true);

    const { wrapper: noAi } = await mountTab({ aiAgents: false });
    expect(noAi.find('[data-testid="inbox-mode-crm_ai_agents"]').exists()).toBe(
      false
    );
    expect(checkedModes(noAi)).toEqual(['none']);

    const { wrapper: nothing } = await mountTab({
      flag: false,
      aiAgents: false,
    });
    expect(nothing.find('[data-testid="inbox-automation-mode"]').exists()).toBe(
      false
    );
  });

  describe('chatbots', () => {
    it('offers the five modes in order, without the AI one when the account has no AI agents', async () => {
      const { wrapper } = await mountTab({ chatbots: true });
      expect(modes(wrapper)).toEqual([
        'crm_ai_agents',
        'external_bot',
        'chatbot',
        'chatbot_and_ai',
        'none',
      ]);
      expect(chatbotsStub(wrapper).isVisible()).toBe(false);

      const { wrapper: noAi } = await mountTab({
        chatbots: true,
        aiAgents: false,
      });
      expect(modes(noAi)).toEqual(['external_bot', 'chatbot', 'none']);
      expect(agentsStub(noAi).exists()).toBe(false);

      const { wrapper: off } = await mountTab();
      expect(chatbotsStub(off).exists()).toBe(false);
    });

    it('opens on "Chatbot" or on "Chatbot + Internal agent" by what the inbox has', async () => {
      mocks.chatbots = 1;
      const { wrapper } = await mountTab({ chatbots: true });
      expect(checkedModes(wrapper)).toEqual(['chatbot']);
      expect(chatbotsStub(wrapper).isVisible()).toBe(true);
      expect(agentsStub(wrapper).isVisible()).toBe(false);

      mocks.linked = 1;
      const { wrapper: both } = await mountTab({ chatbots: true });
      expect(checkedModes(both)).toEqual(['chatbot_and_ai']);
      expect(chatbotsStub(both).isVisible()).toBe(true);
      expect(agentsStub(both).isVisible()).toBe(true);
      expect(
        both.find('[data-testid="inbox-mode-conflict-agents"]').exists()
      ).toBe(false);
    });

    it('asks to remove the AI agent to use only the chatbot', async () => {
      mocks.chatbots = 1;
      mocks.linked = 1;
      mocks.unlinkAll.mockResolvedValue(true);
      const { wrapper } = await mountTab({ chatbots: true });

      await radio(wrapper, 'chatbot').setValue(true);
      expect(
        wrapper.get('[data-testid="inbox-mode-conflict-agents"]').text()
      ).toContain('CRM_AI_AGENTS.INBOX.MODE.AGENTS_IN_USE');
      await wrapper
        .get('[data-testid="inbox-mode-unlink-agents"]')
        .trigger('click');
      await flushPromises();
      expect(mocks.unlinkAll).toHaveBeenCalled();

      agentsStub(wrapper).vm.$emit('linkedCount', 0);
      await wrapper.vm.$nextTick();
      expect(checkedModes(wrapper)).toEqual(['chatbot']);
      expect(
        wrapper.find('[data-testid="inbox-mode-conflict-agents"]').exists()
      ).toBe(false);
    });

    it('moves to "Chatbot + Internal agent" when a chatbot is checked next to an AI agent', async () => {
      mocks.linked = 1;
      const { wrapper } = await mountTab({ chatbots: true });
      expect(checkedModes(wrapper)).toEqual(['crm_ai_agents']);

      await radio(wrapper, 'chatbot').setValue(true);
      chatbotsStub(wrapper).vm.$emit('linkedCount', 1);
      await wrapper.vm.$nextTick();

      expect(checkedModes(wrapper)).toEqual(['chatbot_and_ai']);
      expect(
        wrapper.find('[data-testid="inbox-mode-conflict-agents"]').exists()
      ).toBe(false);
      expect(agentsStub(wrapper).isVisible()).toBe(true);
    });

    it('asks to remove the chatbot to use only the AI agents or an external bot', async () => {
      mocks.chatbots = 1;
      mocks.chatbotUnlinkAll.mockResolvedValue(true);
      const { wrapper } = await mountTab({ chatbots: true });

      await radio(wrapper, 'crm_ai_agents').setValue(true);
      expect(
        wrapper.get('[data-testid="inbox-mode-conflict-chatbots"]').text()
      ).toContain('CRM_AI_AGENTS.INBOX.MODE.CHATBOTS_IN_USE');
      expect(chatbotsStub(wrapper).isVisible()).toBe(false);

      await radio(wrapper, 'external_bot').setValue(true);
      expect(wrapper.find('[data-testid="inbox-external-bot"]').exists()).toBe(
        false
      );
      await wrapper
        .get('[data-testid="inbox-mode-unlink-chatbots"]')
        .trigger('click');
      await flushPromises();
      expect(mocks.chatbotUnlinkAll).toHaveBeenCalled();
      expect(mocks.alert).toHaveBeenCalledWith('CRM_AI_AGENTS.INBOX.UNLINKED');

      chatbotsStub(wrapper).vm.$emit('linkedCount', 0);
      await wrapper.vm.$nextTick();
      expect(checkedModes(wrapper)).toEqual(['external_bot']);
      expect(wrapper.find('[data-testid="inbox-external-bot"]').exists()).toBe(
        true
      );
    });

    it('locks the chatbots while an external bot answers', async () => {
      const { wrapper } = await mountTab({
        chatbots: true,
        activeBot: { id: 9, name: 'Claude' },
      });

      await radio(wrapper, 'chatbot').setValue(true);
      expect(chatbotsStub(wrapper).props('locked')).toBe(true);
      expect(
        wrapper.get('[data-testid="inbox-mode-conflict-bot"]').text()
      ).toContain('Claude');
    });

    it('turns off the chatbots too with "None"', async () => {
      mocks.chatbots = 1;
      const { wrapper, actions } = await mountTab({ chatbots: true });

      await radio(wrapper, 'none').setValue(true);
      expect(dialog(wrapper).text()).toContain(
        'CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.CHATBOTS'
      );
      dialog(wrapper).vm.$emit('confirm');
      await flushPromises();

      expect(actions.turnOffAutomation).toHaveBeenCalled();
      expect(mocks.chatbotReload).toHaveBeenCalled();
    });
  });

  describe('call inbox (Twilio)', () => {
    const voiceInbox = { id: 7, channel_type: 'Channel::TwilioVoice' };

    it('shows only the modes that answer calls, with the voice texts', async () => {
      const { wrapper } = await mountTab({ inbox: voiceInbox, chatbots: true });

      expect(modes(wrapper)).toEqual(['crm_ai_agents', 'none']);
      expect(
        wrapper.get('[data-testid="inbox-mode-crm_ai_agents"]').text()
      ).toContain('CRM_AI_AGENTS.INBOX.MODE.VOICE.AI');
      expect(wrapper.get('[data-testid="inbox-mode-none"]').text()).toContain(
        'CRM_AI_AGENTS.INBOX.MODE.VOICE.NONE_HELP'
      );
      expect(
        wrapper.find('[data-testid="inbox-mode-voice-note"]').exists()
      ).toBe(true);
      expect(agentsStub(wrapper).props('voice')).toBe(true);
    });

    it('keeps a mode that does not answer calls only while it is in use, to leave it', async () => {
      const { wrapper } = await mountTab({
        inbox: voiceInbox,
        activeBot: { id: 9, name: 'Claude' },
      });

      expect(modes(wrapper)).toEqual(['crm_ai_agents', 'external_bot', 'none']);
      expect(
        wrapper.get('[data-testid="inbox-mode-external_bot"]').text()
      ).toContain('CRM_AI_AGENTS.INBOX.MODE.VOICE.NOT_FOR_CALLS');
    });

    it('opens on the AI agent when the call inbox has one', async () => {
      mocks.linked = 1;
      const { wrapper } = await mountTab({ inbox: voiceInbox });

      expect(checkedModes(wrapper)).toEqual(['crm_ai_agents']);
      expect(agentsStub(wrapper).isVisible()).toBe(true);
    });

    it('keeps every mode and no voice note in other inboxes', async () => {
      const { wrapper } = await mountTab({ chatbots: true });

      expect(modes(wrapper)).toContain('chatbot');
      expect(
        wrapper.find('[data-testid="inbox-mode-voice-note"]').exists()
      ).toBe(false);
      expect(agentsStub(wrapper).props('voice')).toBe(false);
    });
  });
});
