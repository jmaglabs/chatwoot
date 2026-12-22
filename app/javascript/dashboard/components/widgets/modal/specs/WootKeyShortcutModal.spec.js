import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import WootKeyShortcutModal from '../WootKeyShortcutModal.vue';
import { SHORTCUT_KEYS, SHORTCUT_SECTIONS } from '../constants';

const uiSettings = ref({});
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ uiSettings }),
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const mountModal = async platform => {
  vi.spyOn(navigator, 'platform', 'get').mockReturnValue(platform || 'Win32');
  const wrapper = mount(WootKeyShortcutModal, {
    props: { show: true },
    global: {
      mocks: { $t: key => key },
      stubs: {
        'woot-modal': { template: '<div><slot /></div>' },
        'woot-modal-header': { template: '<header />' },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const keysOf = (wrapper, id) =>
  wrapper
    .get(`[data-testid="shortcut-${id}"]`)
    .findAll('kbd')
    .map(kbd => kbd.text());

describe('WootKeyShortcutModal', () => {
  afterEach(() => {
    uiSettings.value = {};
    vi.restoreAllMocks();
  });

  it('groups the shortcuts in Conversation, Reply and Navigation', async () => {
    const wrapper = await mountModal();
    SHORTCUT_SECTIONS.forEach(section => {
      expect(
        wrapper.get(`[data-testid="shortcuts-${section}"]`).text()
      ).toContain(`KEYBOARD_SHORTCUTS.SECTIONS.${section}`);
    });
    expect(wrapper.findAll('li')).toHaveLength(SHORTCUT_KEYS.length);
  });

  it('has one shortcut per action and drops the repeated ones', () => {
    const labels = SHORTCUT_KEYS.map(({ label }) => label);
    const bindings = SHORTCUT_KEYS.flatMap(({ keySet }) => keySet);
    expect(new Set(labels).size).toBe(labels.length);
    expect(new Set(bindings).size).toBe(bindings.length);
    ['$mod+Slash', 'Alt+KeyE', 'Alt+KeyP', 'Alt+KeyL'].forEach(binding =>
      expect(bindings).not.toContain(binding)
    );
    expect(bindings).not.toEqual(
      expect.arrayContaining([expect.stringMatching(/^F(5|11|12)$/)])
    );
  });

  it('shows Ctrl and Alt on Windows', async () => {
    const wrapper = await mountModal('Win32');
    expect(keysOf(wrapper, 'command_menu')).toEqual(['Ctrl', 'K']);
    expect(keysOf(wrapper, 'resolve_and_next')).toEqual(['Ctrl', 'Alt', 'E']);
    expect(keysOf(wrapper, 'resolve_or_reopen')).toEqual(['F4']);
    expect(wrapper.get('[data-testid="shortcuts-intro"]').text()).toContain(
      'KEYBOARD_SHORTCUTS.INTRO.WINDOWS'
    );
    expect(wrapper.text()).not.toMatch(/⌘|⌥|Win \//);
  });

  it('shows ⌘ and ⌥ on a Mac, with the fn note', async () => {
    const wrapper = await mountModal('MacIntel');
    expect(keysOf(wrapper, 'command_menu')).toEqual(['⌘', 'K']);
    expect(keysOf(wrapper, 'snooze')).toEqual(['⌥', 'M']);
    expect(wrapper.get('[data-testid="shortcuts-intro"]').text()).toContain(
      'KEYBOARD_SHORTCUTS.INTRO.MAC'
    );
    expect(wrapper.text()).not.toContain('Ctrl');
  });

  it('switches between Windows and Mac keys', async () => {
    const wrapper = await mountModal('Win32');
    const mac = wrapper.get('[data-testid="platform-mac"]');
    expect(mac.attributes('aria-pressed')).toBe('false');

    await mac.trigger('click');
    expect(mac.attributes('aria-pressed')).toBe('true');
    expect(keysOf(wrapper, 'add_attachment')).toEqual(['⌘', '⌥', 'A']);

    await wrapper.get('[data-testid="platform-windows"]').trigger('click');
    expect(keysOf(wrapper, 'add_attachment')).toEqual(['Ctrl', 'Alt', 'A']);
  });

  it('explains Esc and lists the arrows', async () => {
    const wrapper = await mountModal();
    const leave = wrapper.get('[data-testid="shortcut-leave_conversation"]');
    expect(leave.text()).toContain(
      'KEYBOARD_SHORTCUTS.HINTS.LEAVE_CONVERSATION'
    );
    expect(keysOf(wrapper, 'leave_conversation')).toEqual(['Esc']);
    expect(keysOf(wrapper, 'move_in_lists')).toEqual(['↑', '↓']);
    expect(wrapper.text()).not.toMatch(/Up|Down/);
  });

  it('says where to turn the F keys on when they are off', async () => {
    const enabled = await mountModal();
    expect(enabled.find('[data-testid="function-keys-off"]').exists()).toBe(
      false
    );

    uiSettings.value = { function_keys_disabled: true };
    const wrapper = await mountModal();
    expect(wrapper.get('[data-testid="function-keys-off"]').text()).toContain(
      'KEYBOARD_SHORTCUTS.FUNCTION_KEYS.OFF_NOTE'
    );
    expect(
      wrapper.get('[data-testid="shortcut-resolve_or_reopen"]').classes()
    ).toContain('opacity-60');
  });
});
