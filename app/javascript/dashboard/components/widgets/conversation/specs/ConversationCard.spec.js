import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import ConversationCard from '../ConversationCard.vue';
import conversationLiveStatus from 'dashboard/store/modules/conversationLiveStatus';

const defaultChat = {
  id: 1,
  labels: [],
  messages: [],
  priority: null,
  unread_count: 0,
  timestamp: 1700000000,
  created_at: 1700000000,
};

const buildStore = (settings = {}) =>
  createStore({
    getters: {
      getCurrentAccountId: () => 1,
      'accounts/getAccount': () => () => ({ id: 1, settings }),
    },
    modules: {
      conversationLiveStatus: {
        ...conversationLiveStatus,
        state: { viewers: {}, aiActivity: {} },
      },
    },
  });

let store;

const mountComponent = (chat, currentContact = {}, props = {}) =>
  shallowMount(ConversationCard, {
    props: {
      chat: { ...defaultChat, ...chat },
      currentContact: {
        name: 'Jane Doe',
        thumbnail: '',
        availability_status: 'offline',
        ...currentContact,
      },
      inbox: { id: 1 },
      ...props,
    },
    global: {
      plugins: [store],
      mocks: { $t: (key, params) => `${key}${JSON.stringify(params || {})}` },
      stubs: {
        'fluent-icon': true,
      },
    },
  });

describe('ConversationCard', () => {
  beforeEach(() => {
    store = buildStore();
  });

  it('shows the conversation number only where it is asked for', () => {
    const number = props =>
      mountComponent({ id: 4321 }, {}, props).find('[data-testid="card-id"]');

    expect(number({ showId: true }).text()).toBe('#4321');
    expect(number({}).exists()).toBe(false);
  });

  it('does not reserve the labels row when only a persisted SLA policy id is present', () => {
    const wrapper = mountComponent({ sla_policy_id: 1, applied_sla: null });

    expect(wrapper.findComponent({ name: 'CardLabels' }).exists()).toBe(false);
  });

  it('shows the labels row when an active applied SLA is present', () => {
    const wrapper = mountComponent({
      sla_policy_id: 1,
      applied_sla: { id: 1 },
    });

    expect(wrapper.findComponent({ name: 'CardLabels' }).exists()).toBe(true);
  });

  it('does not reserve the labels row when the contact is blocked', () => {
    const wrapper = mountComponent(
      {
        sla_policy_id: 1,
        applied_sla: { id: 1 },
      },
      { blocked: true }
    );

    expect(wrapper.findComponent({ name: 'CardLabels' }).exists()).toBe(false);
  });

  it('uses the bot icon for a Captain assignee', () => {
    const wrapper = mountComponent(
      { meta: { assignee_type: 'Captain::Assistant' } },
      {},
      { showAssignee: true, assignee: { name: 'Captain' } }
    );

    expect(wrapper.findComponent({ name: 'Icon' }).props('icon')).toBe(
      'i-lucide-bot'
    );
  });

  describe('AI activity in the list', () => {
    const activity = state => ({
      state,
      tool: 'Consultar pedido',
      agent_name: 'Assistente Demo',
      expires_at: Math.floor(Date.now() / 1000) + 60,
    });

    it.each([
      ['reading', 'CONVERSATION.LIVE_STATUS.LIST.READING'],
      ['tool', 'CONVERSATION.LIVE_STATUS.LIST.TOOL'],
      ['typing', 'CONVERSATION.LIVE_STATUS.LIST.TYPING'],
    ])('shows "%s" instead of the last message', async (state, key) => {
      store.dispatch('conversationLiveStatus/setAiActivity', {
        conversationId: 1,
        activity: activity(state),
      });
      const wrapper = mountComponent({
        messages: [{ id: 1, content: 'Oi', message_type: 0 }],
      });

      const line = wrapper.find(
        '[data-test-id="conversation-card-ai-activity"]'
      );
      expect(line.exists()).toBe(true);
      expect(line.text()).toContain(key);
      expect(wrapper.findComponent({ name: 'MessagePreview' }).exists()).toBe(
        false
      );
    });

    it('goes back to the last message when the AI is done', async () => {
      store.dispatch('conversationLiveStatus/setAiActivity', {
        conversationId: 1,
        activity: activity('typing'),
      });
      const wrapper = mountComponent({
        messages: [{ id: 1, content: 'Oi', message_type: 0 }],
      });
      store.dispatch('conversationLiveStatus/setAiActivity', {
        conversationId: 1,
        activity: null,
      });
      await wrapper.vm.$nextTick();

      expect(
        wrapper.find('[data-test-id="conversation-card-ai-activity"]').exists()
      ).toBe(false);
    });

    it('ignores the AI activity of another conversation', () => {
      store.dispatch('conversationLiveStatus/setAiActivity', {
        conversationId: 2,
        activity: activity('typing'),
      });
      const wrapper = mountComponent({});

      expect(
        wrapper.find('[data-test-id="conversation-card-ai-activity"]').exists()
      ).toBe(false);
    });
  });

  it('shows how many people also answer next to the assignee', () => {
    const wrapper = mountComponent(
      {
        meta: {
          assignee_type: 'User',
          co_assignees: [
            { id: 2, name: 'Bia' },
            { id: 3, name: 'Caio' },
          ],
        },
      },
      {},
      { showAssignee: true, assignee: { id: 1, name: 'Ana' } }
    );

    const more = wrapper.get('[data-testid="card-co-assignees"]');
    expect(more.text()).toBe('+2');
    expect(more.attributes('title')).toBe('Bia, Caio');
  });

  it('shows no extra count without people who also answer', () => {
    const wrapper = mountComponent(
      { meta: { assignee_type: 'User' } },
      {},
      { showAssignee: true, assignee: { id: 1, name: 'Ana' } }
    );

    expect(wrapper.find('[data-testid="card-co-assignees"]').exists()).toBe(
      false
    );
  });
});

