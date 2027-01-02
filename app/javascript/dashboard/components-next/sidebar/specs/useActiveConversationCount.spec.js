import { shallowMount } from '@vue/test-utils';
import { defineComponent, nextTick, ref } from 'vue';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { useActiveConversationCount } from '../useActiveConversationCount';

const visibility = ref('visible');
const dispatch = vi.fn();

vi.mock('@vueuse/core', () => ({
  useDocumentVisibility: () => visibility,
}));
vi.mock('vuex', () => ({ useStore: () => ({ dispatch }) }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ({ value: 0 }),
}));

const SETTLED_MS = 2000;

describe('useActiveConversationCount', () => {
  const accountId = ref(1);
  let wrapper;

  const TestComponent = defineComponent({
    setup() {
      useActiveConversationCount(accountId);
    },
    template: '<div />',
  });

  const changeSomething = () => emitter.emit('fetch_conversation_stats');

  beforeEach(() => {
    vi.useFakeTimers();
    visibility.value = 'visible';
    accountId.value = 1;
    wrapper = shallowMount(TestComponent);
  });

  afterEach(() => {
    wrapper.unmount();
    vi.clearAllTimers();
    vi.useRealTimers();
    vi.clearAllMocks();
  });

  it('asks for the number when the menu opens', () => {
    expect(dispatch).toHaveBeenCalledWith('conversationActiveCount/fetch');
    expect(dispatch).toHaveBeenCalledTimes(1);
  });

  it('asks at once and only once more for a burst of realtime events', () => {
    dispatch.mockClear();
    changeSomething();
    changeSomething();
    changeSomething();
    emitter.emit(BUS_EVENTS.WEBSOCKET_RECONNECT);
    expect(dispatch).toHaveBeenCalledTimes(1);

    vi.advanceTimersByTime(SETTLED_MS);
    expect(dispatch).toHaveBeenCalledTimes(2);
  });

  it('waits for a hidden tab to be seen again', async () => {
    dispatch.mockClear();
    visibility.value = 'hidden';
    await nextTick();
    changeSomething();
    vi.advanceTimersByTime(SETTLED_MS);
    expect(dispatch).not.toHaveBeenCalled();

    visibility.value = 'visible';
    await nextTick();
    vi.advanceTimersByTime(SETTLED_MS);
    expect(dispatch).toHaveBeenCalledTimes(1);
  });
});
