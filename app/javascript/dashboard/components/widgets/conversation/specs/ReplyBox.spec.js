import { flushPromises, shallowMount } from '@vue/test-utils';
import { REPLY_EDITOR_MODES } from 'dashboard/components/widgets/WootWriter/constants';
import { nextTick } from 'vue';
import { createStore } from 'vuex';
import { useNarrowTouchScreen } from 'dashboard/composables/useNarrowTouchScreen';
import ReplyBox from '../ReplyBox.vue';
import WhatsappTemplates from '../WhatsappTemplates/Modal.vue';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { appendSignature } from 'dashboard/helper/editorHelper';
import ContactBlacklistAPI from 'dashboard/api/contactBlacklist';
import { removeFromBlacklist } from 'dashboard/composables/useContactBlacklist';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
afterEach(() => denied.clear());

vi.mock('dashboard/api/contactBlacklist', () => ({
  default: {
    getContact: vi.fn().mockResolvedValue({ data: { blacklisted: false } }),
    removeContact: vi.fn(),
  },
}));

vi.mock('dashboard/composables/useNarrowTouchScreen', async () => {
  const { ref } = await import('vue');
  const narrow = ref(false);
  return { useNarrowTouchScreen: () => narrow };
});

const CHANNELS = [
  { name: 'WhatsApp Cloud', inbox: { channel_type: 'Channel::Whatsapp' } },
  {
    name: 'Twilio WhatsApp',
    inbox: { channel_type: 'Channel::TwilioSms', medium: 'whatsapp' },
  },
  { name: 'API', inbox: { channel_type: 'Channel::Api' } },
  { name: 'Instagram', inbox: { channel_type: 'Channel::Instagram' } },
  { name: 'TikTok', inbox: { channel_type: 'Channel::Tiktok' } },
  { name: 'Facebook', inbox: { channel_type: 'Channel::FacebookPage' } },
  { name: 'Line', inbox: { channel_type: 'Channel::Line' } },
  { name: 'Telegram', inbox: { channel_type: 'Channel::Telegram' } },
  { name: 'Email', inbox: { channel_type: 'Channel::Email' } },
  { name: 'Web widget', inbox: { channel_type: 'Channel::WebWidget' } },
];

const exemptFromMessagingWindow = name =>
  ['WhatsApp Cloud', 'Twilio WhatsApp', 'API'].includes(name);

const REPLIABLE = {
  id: 1,
  inbox_id: 1,
  can_reply: true,
  status: 'open',
  meta: { sender: { id: 2 } },
  messages: [],
};

const buildStore = ({
  inbox,
  chat,
  templates,
  drafts = {},
  inboxes,
  isMetaMessageSendingDisabled = false,
  uiSettings = {},
  signature = '',
  lastEmail = null,
  typingUsers = [],
  aiActivity = null,
  // "Só o atribuído responde" is on by default; the tests below that are not
  // about it answer as if anyone could.
  accountSettings = { reply_only_assignee: false },
}) =>
  createStore({
    state: {
      chat: { ...REPLIABLE, ...chat },
      replyEditorMode: REPLY_EDITOR_MODES.REPLY,
      drafts: { ...drafts },
    },
    mutations: {
      selectChat: (s, c) => {
        s.chat = c;
      },
      setReplyEditorMode: (s, mode) => {
        s.replyEditorMode = mode;
      },
      setDraft: (s, { key, message }) => {
        s.drafts = { ...s.drafts, [key]: message };
      },
    },
    actions: {
      'draftMessages/setReplyEditorMode': ({ commit }, { mode }) =>
        commit('setReplyEditorMode', mode),
      'draftMessages/set': ({ commit }, payload) => commit('setDraft', payload),
    },
    getters: {
      getSelectedChat: s => s.chat,
      getCurrentUser: () => ({ id: 7, name: 'Agent', accounts: [] }),
      getCurrentAccountId: () => 1,
      getMessageSignature: () => signature,
      getUISettings: () => uiSettings,
      getLastEmailInSelectedChat: () => lastEmail,
      'globalConfig/get': () => ({}),
      'globalConfig/isMetaMessageSendingDisabled': () =>
        isMetaMessageSendingDisabled,
      'inboxes/getInbox': () => inboxId => ({
        id: inboxId,
        ...(inboxes?.[inboxId] || inbox),
      }),
      'inboxes/getWhatsAppTemplates': () => () => templates,
      'contacts/getContact': () => () => ({}),
      'draftMessages/get': s => key => s.drafts[key] || '',
      'draftMessages/getReplyEditorMode': s => s.replyEditorMode,
      'accounts/isFeatureEnabledonAccount': () => () => false,
      'accounts/getAccount': () => () => ({ settings: accountSettings }),
      'portals/allPortals': () => [],
      'integrations/getUIFlags': () => ({ isFetching: false }),
      'conversationTypingStatus/getUserList': () => () => typingUsers,
      'conversationLiveStatus/getAiActivity': () => () => aiActivity,
    },
  });