describe('ConversationCard · contact names', () => {
  beforeEach(() => {
    store = buildStore();
  });

  it('shows the internal name first, with a lock', () => {
    const wrapper = mountComponent(
      {},
      { name: 'Jane Doe', internal_name: '[TESTE] VIP', whatsapp_name: 'Jane' }
    );

    expect(wrapper.find('h4').text()).toContain('[TESTE] VIP');
    expect(wrapper.findComponent({ name: 'InternalNameLock' }).exists()).toBe(
      true
    );
  });

  it('falls back to the WhatsApp name, then to the phone', () => {
    const byWhatsapp = mountComponent({}, { name: '', whatsapp_name: 'Jane' });
    const byPhone = mountComponent(
      {},
      { name: '', phone_number: '+5511900000000' }
    );

    expect(byWhatsapp.find('h4').text()).toContain('Jane');
    expect(byPhone.find('h4').text()).toContain('+5511900000000');
  });
});

describe('ConversationCard · status badge', () => {
  const badge = wrapper => wrapper.find('[data-testid="card-status"]');

  beforeEach(() => {
    store = buildStore();
  });

  it('marks only the pending ones that wait for a person when statuses are not all together', () => {
    expect(badge(mountComponent({ status: 'pending' })).exists()).toBe(false);

    store = buildStore({ new_conversations_pending: true });
    expect(badge(mountComponent({ status: 'open' })).exists()).toBe(false);
    expect(badge(mountComponent({ status: 'resolved' })).exists()).toBe(false);
    expect(badge(mountComponent({ status: 'pending' })).text()).toContain(
      'INBOX.CARD.STATUS.PENDING'
    );
  });

  it.each([
    ['open', 'OPEN'],
    ['pending', 'PENDING'],
    ['snoozed', 'SNOOZED'],
    ['resolved', 'RESOLVED'],
  ])('says "%s" under "Todas", with or without the rule', (status, key) => {
    [{}, { new_conversations_pending: true }].forEach(settings => {
      store = buildStore(settings);
      const wrapper = mountComponent({ status }, {}, { showStatus: true });
      expect(badge(wrapper).text()).toContain(`INBOX.CARD.STATUS.${key}`);
    });
  });

  it('gives each status a color, and amber to the pending one that needs a person', () => {
    const colorOf = chat =>
      badge(mountComponent(chat, {}, { showStatus: true }))
        .classes()
        .find(name => name.startsWith('bg-n-'));
    const colors = [
      { status: 'open' },
      { status: 'pending' },
      { status: 'pending', needs_person: true },
      { status: 'snoozed' },
      { status: 'resolved' },
    ].map(colorOf);

    expect(new Set(colors).size).toBe(5);
    expect(colors[2]).toBe('bg-n-amber-3');
  });

  it('changes with the status of the conversation', async () => {
    const wrapper = mountComponent(
      { status: 'open' },
      {},
      { showStatus: true }
    );
    await wrapper.setProps({ chat: { ...defaultChat, status: 'resolved' } });

    expect(badge(wrapper).text()).toContain('INBOX.CARD.STATUS.RESOLVED');
  });

  it('stays in the line above the name, also without the inbox', () => {
    const wrapper = mountComponent(
      { status: 'open' },
      {},
      { showStatus: true }
    );

    expect(wrapper.get('h4').find('[data-testid="card-status"]').exists()).toBe(
      false
    );
    expect(wrapper.findComponent({ name: 'InboxName' }).exists()).toBe(false);
    expect(wrapper.findComponent({ name: 'Avatar' }).classes()).toContain(
      'mt-8'
    );
  });

  it('comes right after the inbox', () => {
    const wrapper = mountComponent(
      { status: 'open' },
      {},
      { showStatus: true, showInboxName: true }
    );

    expect(
      wrapper.findComponent({ name: 'InboxName' }).element.nextElementSibling
    ).toBe(badge(wrapper).element);
  });
});
