import { flushPromises, mount } from '@vue/test-utils';
import WebhookBotsPanel from '../components/WebhookBotsPanel.vue';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  dispatch: vi.fn(),
  open: vi.fn(),
  close: vi.fn(),
  modalOpen: vi.fn(),
  bots: [],
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/store', async () => {
  const { ref } = await import('vue');
  return {
    useStore: () => ({ dispatch: mocks.dispatch }),
    useMapGetter: name =>
      ref(name === 'agentBots/getBots' ? mocks.bots : { isDeleting: false }),
  };
});
vi.mock('../../../settings/agentBots/components/AgentBotModal.vue', () => ({
  default: {
    props: ['type', 'selectedBot'],
    setup(_, { expose }) {
      expose({ dialogRef: { open: mocks.modalOpen } });
    },
    template:
      '<div data-testid="bot-modal" :data-type="type">{{ selectedBot.name }}</div>',
  },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    emits: ['confirm'],
    setup(_, { expose }) {
      expose({ open: mocks.open, close: mocks.close });
    },
    template:
      '<button data-testid="dialog-confirm" @click="$emit(\'confirm\')" />',
  },
}));

const mountPanel = async () => {
  const wrapper = mount(WebhookBotsPanel);
  await flushPromises();
  return wrapper;
};

describe('Webhook bots inside AI agents', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.dispatch.mockResolvedValue();
    mocks.bots = [
      { id: 1, name: 'Typebot', outgoing_url: 'https://bot.example/hook' },
      { id: 2, name: 'Sistema', system_bot: true },
    ];
  });

  it('loads the bots and lists them with their webhook address', async () => {
    const wrapper = await mountPanel();
    const rows = wrapper.findAll('[data-testid="ai-webhook-row"]');

    expect(mocks.dispatch).toHaveBeenCalledWith('agentBots/get');
    expect(rows).toHaveLength(2);
    expect(rows[0].text()).toContain('Typebot');
    expect(rows[0].text()).toContain('https://bot.example/hook');
    // System bots can not be edited or deleted here.
    expect(rows[1].find('[data-testid="ai-webhook-edit"]').exists()).toBe(
      false
    );
  });

  it('opens the bot modal to create and to edit', async () => {
    const wrapper = await mountPanel();

    await wrapper.get('[data-testid="ai-webhook-add"]').trigger('click');
    expect(mocks.modalOpen).toHaveBeenCalledTimes(1);
    expect(
      wrapper.get('[data-testid="bot-modal"]').attributes('data-type')
    ).toBe('create');

    await wrapper.get('[data-testid="ai-webhook-edit"]').trigger('click');
    expect(mocks.modalOpen).toHaveBeenCalledTimes(2);
    expect(
      wrapper.get('[data-testid="bot-modal"]').attributes('data-type')
    ).toBe('edit');
    expect(wrapper.get('[data-testid="bot-modal"]').text()).toBe('Typebot');
  });

  it('deletes a bot only after confirmation', async () => {
    const wrapper = await mountPanel();

    await wrapper.get('[data-testid="ai-webhook-delete"]').trigger('click');
    expect(mocks.open).toHaveBeenCalled();
    expect(mocks.dispatch).not.toHaveBeenCalledWith('agentBots/delete', 1);

    await wrapper.get('[data-testid="dialog-confirm"]').trigger('click');
    await flushPromises();

    expect(mocks.dispatch).toHaveBeenCalledWith('agentBots/delete', 1);
    expect(mocks.alert).toHaveBeenCalledWith(
      'AGENT_BOTS.DELETE.API.SUCCESS_MESSAGE'
    );
    expect(mocks.close).toHaveBeenCalled();
  });

  it('shows an empty state without bots', async () => {
    mocks.bots = [];
    const wrapper = await mountPanel();

    expect(wrapper.find('[data-testid="ai-webhook-empty"]').exists()).toBe(
      true
    );
  });
});
