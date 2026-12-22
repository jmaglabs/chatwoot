import { ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import MessageContextMenu from 'dashboard/modules/conversations/components/MessageContextMenu.vue';
import Message from '../Message.vue';
import { MESSAGE_TYPES } from '../constants';

withFullI18n('pt_BR');

const { useAlert, dispatch, inbox, chat, denied } = vi.hoisted(() => ({
  useAlert: vi.fn(),
  dispatch: vi.fn(),
  inbox: {},
  chat: { additional_attributes: {} },
  denied: new Set(),
}));

vi.mock('dashboard/composables', () => ({ useTrack: vi.fn(), useAlert }));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
  useStoreGetters: () => ({}),
  useMapGetter: name =>
    ref(
      { 'accounts/isRTL': false, getSelectedChat: chat }[name] ??
        (() => ({ ...inbox }))
    ),
}));
vi.mock('dashboard/composables/useInbox', async importOriginal => ({
  ...(await importOriginal()),
  useInbox: () => ({ isAWhatsAppChannel: ref(true) }),
}));
vi.mock('vue-router', () => ({ useRoute: () => ({ params: {}, query: {} }) }));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ replaceInstallationName: text => text }),
}));

const DAY = 24 * 60 * 60;
const daysAgo = days => Math.floor(Date.now() / 1000) - days * DAY;
const CUSTOMER = { side: 'customer', emoji: '🙏', user: null };
const OURS = { side: 'business', emoji: '👍', user: { id: 7, name: 'Ana' } };

// Made-up messages only.
let wrapper;
const render = props => {
  wrapper = mount(Message, {
    attachTo: document.body,
    props: {
      id: 9,
      status: 'read',
      sourceId: 'wamid.teste',
      conversationId: 4,
      inboxId: 1,
      createdAt: daysAgo(1),
      currentUserId: 7,
      content: 'Mensagem de teste',
      messageType: MESSAGE_TYPES.INCOMING,
      sender: { id: 5, name: 'Cliente Teste', type: 'contact' },
      ...props,
    },
    global: {
      stubs: {
        MessageContextMenu: true,
        FloatingMenu: { template: '<div><slot /></div>' },
      },
      directives: { 'dompurify-html': () => {}, tooltip: () => {} },
    },
  });
  return wrapper;
};
const find = id => wrapper.find(`[data-test-id="${id}"]`);
// The options open in a menu of their own, out of the message.
const options = () => [
  ...document.querySelectorAll('[data-test-id="reaction-option"]'),
];
const choose = async emoji => {
  options()
    .find(({ textContent }) => textContent.trim() === emoji)
    .click();
  await flushPromises();
};

