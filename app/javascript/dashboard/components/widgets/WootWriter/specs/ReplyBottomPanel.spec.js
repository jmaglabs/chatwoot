import { mount } from '@vue/test-utils';
import { reactive } from 'vue';
import { createStore } from 'vuex';
import ReplyBottomPanel from '../ReplyBottomPanel.vue';

vi.mock('dashboard/composables/useKeyboardEvents', () => ({
  useKeyboardEvents: () => {},
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({
    setSignatureFlagForInbox: vi.fn(),
    fetchSignatureFlagFromUISettings: () => false,
  }),
}));
vi.mock('dashboard/composables/useAccountModules', () => ({
  useAccountModules: () => ({ isModuleOn: () => true }),
}));

const account = { settings: {} };
const { permissions } = vi.hoisted(() => ({ permissions: { contacts: true } }));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: () => permissions.contacts }),
}));

// The systems an administrator opened to the person in the account.
const session = reactive({ systems: ['chat', 'social'] });

const store = createStore({
  getters: {
    getCurrentAccountId: () => 1,
    getCurrentUser: () => ({
      id: 7,
      accounts: [{ id: 1, systems: session.systems }],
    }),
    'accounts/isFeatureEnabledonAccount': () => () => false,
    'accounts/getAccount': () => () => ({ settings: account.settings }),
    getUISettings: () => ({}),
  },
});

const mountPanel = (props = {}) =>
  mount(ReplyBottomPanel, {
    props: {
      compact: true,
      sendButtonText: 'Enviar',
      inbox: { channel_type: 'Channel::Whatsapp' },
      showFileUpload: true,
      showAudioRecorder: true,
      enableWhatsAppTemplates: true,
      portalSlug: '',
      ...props,
    },
    global: {
      plugins: [store],
      mocks: { $t: key => key },
      directives: { onClickaway: {} },
      stubs: { FileUpload: { template: '<div><slot /></div>' } },
    },
    attachTo: document.body,
  });

const menu = wrapper => wrapper.get('[data-testid="reply-tools-menu"]');
const menuIsOpen = wrapper => menu(wrapper).element.style.display !== 'none';

describe('ReplyBottomPanel on a phone', () => {
  it('keeps the tools in the "+" menu, closed at first', () => {
    const wrapper = mountPanel();

    expect(wrapper.find('[data-testid="reply-tools-button"]').exists()).toBe(
      true
    );
    expect(menuIsOpen(wrapper)).toBe(false);
    expect(wrapper.find('.left-wrap').exists()).toBe(false);
    wrapper.unmount();
  });

  it('opens the menu and runs a tool, closing the menu', async () => {
    const toggleEmojiPicker = vi.fn();
    const wrapper = mountPanel({ toggleEmojiPicker });

    await wrapper.get('[data-testid="reply-tools-button"]').trigger('click');
    expect(menuIsOpen(wrapper)).toBe(true);
    expect(
      wrapper
        .get('[data-testid="reply-tools-button"]')
        .attributes('aria-expanded')
    ).toBe('true');

    await wrapper
      .get('[data-testid="reply-tools-quick-replies"]')
      .trigger('click');
    expect(wrapper.emitted('insertQuickReply')).toHaveLength(1);
    expect(menuIsOpen(wrapper)).toBe(false);
    wrapper.unmount();
  });

  it('uses the name the account gave to the payment button', () => {
    account.settings = { payment_request: { button_label: 'Cobrar' } };
    const wrapper = mountPanel();
    expect(wrapper.get('[data-test-id="request-payment"]').text()).toBe(
      'Cobrar'
    );
    wrapper.unmount();
    account.settings = {};
  });

  it('hides the payment button when every method is off', () => {
    account.settings = {
      payment_request: {
        pix_enabled: false,
        boleto_enabled: false,
        link_enabled: false,
      },
    };
    const wrapper = mountPanel();
    expect(wrapper.find('[data-test-id="request-payment"]').exists()).toBe(
      false
    );
    wrapper.unmount();
    account.settings = {};
  });

  it('lists every tool the desktop shows for the same inbox', async () => {
    const wrapper = mountPanel();
    await wrapper.get('[data-testid="reply-tools-button"]').trigger('click');

    const text = menu(wrapper).text();
    expect(text).toContain('CONVERSATION.REPLYBOX.MORE_TOOLS.EMOJI');
    expect(text).toContain('CONVERSATION.REPLYBOX.MORE_TOOLS.QUICK_REPLIES');
    expect(text).toContain('PAYMENT_REQUEST.BUTTON');
    wrapper.unmount();
  });

  it('sends with an icon only button, labelled for screen readers', () => {
    const wrapper = mountPanel();

    const send = wrapper.get('[data-testid="reply-send-compact"]');
    expect(send.attributes('aria-label')).toBe('Enviar');
    expect(send.text()).toBe('');
    wrapper.unmount();
  });

  it('keeps the desktop bar when not on a phone', () => {
    const wrapper = mountPanel({ compact: false });

    expect(wrapper.find('[data-testid="reply-tools-button"]').exists()).toBe(
      false
    );
    expect(wrapper.find('.left-wrap').exists()).toBe(true);
    wrapper.unmount();
  });
});