const mountWith = ({
  inbox,
  chat,
  templates = [{ name: 'greeting' }],
  drafts,
  inboxes,
  isMetaMessageSendingDisabled,
  uiSettings,
  signature,
  lastEmail,
  accountSettings,
}) => {
  const store = buildStore({
    inbox,
    chat,
    templates,
    drafts,
    inboxes,
    isMetaMessageSendingDisabled,
    uiSettings,
    signature,
    lastEmail,
    accountSettings,
  });
  const wrapper = shallowMount(ReplyBox, {
    global: {
      plugins: [store],
      mocks: { $t: key => key },
      // The bottom panel sits inside a <Transition>, which shallowMount stubs
      // without rendering its children.
      stubs: { transition: false },
    },
  });
  return { wrapper, store };
};

const topPanel = wrapper =>
  wrapper.findComponent({ name: 'ReplyTopPanel' }).props();
const bottomPanel = wrapper =>
  wrapper.findComponent({ name: 'ReplyBottomPanel' }).props();
const editor = wrapper =>
  wrapper.findComponent({ name: 'WootMessageEditor' }).props();

describe('ReplyBox', () => {
  describe('only the assignee answers', () => {
    const lock = wrapper =>
      wrapper.findComponent({ name: 'ReplyAssignmentLock' });

    it.each([
      ['nobody has it', { assignee: null }],
      ['a colleague has it', { assignee: { id: 3, name: 'Ana' } }],
    ])('leaves only private notes when %s', async (_, meta) => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        chat: { meta: { sender: { id: 2 }, assignee_type: 'User', ...meta } },
        accountSettings: {},
      });
      await flushPromises();

      expect(lock(wrapper).exists()).toBe(true);
      expect(topPanel(wrapper).mode).toBe(REPLY_EDITOR_MODES.NOTE);
    });

    it('answers the conversation of the person, and opens the reply once they take it', async () => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        chat: { meta: { sender: { id: 2 }, assignee: null } },
        accountSettings: { reply_only_assignee: true },
      });
      await flushPromises();
      expect(topPanel(wrapper).mode).toBe(REPLY_EDITOR_MODES.NOTE);

      store.commit('selectChat', {
        ...store.state.chat,
        meta: { sender: { id: 2 }, assignee: { id: 7 }, assignee_type: 'User' },
      });
      await flushPromises();

      expect(lock(wrapper).exists()).toBe(false);
      expect(topPanel(wrapper).mode).toBe(REPLY_EDITOR_MODES.REPLY);
    });
  });

  describe('WhatsApp group', () => {
    const notice = wrapper =>
      wrapper.findComponent({ name: 'GroupChatAiNotice' });
    const lock = wrapper =>
      wrapper.findComponent({ name: 'ReplyAssignmentLock' });

    it('says the AI is off when the person can answer the group', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::Whatsapp' },
        chat: { group_chat: true, meta: { sender: { id: 2 }, assignee: null } },
      });
      await flushPromises();

      expect(notice(wrapper).exists()).toBe(true);
      expect(lock(wrapper).exists()).toBe(false);
    });

    it('leaves the group text to the lock when the person cannot answer', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::Whatsapp' },
        chat: { group_chat: true, meta: { sender: { id: 2 }, assignee: null } },
        accountSettings: {},
      });
      await flushPromises();

      expect(lock(wrapper).exists()).toBe(true);
      expect(notice(wrapper).exists()).toBe(false);
    });

    it('shows nothing about groups in a one-to-one conversation', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::Whatsapp' },
        chat: { meta: { sender: { id: 2 }, assignee: null } },
      });
      await flushPromises();

      expect(notice(wrapper).exists()).toBe(false);
    });
  });

  describe('leaving the conversation', () => {
    it('keeps what was typed just before, within the autosave delay', async () => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
      });
      await flushPromises();
      wrapper.vm.message = 'Olá';
      await nextTick();
      // Typed less than half a second later: the autosave has not run yet
      wrapper.vm.message = 'Olá [TESTE], tudo bem?';
      await nextTick();
      wrapper.unmount();

      expect(store.getters['draftMessages/get']('draft-1-REPLY')).toBe(
        'Olá [TESTE], tudo bem?'
      );
    });
  });

  describe('role that only reads', () => {
    it('opens in the private note, keeps it on the next conversation and never replies', async () => {
      denied.add('conversation_reply');
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        drafts: {
          'draft-1-REPLY': 'unsent public reply',
          'draft-1-NOTE': 'internal note',
        },
      });
      await flushPromises();

      expect(topPanel(wrapper).mode).toBe(REPLY_EDITOR_MODES.NOTE);
      expect(topPanel(wrapper).isReplyRestricted).toBe(true);
      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
      expect(wrapper.vm.message).toBe('internal note');

      store.commit('selectChat', { ...REPLIABLE, id: 2 });
      await flushPromises();
      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
    });
  });

  describe('Instagram incident restriction', () => {
    it('opens in note mode and restores only the private-note draft', async () => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::Instagram' },
        isMetaMessageSendingDisabled: true,
        drafts: {
          'draft-1-REPLY': 'unsent public reply',
          'draft-1-NOTE': 'incident note',
        },
      });
      await nextTick();

      expect(topPanel(wrapper).mode).toBe(REPLY_EDITOR_MODES.NOTE);
      expect(topPanel(wrapper).isReplyRestricted).toBe(true);
      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
      expect(editor(wrapper).editorId).toBe('draft-1-NOTE');
      expect(wrapper.vm.message).toBe('incident note');
      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.NOTE
      );
      expect(store.getters['draftMessages/get']('draft-1-REPLY')).toBe(
        'unsent public reply'
      );
    });

    it('preserves draft ownership when switching to a restricted conversation', async () => {
      const drafts = {
        'draft-1-REPLY': 'conversation A reply',
        'draft-1-NOTE': 'conversation A note',
        'draft-2-REPLY': 'conversation B reply',
        'draft-2-NOTE': 'conversation B note',
      };
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        inboxes: {
          1: { channel_type: 'Channel::WebWidget' },
          2: { channel_type: 'Channel::Instagram' },
        },
        drafts,
        isMetaMessageSendingDisabled: true,
      });
      await nextTick();

      store.commit('selectChat', { ...REPLIABLE, id: 2, inbox_id: 2 });
      await nextTick();

      expect(editor(wrapper)).toMatchObject({
        editorId: 'draft-2-NOTE',
        modelValue: 'conversation B note',
      });
      Object.entries(drafts).forEach(([key, message]) => {
        expect(store.getters['draftMessages/get'](key)).toBe(message);
      });
    });
  });

  describe('contact in the blacklist', () => {
    const drafts = {
      'draft-1-REPLY': 'unsent public reply',
      'draft-1-NOTE': 'internal note',
    };
    const notice = wrapper =>
      wrapper.findComponent({ name: 'ContactBlacklistNotice' });

    it('only leaves private notes, and the reply comes back when the contact is taken out', async () => {
      ContactBlacklistAPI.getContact.mockResolvedValue({
        data: { blacklisted: true },
      });
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::Whatsapp' },
        chat: { meta: { sender: { id: 901 } } },
        drafts,
      });
      await flushPromises();

      expect(notice(wrapper).exists()).toBe(true);
      expect(topPanel(wrapper).isReplyRestricted).toBe(true);
      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
      expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(false);
      expect(editor(wrapper).editorId).toBe('draft-1-NOTE');
      expect(wrapper.vm.message).toBe('internal note');
      expect(wrapper.vm.canPickTemplate).toBe(false);

      ContactBlacklistAPI.removeContact.mockResolvedValue({
        data: { blacklisted: false },
      });
      await removeFromBlacklist(901);
      await flushPromises();

      expect(notice(wrapper).exists()).toBe(false);
      expect(topPanel(wrapper).isReplyRestricted).toBe(false);
      expect(wrapper.vm.message).toBe('unsent public reply');
    });

    it('does not lock the next conversation', async () => {
      ContactBlacklistAPI.getContact.mockImplementation(id =>
        Promise.resolve({ data: { blacklisted: id === 902 } })
      );
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        chat: { meta: { sender: { id: 902 } } },
      });
      await flushPromises();
      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);

      store.commit('selectChat', {
        ...REPLIABLE,
        id: 2,
        meta: { sender: { id: 903 } },
      });
      await flushPromises();

      expect(notice(wrapper).exists()).toBe(false);
      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(false);
    });
  });

  describe.each(CHANNELS)('$name', ({ name, inbox }) => {
    it('locks the composer and hides template sends when the conversation has an AI assignee', () => {
      const { wrapper } = mountWith({
        inbox,
        chat: {
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
        },
      });

      expect(topPanel(wrapper).isReplyRestricted).toBe(true);
      expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(false);
      expect(bottomPanel(wrapper).enableContentTemplates).toBe(false);
      // The note composer stays usable — this is a restriction, not a lockout.
      expect(topPanel(wrapper).isEditorDisabled).toBe(false);
    });

    it('opens directly in note mode when the conversation has an AI assignee', () => {
      const { wrapper, store } = mountWith({
        inbox,
        chat: {
          can_reply: false,
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
        },
      });

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.NOTE
      );
      expect(topPanel(wrapper).isEditorDisabled).toBe(false);
    });

    it('opens in reply mode for every other conversation', () => {
      const { wrapper, store } = mountWith({ inbox });

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(false);
      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.REPLY
      );
    });

    it.each(['open', 'resolved', 'snoozed'])(
      'keeps the composer available when a %s conversation has an AI assignee',
      status => {
        const { wrapper } = mountWith({
          inbox,
          chat: {
            status,
            meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
          },
        });

        expect(topPanel(wrapper).isReplyRestricted).toBe(false);
        expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(true);
      }
    );

    it('leaves the composer open when a human owns a pending conversation', () => {
      const { wrapper } = mountWith({
        inbox,
        chat: {
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'User' },
        },
      });

      expect(topPanel(wrapper).isReplyRestricted).toBe(false);
      expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(true);
    });

    it('matches the existing messaging-window rule when no bot is involved', () => {
      const { wrapper } = mountWith({
        inbox,
        chat: { can_reply: false, status: 'resolved' },
      });

      const stillRepliable = exemptFromMessagingWindow(name);
      expect(topPanel(wrapper).isReplyRestricted).toBe(!stillRepliable);
      expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(stillRepliable);
      // WhatsApp/API disable the editor and steer to templates; everywhere
      // else the composer falls back to a usable private note.
      expect(topPanel(wrapper).isEditorDisabled).toBe(stillRepliable);
    });
  });

  it('locks the composer when the conversation has a Captain assistant assignee', () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::WebWidget' },
      chat: {
        status: 'pending',
        meta: {
          sender: { id: 2 },
          assignee_type: 'Captain::Assistant',
        },
      },
    });

    expect(topPanel(wrapper).isReplyRestricted).toBe(true);
    expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
  });

  it('hides the template action when the inbox has no templates synced', () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::Whatsapp' },
      chat: { can_reply: false, status: 'open' },
      templates: [],
    });

    expect(bottomPanel(wrapper).enableWhatsAppTemplates).toBe(false);
    expect(topPanel(wrapper).isReplyRestricted).toBe(false);
  });

  describe('drafts', () => {
    const DRAFTS = {
      'draft-1-REPLY': 'half typed reply',
      'draft-1-NOTE': 'a note',
    };

    it('loads the note draft while the conversation has an AI assignee', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        chat: {
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
        },
        drafts: DRAFTS,
      });
      await nextTick();

      expect(editor(wrapper)).toMatchObject({
        editorId: 'draft-1-NOTE',
        modelValue: 'a note',
      });
    });

    it('leaves the saved reply draft intact and restores it on takeover', async () => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        chat: {
          status: 'pending',
          meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
        },
        drafts: DRAFTS,
      });
      await nextTick();
      expect(store.getters['draftMessages/get']('draft-1-REPLY')).toBe(
        'half typed reply'
      );

      store.commit('selectChat', {
        ...REPLIABLE,
        status: 'open',
        meta: { sender: { id: 2 }, assignee_type: 'User' },
      });
      await nextTick();

      expect(editor(wrapper)).toMatchObject({
        editorId: 'draft-1-REPLY',
        modelValue: 'half typed reply',
      });
    });
  });

  it('offers content templates on Twilio WhatsApp when the conversation has no AI assignee', () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::TwilioSms', medium: 'whatsapp' },
      chat: { can_reply: true, status: 'open' },
    });

    expect(bottomPanel(wrapper).enableContentTemplates).toBe(true);
  });

  describe('on selecting a conversation', () => {
    const selectChat = async chat => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
      });
      store.commit('selectChat', { ...REPLIABLE, id: 99, ...chat });
      await nextTick();
      return { wrapper, store };
    };

    it('switches to note mode when a pending conversation has an AI assignee', async () => {
      const { wrapper } = await selectChat({
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
      });

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
    });

    it('stays in reply mode when a human owns a pending conversation', async () => {
      const { wrapper } = await selectChat({
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'User' },
      });

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(false);
    });

    it('closes an open template modal when a bot takes over the conversation', async () => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::Whatsapp' },
      });
      wrapper
        .findComponent({ name: 'ReplyBottomPanel' })
        .vm.$emit('selectWhatsappTemplate');
      await nextTick();
      expect(wrapper.findComponent(WhatsappTemplates).props('show')).toBe(true);

      store.commit('selectChat', {
        ...REPLIABLE,
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
      });
      await nextTick();

      expect(wrapper.findComponent(WhatsappTemplates).props('show')).toBe(
        false
      );
    });

    it('closes an open template modal when the person goes to another conversation', async () => {
      const { wrapper, store } = mountWith({
        inbox: { channel_type: 'Channel::Whatsapp' },
      });
      const modal = () => wrapper.findComponent(WhatsappTemplates);
      wrapper
        .findComponent({ name: 'ReplyBottomPanel' })
        .vm.$emit('selectWhatsappTemplate');
      await nextTick();

      // News of the same conversation do not close it.
      store.commit('selectChat', { ...store.state.chat, unread_count: 1 });
      await nextTick();
      expect(modal().props('show')).toBe(true);

      store.commit('selectChat', {
        ...store.state.chat,
        id: store.state.chat.id + 1,
      });
      await nextTick();
      expect(modal().props('show')).toBe(false);
    });

    it('returns to reply mode once the agent takes over', async () => {
      const { wrapper, store } = await selectChat({
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
      });
      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);

      store.commit('selectChat', {
        ...REPLIABLE,
        id: 99,
        status: 'open',
        meta: { sender: { id: 2 }, assignee_type: 'User' },
      });
      await nextTick();

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(false);
      expect(topPanel(wrapper).isReplyRestricted).toBe(false);
      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.REPLY
      );
    });

    it('keeps the agent in note mode after they chose it themselves', async () => {
      const { wrapper } = await selectChat({});
      wrapper
        .findComponent({ name: 'ReplyTopPanel' })
        .vm.$emit('setReplyMode', REPLY_EDITOR_MODES.NOTE);
      await nextTick();

      expect(bottomPanel(wrapper).isOnPrivateNote).toBe(true);
    });

    it('mirrors the forced note mode into the draftMessages store', async () => {
      const { store } = await selectChat({
        status: 'pending',
        meta: { sender: { id: 2 }, assignee_type: 'AgentBot' },
      });

      expect(store.getters['draftMessages/getReplyEditorMode']).toBe(
        REPLY_EDITOR_MODES.NOTE
      );
    });
  });

  describe('send shortcut', () => {
    const pressEnter = init =>
      document.dispatchEvent(
        new KeyboardEvent('keydown', { key: 'Enter', code: 'Enter', ...init })
      );

    it('ignores Enter while an IME composition is active', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
        uiSettings: { editor_message_key: 'enter' },
      });
      await flushPromises();
      wrapper.vm.isFocused = true;
      const onSendReply = vi
        .spyOn(wrapper.vm, 'onSendReply')
        .mockImplementation(() => {});

      pressEnter({ key: 'Process', isComposing: true });
      expect(onSendReply).not.toHaveBeenCalled();

      pressEnter({});
      expect(onSendReply).toHaveBeenCalledTimes(1);

      wrapper.unmount();
    });
  });

  describe('inserting content while a Copilot draft is open', () => {
    it('dismisses the draft and appends the text to the reply', async () => {
      const { wrapper } = mountWith({ chat: REPLIABLE });
      await flushPromises();
      wrapper.vm.message = 'Hello';
      wrapper.vm.copilot.showEditor.value = true;

      emitter.emit(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, 'Thanks for writing');
      await nextTick();

      expect(wrapper.vm.copilot.isActive.value).toBe(false);
      expect(wrapper.vm.message).toBe('Hello\nThanks for writing');
      wrapper.unmount();
    });

    it('keeps the signature after the inserted text', async () => {
      const signature = 'Regards, Agent';
      const { wrapper } = mountWith({
        chat: REPLIABLE,
        inbox: { channel_type: 'Channel::WebWidget' },
        uiSettings: { channel_webwidget_signature_enabled: true },
        signature,
      });
      await flushPromises();
      wrapper.vm.message = appendSignature(
        'Hello',
        signature,
        'Channel::WebWidget'
      );
      wrapper.vm.copilot.showEditor.value = true;

      emitter.emit(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, 'Thanks for writing');
      await nextTick();

      expect(wrapper.vm.message).toBe(
        appendSignature(
          'Hello\nThanks for writing',
          signature,
          'Channel::WebWidget'
        )
      );
      wrapper.unmount();
    });

    it('strips formatting the channel cannot carry', async () => {
      const { wrapper } = mountWith({
        chat: REPLIABLE,
        inbox: { channel_type: 'Channel::Api' },
      });
      await flushPromises();
      wrapper.vm.copilot.showEditor.value = true;

      emitter.emit(
        BUS_EVENTS.INSERT_INTO_RICH_EDITOR,
        'See [the docs](https://example.com) for `details`'
      );
      await nextTick();

      expect(wrapper.vm.message).toBe(
        'See the docs: https://example.com for details'
      );
      wrapper.unmount();
    });

    it('leaves the reply alone when the editor is showing', async () => {
      const { wrapper } = mountWith({ chat: REPLIABLE });
      await flushPromises();
      wrapper.vm.message = 'Hello';

      emitter.emit(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, 'Thanks for writing');
      await nextTick();

      expect(wrapper.vm.message).toBe('Hello');
      wrapper.unmount();
    });
  });

  describe('email quote flag', () => {
    const EMAIL_INBOX = {
      channel_type: 'Channel::Email',
      email: 'support@acme.inc',
    };
    const LAST_EMAIL = {
      id: 5,
      message_type: 0,
      content: 'Where is my order?',
      created_at: 1700000000,
      content_attributes: { email: { from: ['priya@example.com'] } },
    };
    const mountEmail = () =>
      mountWith({ inbox: EMAIL_INBOX, chat: REPLIABLE, lastEmail: LAST_EMAIL });

    it('flags a reply that ends with the appended thread', () => {
      const { wrapper } = mountEmail();

      const payload = wrapper.vm.getMessagePayload('It ships today.');

      expect(payload.message).toContain('> Where is my order?');
      expect(payload.contentAttributes).toEqual({ email_quote_appended: true });
      wrapper.unmount();
    });

    it('marks the reply as unquoted when the agent removed the thread', () => {
      const { wrapper } = mountEmail();
      wrapper.vm.isQuoteRemoved = true;

      const payload = wrapper.vm.getMessagePayload('It ships today.');

      expect(payload.message).toBe('It ships today.');
      expect(payload.contentAttributes).toEqual({
        email_quote_appended: false,
      });
      wrapper.unmount();
    });

    it('sends no flag on a private note', async () => {
      const { wrapper } = mountEmail();
      wrapper
        .findComponent({ name: 'ReplyTopPanel' })
        .vm.$emit('setReplyMode', REPLY_EDITOR_MODES.NOTE);
      await nextTick();

      const payload = wrapper.vm.getMessagePayload('Internal note');

      expect(payload.contentAttributes).toBeUndefined();
      wrapper.unmount();
    });
  });

  describe('canned response files', () => {
    const pdf = {
      signed_id: 'signed-pdf',
      filename: 'guide.pdf',
      content_type: 'application/pdf',
      byte_size: 1024,
      file_url: '/guide.pdf',
    };
    const imageUrl =
      'http://localhost:3000/rails/active_storage/blobs/redirect/signed-image/dashboard.png';
    const content = `Here is the dashboard\n\n![](${imageUrl})`;

    it('attaches the files of a response picked in the editor', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
      });
      await flushPromises();

      wrapper
        .findComponent({ name: 'WootMessageEditor' })
        .vm.$emit('attachCannedFiles', { content, files: [pdf] });

      expect(wrapper.vm.attachedFiles).toEqual([
        expect.objectContaining({
          blobSignedId: 'signed-pdf',
          thumb: '/guide.pdf',
          resource: pdf,
        }),
      ]);
      wrapper.unmount();
    });

    it('attaches the images of the text too where the channel cannot show them', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::Whatsapp' },
      });
      await flushPromises();

      emitter.emit(BUS_EVENTS.ATTACH_CANNED_FILES, { content, files: [pdf] });

      expect(wrapper.vm.attachedFiles.map(file => file.blobSignedId)).toEqual([
        'signed-image',
        'signed-pdf',
      ]);
      wrapper.unmount();
    });

    it('has no attachment channel where the conversation cannot take files', async () => {
      const web = mountWith({ inbox: { channel_type: 'Channel::WebWidget' } });
      const tiktok = mountWith({
        inbox: { channel_type: 'Channel::Tiktok' },
        chat: {
          additional_attributes: {
            tiktok_capabilities: { image_send: false },
          },
        },
      });
      await flushPromises();

      expect(web.wrapper.vm.attachmentChannel).toEqual(
        expect.objectContaining({ channelType: 'Channel::WebWidget' })
      );
      expect(tiktok.wrapper.vm.attachmentChannel).toBeNull();
      web.wrapper.unmount();
      tiktok.wrapper.unmount();
    });

    it('sends an attached file by its signed id when direct uploads are off', async () => {
      const { wrapper } = mountWith({
        inbox: { channel_type: 'Channel::WebWidget' },
      });
      await flushPromises();

      emitter.emit(BUS_EVENTS.ATTACH_CANNED_FILES, { content, files: [pdf] });

      expect(wrapper.vm.getMessagePayload('Hello').files).toEqual([
        'signed-pdf',
      ]);
      wrapper.unmount();
    });
  });

  describe('someone else answering at the same time', () => {
    const NOW = 1766188800;
    const showConfirmation = vi.fn();

    const mountForSend = ({ typingUsers, aiActivity } = {}) => {
      const store = buildStore({
        inbox: { channel_type: 'Channel::WebWidget' },
        // Own list: a test below adds a message to it.
        chat: { messages: [] },
        templates: [],
        typingUsers,
        aiActivity,
      });
      const wrapper = shallowMount(ReplyBox, {
        global: {
          plugins: [store],
          mocks: { $t: (key, params) => `${key}${JSON.stringify(params)}` },
          stubs: {
            transition: false,
            'woot-confirm-modal': {
              name: 'WootConfirmModal',
              props: ['title', 'description', 'confirmLabel', 'cancelLabel'],
              methods: { showConfirmation },
              template: '<div />',
            },
          },
        },
      });
      const confirmOnSendReply = vi
        .spyOn(wrapper.vm, 'confirmOnSendReply')
        .mockImplementation(() => {});
      return { wrapper, confirmOnSendReply };
    };

    const dialog = wrapper =>
      wrapper
        .findAllComponents({ name: 'WootConfirmModal' })
        .find(modal =>
          modal.props('title').startsWith('CONVERSATION.LIVE_STATUS')
        );

    beforeEach(() => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date(NOW * 1000));
      showConfirmation.mockReset();
    });

    afterEach(() => {
      vi.useRealTimers();
    });

    const aiTyping = () => ({
      state: 'typing',
      agent_name: 'Assistente Demo',
      expires_at: NOW + 30,
    });

    it('asks before sending while the AI is answering, and stops on Revisar', async () => {
      const { wrapper, confirmOnSendReply } = mountForSend({
        aiActivity: aiTyping(),
      });
      await flushPromises();
      wrapper.vm.message = 'Olá, tudo bem?';
      await nextTick();
      showConfirmation.mockResolvedValue(false);

      await wrapper.vm.onSendReply();

      expect(showConfirmation).toHaveBeenCalledTimes(1);
      expect(dialog(wrapper).props('description')).toContain(
        'CONVERSATION.LIVE_STATUS.CONFIRM.AI_WORKING'
      );
      expect(dialog(wrapper).props('confirmLabel')).toContain(
        'CONVERSATION.LIVE_STATUS.CONFIRM.CONFIRM_LABEL'
      );
      expect(confirmOnSendReply).not.toHaveBeenCalled();
    });

    it('sends when the person chooses to send anyway', async () => {
      const { wrapper, confirmOnSendReply } = mountForSend({
        typingUsers: [{ id: 9, type: 'user', name: 'Ana Teste' }],
      });
      await flushPromises();
      wrapper.vm.message = 'Olá';
      await nextTick();
      showConfirmation.mockResolvedValue(true);

      await wrapper.vm.onSendReply();

      expect(dialog(wrapper).props('description')).toBe(
        'CONVERSATION.LIVE_STATUS.CONFIRM.TYPING{"user":"Ana Teste"}'
      );
      expect(confirmOnSendReply).toHaveBeenCalledTimes(1);
    });

    it('warns when another agent replied after this person started writing', async () => {
      const { wrapper, confirmOnSendReply } = mountForSend();
      await flushPromises();
      wrapper.vm.message = 'Vou verificar';
      await nextTick();
      wrapper.vm.$store.state.chat.messages.push({
        id: 50,
        message_type: 1,
        private: false,
        created_at: NOW + 5,
        sender: { id: 9, type: 'user', name: 'Ana Teste' },
      });
      showConfirmation.mockResolvedValue(false);

      await wrapper.vm.onSendReply();

      expect(dialog(wrapper).props('description')).toBe(
        'CONVERSATION.LIVE_STATUS.CONFIRM.REPLIED{"user":"Ana Teste"}'
      );
      expect(confirmOnSendReply).not.toHaveBeenCalled();
    });

    it('does not ask for a private note', async () => {
      const { wrapper, confirmOnSendReply } = mountForSend({
        aiActivity: aiTyping(),
      });
      await flushPromises();
      wrapper.vm.replyType = REPLY_EDITOR_MODES.NOTE;
      wrapper.vm.message = 'Nota interna';
      await nextTick();

      await wrapper.vm.onSendReply();

      expect(showConfirmation).not.toHaveBeenCalled();
      expect(confirmOnSendReply).toHaveBeenCalledTimes(1);
    });

    it('sends straight away when nobody else is answering', async () => {
      const { wrapper, confirmOnSendReply } = mountForSend({
        aiActivity: { ...aiTyping(), expires_at: NOW - 1 },
      });
      await flushPromises();
      wrapper.vm.message = 'Olá';
      await nextTick();

      await wrapper.vm.onSendReply();

      expect(showConfirmation).not.toHaveBeenCalled();
      expect(confirmOnSendReply).toHaveBeenCalledTimes(1);
    });
  });
});