describe('Message reactions', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    dispatch.mockResolvedValue();
    inbox.supports_message_reactions = true;
    inbox.message_reaction_limits = { max_age_days: 30, emojis: null };
    chat.additional_attributes = {};
    denied.clear();
  });
  afterEach(() => wrapper?.unmount());

  it('reacts to a message of the customer with one of six emojis', async () => {
    render();
    expect(find('reaction-chips').exists()).toBe(false);
    await find('react-button').trigger('click');
    expect(options()).toHaveLength(6);

    await choose('❤️');
    expect(dispatch).toHaveBeenCalledWith('reactToMessage', {
      conversationId: 4,
      messageId: 9,
      emoji: '❤️',
    });
    expect(options()).toHaveLength(0);
    expect(document.activeElement).toBe(find('react-button').element);
  });

  it('shows who reacted and changes or removes only the reaction of the company', async () => {
    render({ reactions: [CUSTOMER, OURS] });
    expect(find('reaction-customer').attributes('aria-label')).toBe(
      '🙏 Reação do cliente'
    );
    expect(find('reaction-customer').element.tagName).toBe('SPAN');
    expect(find('reaction-business').attributes('aria-label')).toContain(
      'Reação de Ana'
    );

    await find('reaction-business').trigger('click');
    const [current] = options();
    expect(current.getAttribute('aria-pressed')).toBe('true');
    await choose('👍');
    expect(dispatch.mock.calls[0][1].emoji).toBe('');

    await find('reaction-business').trigger('click');
    await choose('😂');
    expect(dispatch.mock.calls[1][1].emoji).toBe('😂');
  });

  it('offers to remove an emoji that is not one of the six', async () => {
    render({ reactions: [{ ...OURS, emoji: '🚀' }] });
    await find('reaction-business').trigger('click');
    expect(options()).toHaveLength(6);
    await choose('🚀');
    expect(dispatch.mock.calls[0][1].emoji).toBe('');
  });

  it('also reacts from the menu of the message, the way of the phone', async () => {
    render({ reactions: [OURS] });
    const menu = wrapper.findComponent(MessageContextMenu);
    expect(menu.props('enabledOptions').react).toBe(true);
    expect(menu.props('currentReaction')).toBe('👍');
    menu.vm.$emit('react', '🙏');
    expect(dispatch.mock.calls[0][1].emoji).toBe('🙏');
  });

  it('says why the reaction was refused', async () => {
    render();
    dispatch.mockRejectedValueOnce({
      response: { data: { error: 'Motivo de teste' } },
    });
    await find('react-button').trigger('click');
    await choose('👍');
    expect(useAlert).toHaveBeenLastCalledWith('Motivo de teste');

    dispatch.mockRejectedValueOnce(new Error('Network Error'));
    await find('react-button').trigger('click');
    await choose('👍');
    expect(useAlert).toHaveBeenLastCalledWith(
      'Não foi possível enviar a reação. Tente novamente.'
    );
  });

  it.each([
    ['a message of the team', { messageType: MESSAGE_TYPES.OUTGOING }],
    ['a message that is not in the channel', { sourceId: null }],
    ['a deleted message', { contentAttributes: { deleted: true } }],
    ['a message older than 30 days', { createdAt: daysAgo(31) }],
  ])('does not offer it on %s', (_, props) => {
    render({ ...props, reactions: [CUSTOMER, OURS] });
    expect(find('react-button').exists()).toBe(false);
    expect(find('reaction-chips').text()).toContain('🙏');
    expect(find('reaction-business').element.tagName).toBe('SPAN');
  });

  it('follows the age limit of the channel', () => {
    inbox.message_reaction_limits.max_age_days = 7;
    render({ createdAt: daysAgo(8) });
    expect(find('react-button').exists()).toBe(false);
    wrapper.unmount();

    inbox.message_reaction_limits.max_age_days = null;
    render({ createdAt: daysAgo(90) });
    expect(find('react-button').exists()).toBe(true);
  });

  it('offers only the emojis of a channel that has its own list', async () => {
    inbox.message_reaction_limits.emojis = ['👍', '❤️', '🤣', '😱', '🙏', '🔥'];
    render();
    await find('react-button').trigger('click');
    const quick = options().map(({ textContent }) => textContent.trim());
    expect(quick).not.toContain('😂');
    expect(quick).toContain('🤣');

    document.querySelector('[data-test-id="reaction-more"]').click();
    await flushPromises();
    const all = document.querySelector('[data-test-id="reaction-allowed"]');
    expect(all.querySelectorAll('button')).toHaveLength(6);
    [...all.querySelectorAll('button')]
      .find(({ textContent }) => textContent.trim() === '🔥')
      .click();
    await flushPromises();
    expect(dispatch.mock.calls[0][1].emoji).toBe('🔥');
  });

  it('does not offer it in a chat of a Telegram business account', () => {
    chat.additional_attributes = { business_connection_id: 'b1' };
    render();
    expect(find('react-button').exists()).toBe(false);
  });

  it('does not offer it to a role that can not answer the customer', () => {
    denied.add('conversation_reply');
    render();
    expect(find('react-button').exists()).toBe(false);
  });

  it('does not offer it in an inbox that can not send it', () => {
    inbox.supports_message_reactions = false;
    render();
    expect(find('react-button').exists()).toBe(false);
  });
});