describe('Location and contact in ReplyBottomPanel', () => {
  const cloud = {
    inbox: { channel_type: 'Channel::Whatsapp', provider: 'whatsapp_cloud' },
  };
  const attachMenuIsOpen = wrapper =>
    wrapper.get('[data-testid="attach-menu"]').element.style.display !== 'none';

  beforeEach(() => {
    permissions.contacts = true;
  });

  it('puts file, location and contact in the attachment button', async () => {
    const wrapper = mountPanel({ ...cloud, compact: false });
    expect(attachMenuIsOpen(wrapper)).toBe(false);

    await wrapper.get('[data-testid="attach-menu-button"]').trigger('click');
    expect(attachMenuIsOpen(wrapper)).toBe(true);
    expect(wrapper.get('[data-testid="attach-menu"]').text()).toContain(
      'SHARE_IN_CHAT.FILE'
    );

    await wrapper.get('[data-testid="share-location"]').trigger('click');
    expect(wrapper.emitted('shareLocation')).toHaveLength(1);
    expect(attachMenuIsOpen(wrapper)).toBe(false);

    await wrapper.get('[data-testid="attach-menu-button"]').trigger('click');
    await wrapper.get('[data-testid="share-contact"]').trigger('click');
    expect(wrapper.emitted('shareContact')).toHaveLength(1);
    wrapper.unmount();
  });

  it('has the same rows in the "+" menu of the phone', async () => {
    const wrapper = mountPanel(cloud);
    await wrapper.get('[data-testid="reply-tools-button"]').trigger('click');
    await wrapper.get('[data-testid="share-location"]').trigger('click');
    expect(wrapper.emitted('shareLocation')).toHaveLength(1);
    expect(menuIsOpen(wrapper)).toBe(false);
    wrapper.unmount();
  });

  it('hides the contact from who cannot see the contacts', () => {
    permissions.contacts = false;
    const wrapper = mountPanel({ ...cloud, compact: false });
    expect(wrapper.find('[data-testid="share-location"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="share-contact"]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('offers only the location where the channel has no contact message', () => {
    const wrapper = mountPanel({
      inbox: { channel_type: 'Channel::Line' },
      compact: false,
    });
    expect(wrapper.find('[data-testid="share-location"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="share-contact"]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('disables both, with the reason, when the window is closed', () => {
    [true, false].forEach(compact => {
      const wrapper = mountPanel({ ...cloud, compact, isEditorDisabled: true });
      ['share-location', 'share-contact'].forEach(id =>
        expect(
          wrapper.get(`[data-testid="${id}"]`).attributes('disabled')
        ).toBeDefined()
      );
      expect(wrapper.get('[data-testid="share-window-closed"]').text()).toBe(
        'SHARE_IN_CHAT.WINDOW_CLOSED'
      );
      wrapper.unmount();
    });
  });

  it('does not show them in private notes nor in other inboxes', () => {
    [
      { ...cloud, isNote: true, isOnPrivateNote: true },
      { inbox: { channel_type: 'Channel::WebWidget' } },
      { inbox: { channel_type: 'Channel::Whatsapp', provider: 'default' } },
    ].forEach(props => {
      const wrapper = mountPanel({ ...props, compact: false });
      expect(wrapper.find('[data-testid="attach-menu-button"]').exists()).toBe(
        false
      );
      expect(wrapper.find('[data-testid="share-location"]').exists()).toBe(
        false
      );
      wrapper.unmount();
    });
  });
});

describe('Short link in ReplyBottomPanel', () => {
  const shorten = wrapper => wrapper.find('[data-test-id="shorten-link"]');

  beforeEach(() => {
    session.systems = ['chat', 'links'];
  });
  afterEach(() => {
    session.systems = ['chat', 'social'];
  });

  it('is a row of the "+" menu of the phone, which closes after it', async () => {
    const wrapper = mountPanel();
    await wrapper.get('[data-testid="reply-tools-button"]').trigger('click');
    expect(shorten(wrapper).text()).toBe('SHORT_LINKS.REPLY.BUTTON');

    await shorten(wrapper).trigger('click');
    expect(wrapper.emitted('shortenLink')).toHaveLength(1);
    expect(menuIsOpen(wrapper)).toBe(false);
    wrapper.unmount();
  });

  it('is a button of the desktop bar, named for screen readers', async () => {
    const wrapper = mountPanel({ compact: false });
    expect(shorten(wrapper).attributes('aria-label')).toBe(
      'SHORT_LINKS.REPLY.BUTTON'
    );

    await shorten(wrapper).trigger('click');
    expect(wrapper.emitted('shortenLink')).toHaveLength(1);
    wrapper.unmount();
  });

  it('is there in a private note and in every inbox', () => {
    [
      { isNote: true, isOnPrivateNote: true },
      { inbox: { channel_type: 'Channel::WebWidget' } },
      { inbox: { channel_type: 'Channel::Email' } },
    ].forEach(props =>
      [true, false].forEach(compact => {
        const wrapper = mountPanel({ ...props, compact });
        expect(shorten(wrapper).exists()).toBe(true);
        wrapper.unmount();
      })
    );
  });

  it.each([
    ['only the other systems', ['chat', 'social']],
    ['no list of systems in the session', undefined],
    ['no system at all', []],
  ])('is not offered to who has %s', (_, systems) => {
    session.systems = systems;
    [true, false].forEach(compact => {
      const wrapper = mountPanel({ compact });
      expect(shorten(wrapper).exists()).toBe(false);
      wrapper.unmount();
    });
  });

  it('leaves while the editor is closed or a voice message is recorded', () => {
    [{ isEditorDisabled: true }, { isRecordingAudio: true }].forEach(props =>
      [true, false].forEach(compact => {
        const wrapper = mountPanel({ ...props, compact });
        expect(shorten(wrapper).exists()).toBe(false);
        wrapper.unmount();
      })
    );
  });
});