describe('ReplyBox on a phone', () => {
  const narrowTouch = useNarrowTouchScreen();

  beforeEach(() => {
    narrowTouch.value = true;
  });

  afterEach(() => {
    narrowTouch.value = false;
  });

  it('uses the messaging app layout with a short placeholder', async () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::Whatsapp' },
    });
    await flushPromises();

    expect(wrapper.get('.reply-box').classes()).toContain('is-compact');
    expect(topPanel(wrapper).compact).toBe(true);
    expect(bottomPanel(wrapper).compact).toBe(true);
    expect(editor(wrapper).placeholder).toBe(
      'CONVERSATION.FOOTER.MSG_INPUT_SHORT'
    );
    wrapper.unmount();
  });

  it('shows no keyboard shortcut on the send button', async () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::Whatsapp' },
    });
    await flushPromises();

    expect(bottomPanel(wrapper).sendButtonText).not.toMatch(/\+|↵/);
    wrapper.unmount();
  });

  it('says "Nota privada" in the private note mode', async () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::Whatsapp' },
    });
    await flushPromises();
    wrapper
      .findComponent({ name: 'ReplyTopPanel' })
      .vm.$emit('setReplyMode', REPLY_EDITOR_MODES.NOTE);
    await flushPromises();

    expect(editor(wrapper).placeholder).toBe(
      'CONVERSATION.FOOTER.PRIVATE_MSG_INPUT_SHORT'
    );
    wrapper.unmount();
  });

  it('opens the quick replies from the "+" menu by typing "/"', async () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::Whatsapp' },
    });
    await flushPromises();
    const addIntoEditor = vi
      .spyOn(wrapper.vm, 'addIntoEditor')
      .mockImplementation(() => {});

    wrapper
      .findComponent({ name: 'ReplyBottomPanel' })
      .vm.$emit('insertQuickReply');

    expect(addIntoEditor).toHaveBeenCalledWith('/');
    wrapper.unmount();
  });
});

