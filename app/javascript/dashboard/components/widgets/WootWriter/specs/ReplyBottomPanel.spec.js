import { mount } from '@vue/test-utils';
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

const store = createStore({
  getters: {
    getCurrentAccountId: () => 1,
    'accounts/isFeatureEnabledonAccount': () => () => false,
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
