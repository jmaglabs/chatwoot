import { nextTick, ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { useAiHandoff } from '../useAiHandoff';

vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: () => true }),
}));
vi.mock('dashboard/api/crmAiAgents', () => ({
  default: { getHandoffs: vi.fn() },
}));
const store = vi.hoisted(() => ({ chat: undefined }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ({ value: () => store.chat }),
}));
vi.mock('dashboard/composables/useAttendanceWindows', () => ({
  useAttendanceWindows: () => ({
    partOf: chat => ({ settings: {}, chat, userId: 1, isAdmin: false }),
  }),
}));

// The server answers each request when the test says so.
const answers = [];
const answer = async (index, handoff) => {
  answers[index]({ data: { payload: handoff ? [handoff] : [] } });
  await flushPromises();
};

const conversation = ref(5);
const mounted = [];
const use = () => {
  let result;
  mounted.push(
    mount({
      setup() {
        result = useAiHandoff(() => conversation.value);
        return () => null;
      },
    })
  );
  return result;
};

describe('useAiHandoff', () => {
  beforeEach(() => {
    answers.length = 0;
    conversation.value = 5;
    store.chat = undefined;
    CrmAiAgentsAPI.getHandoffs.mockReset().mockImplementation(
      () =>
        new Promise(resolve => {
          answers.push(resolve);
        })
    );
  });
  afterEach(() => mounted.splice(0).forEach(wrapper => wrapper.unmount()));

  it('answers the icon and the strip with one request', async () => {
    const icon = use();
    const strip = use();
    expect(answers).toHaveLength(1);

    await answer(0, { id: 1, conversation_id: 5 });
    expect(icon.handoff.value.id).toBe(1);
    expect(strip.handoff.value.id).toBe(1);

    conversation.value = 6;
    await nextTick();
    expect(answers).toHaveLength(2);
  });

  it.each([
    [
      BUS_EVENTS.CRM_AI_HANDOFF_UPDATED,
      { handoff: { id: 1, conversation_id: 5 } },
    ],
    [BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, {}],
    [BUS_EVENTS.WEBSOCKET_RECONNECT, undefined],
  ])(
    'asks again when %s arrives with a request on its way',
    async (event, data) => {
      const icon = use();
      const strip = use();
      await nextTick();

      emitter.emit(event, data);
      // One new request for both, started after the event.
      expect(answers).toHaveLength(2);

      await answer(1, { id: 1, conversation_id: 5 });
      // The old answer arrives last and does not count.
      await answer(0, null);
      expect(icon.handoff.value.id).toBe(1);
      expect(strip.handoff.value.id).toBe(1);
    }
  );

  it.each([
    ['the responsible person', { id: 1 }, true],
    ['somebody else', { id: 2 }, false],
    ['anyone while nobody has it', null, true],
  ])('lets %s give it back', async (_, assignee, allowed) => {
    store.chat = { id: 5, status: 'open', meta: { assignee } };
    const icon = use();
    await answer(0, { id: 1, conversation_id: 5 });
    expect(icon.canGiveBack.value).toBe(allowed);
  });

  it('asks again after an action, even with a request on its way', async () => {
    const icon = use();
    await nextTick();

    icon.load();
    expect(answers).toHaveLength(2);

    await answer(0, { id: 1, conversation_id: 5 });
    expect(icon.isReady.value).toBe(false);
    await answer(1, null);
    expect(icon.isReady.value).toBe(true);
    expect(icon.handoff.value).toBe(null);
  });
});