describe('ReplyBox short link', () => {
  const modal = wrapper => wrapper.findComponent({ name: 'ShortenLinkModal' });

  it('opens the window from the tools of the reply', async () => {
    const { wrapper } = mountWith({ chat: REPLIABLE });
    const open = vi.fn();
    wrapper.vm.$refs.shortLinkModal.open = open;

    wrapper.findComponent({ name: 'ReplyBottomPanel' }).vm.$emit('shortenLink');
    await nextTick();

    expect(open).toHaveBeenCalledTimes(1);
    wrapper.unmount();
  });

  it('hands the short address to the editor, where the cursor is', async () => {
    const { wrapper } = mountWith({ chat: REPLIABLE });
    const inserted = vi.fn();
    emitter.on(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, inserted);

    modal(wrapper).vm.$emit('insert', 'https://go.example.com/promo');
    await nextTick();

    expect(inserted).toHaveBeenCalledWith('https://go.example.com/promo');
    emitter.off(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, inserted);
    wrapper.unmount();
  });
});

describe('ReplyBox template picker of the closed window notice', () => {
  const closed = { can_reply: false };

  it('opens the WhatsApp templates, also from a private note', async () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::Whatsapp' },
      chat: closed,
    });
    wrapper.vm.setReplyMode(REPLY_EDITOR_MODES.NOTE);
    expect(wrapper.vm.canPickTemplate).toBe(true);

    wrapper.vm.openTemplatePicker();
    await nextTick();

    expect(wrapper.vm.replyType).toBe(REPLY_EDITOR_MODES.REPLY);
    expect(wrapper.findComponent(WhatsappTemplates).props('show')).toBe(true);
  });

  it('opens the content templates on Twilio', async () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::TwilioSms', medium: 'whatsapp' },
      chat: closed,
      templates: [],
    });
    expect(wrapper.vm.canPickTemplate).toBe(true);

    wrapper.vm.openTemplatePicker();
    await nextTick();

    expect(wrapper.vm.showContentTemplatesModal).toBe(true);
    expect(wrapper.findComponent(WhatsappTemplates).props('show')).toBe(false);
  });

  it('has nothing to pick in an inbox without templates', () => {
    const { wrapper } = mountWith({
      inbox: { channel_type: 'Channel::Whatsapp' },
      chat: closed,
      templates: [],
    });
    expect(wrapper.vm.canPickTemplate).toBe(false);
  });
});
