import { enableAutoUnmount, mount } from '@vue/test-utils';
import { nextTick, ref } from 'vue';
import ConversationCallMenu from '../ConversationCallMenu.vue';

const mockModules = ref(true);
const mockWhatsapp = { visible: true, busy: false, open: vi.fn() };
const mockPhone = { visible: false, busy: false, open: vi.fn() };
const mockVideo = { open: vi.fn() };

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
vi.mock('dashboard/composables/usePendingRule', () => ({
  usePendingRule: () => ({
    waitsToBeTaken: chat => chat.status === 'pending',
  }),
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

vi.mock('dashboard/composables/useAccountModules', () => ({
  useAccountModules: () => ({ isModuleOn: () => mockModules.value }),
}));

const callStub = call => ({
  template: '<i />',
  setup(_, { expose }) {
    expose({ ...call });
  },
});

const MENU = 'CONVERSATION.HEADER.CALL_MENU';

// A menu left on the page would also take F10 in the next test
enableAutoUnmount(afterEach);

const mountMenu = async (inbox = { id: 1 }, options = {}) => {
  const wrapper = mount(ConversationCallMenu, {
    ...options,
    props: {
      conversation: { id: 42, messages: [], can_reply: true },
      inbox,
      contact: { id: 5, name: 'Maria Cliente' },
      ...options.props,
    },
    global: {
      stubs: {
        WhatsappCallButton: callStub(mockWhatsapp),
        TwilioCallButton: callStub(mockPhone),
        ConversationVideoCallButton: callStub(mockVideo),
      },
      directives: { 'on-clickaway': {}, tooltip: {} },
    },
  });
  await nextTick();
  return wrapper;
};

const openMenu = async wrapper => {
  await wrapper.find('[data-test-id="call-menu-button"]').trigger('click');
  return wrapper.findAll('[data-test-id="call-menu"] button');
};

describe('ConversationCallMenu', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    denied.clear();
    mockModules.value = true;
    Object.assign(mockWhatsapp, { visible: true, busy: false });
    Object.assign(mockPhone, { visible: false, busy: false });
  });

  it('is one button that opens the choice between voice and video', async () => {
    const wrapper = await mountMenu();
    expect(wrapper.findAll('button')).toHaveLength(1);

    const options = await openMenu(wrapper);
    expect(options.map(option => option.text())).toEqual([
      `${MENU}.VOICE`,
      `${MENU}.VIDEO`,
    ]);
  });

  it('offers nothing to who cannot make calls', async () => {
    denied.add('call_make');
    const wrapper = await mountMenu();

    expect(wrapper.findAll('button')).toHaveLength(0);
  });

  it('opens the chosen call and closes the menu', async () => {
    const wrapper = await mountMenu();
    await (await openMenu(wrapper))[0].trigger('click');
    expect(mockWhatsapp.open).toHaveBeenCalledTimes(1);
    expect(mockVideo.open).not.toHaveBeenCalled();
    expect(wrapper.find('[data-test-id="call-menu"]').exists()).toBe(false);

    await (await openMenu(wrapper))[1].trigger('click');
    expect(mockVideo.open).toHaveBeenCalledTimes(1);
  });

  it('tells WhatsApp and phone calls apart when both are available', async () => {
    mockPhone.visible = true;
    const options = await openMenu(await mountMenu());
    expect(options.map(option => option.text())).toEqual([
      `${MENU}.VOICE_WHATSAPP`,
      `${MENU}.VOICE_PHONE`,
      `${MENU}.VIDEO`,
    ]);

    await options[1].trigger('click');
    expect(mockPhone.open).toHaveBeenCalledTimes(1);
  });

  it('calls it just a voice call in a voice inbox', async () => {
    mockWhatsapp.visible = false;
    mockPhone.visible = true;
    const options = await openMenu(
      await mountMenu({ id: 3, channel_type: 'Channel::TwilioVoice' })
    );
    expect(options[0].text()).toBe(`${MENU}.VOICE`);
  });

  it('keeps only video when the inbox or the account has no voice calls', async () => {
    mockModules.value = false;
    const options = await openMenu(await mountMenu());
    expect(options.map(option => option.text())).toEqual([`${MENU}.VIDEO`]);
  });

  it('keeps the name of the button and the menu when only the icon fits', async () => {
    const wrapper = await mountMenu({ id: 1 }, { props: { iconOnly: true } });
    const button = wrapper.find('[data-test-id="call-menu-button"]');

    expect(button.text()).toBe('');
    expect(button.attributes('aria-label')).toBe(`${MENU}.BUTTON`);
    expect(await openMenu(wrapper)).toHaveLength(2);
    expect(wrapper.find('[data-test-id="call-menu"]').classes()).toContain(
      'ltr:left-0'
    );
  });

  it('tells screen readers that the button opens a menu, and its state', async () => {
    const wrapper = await mountMenu();
    const button = wrapper.find('[data-test-id="call-menu-button"]');
    expect(button.attributes('aria-haspopup')).toBe('menu');
    expect(button.attributes('aria-expanded')).toBe('false');
    await openMenu(wrapper);
    expect(button.attributes('aria-expanded')).toBe('true');
  });

  it('gives the focus back to the button with Esc and after a choice', async () => {
    const wrapper = await mountMenu({ id: 1 }, { attachTo: document.body });
    const button = wrapper.find('[data-test-id="call-menu-button"]').element;

    let options = await openMenu(wrapper);
    options[1].element.focus();
    await options[1].trigger('keydown', { key: 'Escape' });
    expect(wrapper.find('[data-test-id="call-menu"]').exists()).toBe(false);
    expect(document.activeElement).toBe(button);

    options = await openMenu(wrapper);
    options[1].element.focus();
    await options[1].trigger('click');
    expect(document.activeElement).toBe(button);
    wrapper.unmount();
  });

  it('leaves the focus alone when Esc finds the menu closed', async () => {
    const wrapper = await mountMenu({ id: 1 }, { attachTo: document.body });
    const button = wrapper.find('[data-test-id="call-menu-button"]');
    await button.trigger('keydown', { key: 'Escape' });
    expect(document.activeElement).not.toBe(button.element);
    wrapper.unmount();
  });

  it('blocks a second voice call while one is active', async () => {
    mockWhatsapp.busy = true;
    const options = await openMenu(await mountMenu());
    expect(options[0].attributes('disabled')).toBeDefined();
  });
});

