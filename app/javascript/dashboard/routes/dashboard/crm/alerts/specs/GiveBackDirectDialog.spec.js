import { flushPromises, mount } from '@vue/test-utils';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import GiveBackDirectDialog from '../GiveBackDirectDialog.vue';

const mocks = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/api/crmAiAgents', () => ({
  default: { getHandoffs: vi.fn(), resolveHandoff: vi.fn() },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title', 'description', 'disableClose'],
    emits: ['confirm'],
    data: () => ({ shown: false }),
    methods: {
      open() {
        this.shown = true;
      },
      close() {
        this.shown = false;
      },
    },
    template:
      '<form v-if="shown" data-testid="dialog" @submit.prevent="$emit(\'confirm\')"><h2>{{ title }}</h2><slot name="footer" /></form>',
  },
}));

const target = {
  kind: 'handoff',
  id: 11,
  conversationId: 42,
  question: '',
  summary: 'Resumo fictício',
};
const alertNow = (overrides = {}) => ({
  data: {
    payload: [
      { id: 11, needs_guidance: false, customer_waiting: false, ...overrides },
    ],
  },
});
const givenBack = (overrides = {}) => ({
  data: { payload: { id: 11, ai_active: true, ...overrides } },
});

const give = async wrapper => {
  await wrapper.vm.give(target);
  await flushPromises();
};
const mounted = [];
const mountAndGive = async () => {
  const wrapper = mount(GiveBackDirectDialog, { attachTo: document.body });
  mounted.push(wrapper);
  await give(wrapper);
  return wrapper;
};
const dialogOf = wrapper => wrapper.find('[data-testid="dialog"]');
const toast = () => mocks.alert.mock.calls.at(-1)[0];

describe('Devolver para a IA sem orientação', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue(alertNow());
    CrmAiAgentsAPI.resolveHandoff.mockResolvedValue(givenBack());
  });
  afterEach(() => mounted.splice(0).forEach(wrapper => wrapper.unmount()));

  it('gives it back at once, without a text, and says when the AI answers', async () => {
    const wrapper = await mountAndGive();

    expect(CrmAiAgentsAPI.getHandoffs).toHaveBeenCalledWith({
      conversation_id: 42,
    });
    expect(CrmAiAgentsAPI.resolveHandoff.mock.calls).toEqual([[11]]);
    expect(dialogOf(wrapper).exists()).toBe(false);
    expect(toast()).toBe('CRM_AI_AGENTS.GIVE_BACK.DONE');
    expect(wrapper.emitted('done')).toEqual([[target]]);
  });

  it('asks first when the last message of the customer has no answer', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue(
      alertNow({ customer_waiting: true })
    );
    CrmAiAgentsAPI.resolveHandoff.mockResolvedValue(
      givenBack({ customer_waiting: true })
    );
    const wrapper = await mountAndGive();

    expect(CrmAiAgentsAPI.resolveHandoff).not.toHaveBeenCalled();
    expect(dialogOf(wrapper).text()).toContain(
      'CRM_AI_AGENTS.GIVE_BACK.WAITING_TITLE'
    );

    await wrapper.get('[data-testid="give-back-anyway"]').trigger('click');
    await flushPromises();
    expect(CrmAiAgentsAPI.resolveHandoff).toHaveBeenCalledTimes(1);
    expect(toast()).toBe('CRM_AI_AGENTS.GIVE_BACK.DONE');
    expect(dialogOf(wrapper).exists()).toBe(false);
    expect(wrapper.emitted('done')).toHaveLength(1);
  });

  it('goes from that question to the guidance, or back, without giving back', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue(
      alertNow({ customer_waiting: true })
    );
    const wrapper = await mountAndGive();

    await wrapper.get('[data-testid="give-back-cancel"]').trigger('click');
    expect(dialogOf(wrapper).exists()).toBe(false);
    expect(wrapper.emitted('guide')).toBeUndefined();

    await give(wrapper);
    await wrapper.get('[data-testid="give-back-guide"]').trigger('submit');
    expect(dialogOf(wrapper).exists()).toBe(false);
    expect(wrapper.emitted('guide')).toEqual([[target]]);
    expect(CrmAiAgentsAPI.resolveHandoff).not.toHaveBeenCalled();
  });

  it('warns after it when the message came in between, or could not be checked', async () => {
    CrmAiAgentsAPI.getHandoffs.mockRejectedValue(new Error('offline'));
    CrmAiAgentsAPI.resolveHandoff.mockResolvedValue(
      givenBack({ customer_waiting: true })
    );
    await mountAndGive();

    expect(toast()).toBe('CRM_AI_AGENTS.GIVE_BACK.DONE_WAITING');
  });

  it('says so when the inbox has no AI anymore', async () => {
    CrmAiAgentsAPI.resolveHandoff.mockResolvedValue(
      givenBack({ ai_active: false, customer_waiting: true })
    );
    await mountAndGive();

    expect(toast()).toBe('CRM_AI_AGENTS.GIVE_BACK.DONE_NO_AI');
  });

  it('shows the refusal of the server when a doubt came meanwhile', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue(
      alertNow({ needs_guidance: true, customer_waiting: true })
    );
    CrmAiAgentsAPI.resolveHandoff.mockRejectedValue({
      response: { data: { message: 'A IA está com uma dúvida.' } },
    });
    const wrapper = await mountAndGive();

    expect(dialogOf(wrapper).exists()).toBe(false);
    expect(toast()).toBe('A IA está com uma dúvida.');
    expect(wrapper.emitted('failed')).toEqual([[target]]);
    expect(wrapper.emitted('done')).toBeUndefined();
  });

  it('gives it back once on a double click', async () => {
    const wrapper = mount(GiveBackDirectDialog);
    mounted.push(wrapper);
    wrapper.vm.give(target);
    wrapper.vm.give(target);
    await flushPromises();

    expect(CrmAiAgentsAPI.resolveHandoff).toHaveBeenCalledTimes(1);
  });
});
