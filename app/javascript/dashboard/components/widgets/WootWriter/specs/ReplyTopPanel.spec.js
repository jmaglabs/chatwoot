import { ref } from 'vue';
import { shallowMount } from '@vue/test-utils';
import ReplyTopPanel from '../ReplyTopPanel.vue';
import { REPLY_EDITOR_MODES } from '../constants';

vi.mock('dashboard/composables/useKeyboardEvents', () => ({
  useKeyboardEvents: vi.fn(),
}));
const captain = vi.hoisted(() => ({ enabled: null }));
vi.mock('dashboard/composables/useCaptain', () => ({
  useCaptain: () => ({ captainTasksEnabled: captain.enabled }),
}));
vi.mock('dashboard/composables', () => ({ useTrack: vi.fn() }));

const mountPanel = props =>
  shallowMount(ReplyTopPanel, {
    props: { conversationId: 3, ...props },
    global: { mocks: { $t: key => key } },
  });

const suggestion = wrapper =>
  wrapper.findComponent({ name: 'CrmReplySuggestionButton' });

describe('ReplyTopPanel CRM reply suggestion', () => {
  beforeEach(() => {
    captain.enabled = ref(false);
  });

  it('offers the suggestion in reply mode', () => {
    const wrapper = mountPanel({ mode: REPLY_EDITOR_MODES.REPLY });

    expect(suggestion(wrapper).exists()).toBe(true);
    expect(suggestion(wrapper).props()).toMatchObject({
      conversationId: 3,
      disabled: false,
    });
  });

  it('hides it for private notes and restricted replies', () => {
    expect(
      suggestion(mountPanel({ mode: REPLY_EDITOR_MODES.NOTE })).exists()
    ).toBe(false);
    expect(
      suggestion(
        mountPanel({ mode: REPLY_EDITOR_MODES.REPLY, isReplyRestricted: true })
      ).exists()
    ).toBe(false);
  });

  it('disables it with the editor', () => {
    const wrapper = mountPanel({
      mode: REPLY_EDITOR_MODES.REPLY,
      isEditorDisabled: true,
    });

    expect(suggestion(wrapper).props('disabled')).toBe(true);
  });

  it('shows the icon only when the panel is narrow', () => {
    // jsdom has no layout: the panel measures 0 px wide.
    const wrapper = mountPanel({ mode: REPLY_EDITOR_MODES.REPLY });

    expect(suggestion(wrapper).props('compact')).toBe(true);
  });

  it('steps aside on a narrow panel that already shows Captain', () => {
    captain.enabled = ref(true);

    const wrapper = mountPanel({ mode: REPLY_EDITOR_MODES.REPLY });

    expect(suggestion(wrapper).exists()).toBe(false);
  });
});
