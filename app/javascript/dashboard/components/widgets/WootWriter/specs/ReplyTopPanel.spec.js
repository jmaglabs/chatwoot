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
const panel = vi.hoisted(() => ({ width: null }));
vi.mock('@vueuse/core', async importOriginal => ({
  ...(await importOriginal()),
  useElementSize: () => ({ width: panel.width }),
}));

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
    panel.width = ref(600);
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
    panel.width = ref(320);
    const wrapper = mountPanel({ mode: REPLY_EDITOR_MODES.REPLY });

    expect(suggestion(wrapper).props('compact')).toBe(true);
  });

  it('shows the name when the panel has room for it', () => {
    const wrapper = mountPanel({ mode: REPLY_EDITOR_MODES.REPLY });

    expect(suggestion(wrapper).props('compact')).toBe(false);
  });

  it('steps aside when even the icon would wrap the mode toggle', () => {
    panel.width = ref(290);

    const wrapper = mountPanel({ mode: REPLY_EDITOR_MODES.REPLY });

    expect(suggestion(wrapper).exists()).toBe(false);
  });

  it('steps aside on a narrow panel that already shows Captain', () => {
    captain.enabled = ref(true);
    panel.width = ref(380);

    const wrapper = mountPanel({ mode: REPLY_EDITOR_MODES.REPLY });

    expect(suggestion(wrapper).exists()).toBe(false);
  });

  it('adds no empty space next to the mode toggle on narrow screens', () => {
    const wrapper = mountPanel({ mode: REPLY_EDITOR_MODES.NOTE });
    const columns = wrapper.element.children;

    // Toggle and the spacer only: the empty right column would cost 8 px.
    expect(columns).toHaveLength(2);
    expect(columns[1].className).not.toContain('mx-4');
  });

  it('keeps the spacing around the length warning', () => {
    const wrapper = mountPanel({
      mode: REPLY_EDITOR_MODES.REPLY,
      isMessageLengthReachingThreshold: true,
    });

    expect(wrapper.element.children[1].className).toContain('mx-4');
  });
});
