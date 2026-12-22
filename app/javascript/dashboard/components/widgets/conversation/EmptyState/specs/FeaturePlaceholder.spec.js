import { mount } from '@vue/test-utils';
import FeaturePlaceholder from '../FeaturePlaceholder.vue';

const mountPlaceholder = ({ platform = 'Win32', uiSettings = {} } = {}) => {
  vi.spyOn(navigator, 'platform', 'get').mockReturnValue(platform);
  return mount(FeaturePlaceholder, {
    global: {
      mocks: {
        $t: key => key,
        $store: { getters: { getUISettings: uiSettings } },
      },
    },
  });
};

describe('FeaturePlaceholder', () => {
  afterEach(() => vi.restoreAllMocks());

  it('shows Ctrl K and F1 on Windows', () => {
    const text = mountPlaceholder().text();
    expect(text).toContain('Ctrl');
    expect(text).toContain('F1');
    expect(text).not.toContain('⌘');
    expect(text).not.toContain('/');
  });

  it('shows ⌘ K on a Mac', () => {
    expect(mountPlaceholder({ platform: 'MacIntel' }).text()).toContain('⌘');
  });

  it('hides F1 when the F keys are off', () => {
    const text = mountPlaceholder({
      uiSettings: { function_keys_disabled: true },
    }).text();
    expect(text).not.toContain('F1');
    expect(text).not.toContain('CONVERSATION.EMPTY_STATE.KEYBOARD_SHORTCUTS');
  });
});