describe('ConversationCallMenu on F10', () => {
  const pressF10 = () =>
    document.body.dispatchEvent(
      new KeyboardEvent('keydown', {
        key: 'F10',
        bubbles: true,
        cancelable: true,
      })
    );

  beforeEach(() => {
    vi.clearAllMocks();
    denied.clear();
    mockModules.value = true;
  });

  it('only opens the menu: no call starts', async () => {
    const wrapper = await mountMenu(undefined, { attachTo: document.body });
    pressF10();
    await nextTick();

    expect(wrapper.find('[data-test-id="call-menu"]').exists()).toBe(true);
    expect(
      wrapper.find('[data-test-id="call-menu-button"]').attributes()[
        'aria-expanded'
      ]
    ).toBe('true');
    expect(mockWhatsapp.open).not.toHaveBeenCalled();
    expect(mockVideo.open).not.toHaveBeenCalled();
  });

  it('does nothing for who cannot make calls', async () => {
    denied.add('call_make');
    const wrapper = await mountMenu();
    pressF10();
    await nextTick();

    expect(wrapper.find('[data-test-id="call-menu"]').exists()).toBe(false);
  });

  it('tells the calls when a person has to take the conversation first', async () => {
    const mustTake = async status => {
      const conversation = { id: 42, messages: [], status };
      const wrapper = await mountMenu({ id: 1 }, { props: { conversation } });
      return wrapper.findAll('i').map(call => call.attributes('must-take'));
    };
    expect(await mustTake('pending')).toEqual(['true', undefined, 'true']);
    expect(await mustTake('open')).toEqual(['false', undefined, 'false']);
  });
});
