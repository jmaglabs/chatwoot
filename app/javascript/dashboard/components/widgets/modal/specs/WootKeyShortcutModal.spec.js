import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import WootKeyShortcutModal from '../WootKeyShortcutModal.vue';

const uiSettings = ref({});
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ uiSettings }),
}));
vi.mock('dashboard/composables/useDetectKeyboardLayout', () => ({
  useDetectKeyboardLayout: () => Promise.resolve('QWERTY'),
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const mountModal = async () => {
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

describe('WootKeyShortcutModal', () => {
  afterEach(() => {
    uiSettings.value = {};
  });

  it('lists Escape and the F keys, with the note for the Mac', async () => {
    const wrapper = await mountModal();
    expect(wrapper.text()).toContain(
      'KEYBOARD_SHORTCUTS.TITLE.LEAVE_CONVERSATION'
    );
    expect(wrapper.text()).toContain('Esc');

    const section = wrapper.get('[data-testid="function-key-shortcuts"]');
    expect(section.text()).toContain(
      'KEYBOARD_SHORTCUTS.FUNCTION_KEYS.MAC_NOTE'
    );
    ['F1', 'F2', 'F3', 'F4', 'F6', 'F7', 'F8', 'F9', 'F10'].forEach(key =>
      expect(section.text()).toContain(key)
    );
    expect(section.text()).toContain(
      'KEYBOARD_SHORTCUTS.FUNCTION_KEYS.KEYS.GIVE_BACK_TO_AI'
    );
    expect(section.text()).not.toMatch(/F5|F11|F12/);
  });

  it('says where to turn them on when they are off', async () => {
    uiSettings.value = { function_keys_disabled: true };
    const wrapper = await mountModal();
    const section = wrapper.get('[data-testid="function-key-shortcuts"]');
    expect(section.text()).toContain(
      'KEYBOARD_SHORTCUTS.FUNCTION_KEYS.OFF_NOTE'
    );
  });
});
