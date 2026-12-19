import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import InboxesAPI from 'dashboard/api/inboxes';
import InboxChatbots from './InboxChatbots.vue';

const mocks = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/inboxes', () => ({
  default: { getChatbots: vi.fn(), updateChatbots: vi.fn() },
}));

const chatbots = [
  {
    id: 3,
    name: 'Boas-vindas',
    description: 'Menu inicial',
    enabled: true,
    published: true,
  },
  {
    id: 4,
    name: 'Pesquisa',
    description: '',
    enabled: false,
    published: false,
  },
];

const answer = (ids, list = chatbots) => ({
  data: { payload: { chatbot_ids: ids, chatbots: list } },
});

const mountPanel = async (props = {}) => {
  const wrapper = mount(InboxChatbots, {
    props: { inboxId: '7', ...props },
    global: { stubs: { RouterLink: RouterLinkStub, Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

const boxes = wrapper => wrapper.findAll('input[type="checkbox"]');
const checks = wrapper => boxes(wrapper).map(item => item.element.checked);
const check = async (wrapper, index, value) => {
  await boxes(wrapper)[index].setValue(value);
  await flushPromises();
};

describe('Chatbots of an inbox', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('lists the chatbots and marks the ones linked here', async () => {
    InboxesAPI.getChatbots.mockResolvedValue(answer([3]));
    const wrapper = await mountPanel();

    expect(InboxesAPI.getChatbots).toHaveBeenCalledWith('7');
    expect(checks(wrapper)).toEqual([true, false]);
    expect(wrapper.text()).toContain('Menu inicial');
    expect(wrapper.emitted('loaded')).toEqual([[true]]);
    expect(wrapper.emitted('linkedCount').at(-1)).toEqual([1]);
  });

  it('shows off and draft badges, and the editor link only when linked', async () => {
    InboxesAPI.getChatbots.mockResolvedValue(answer([3]));
    const wrapper = await mountPanel();

    const second = wrapper.get('[data-testid="inbox-chatbot-4"]');
    expect(second.find('[data-testid="inbox-chatbot-off"]').exists()).toBe(
      true
    );
    expect(second.find('[data-testid="inbox-chatbot-draft"]').exists()).toBe(
      true
    );
    const first = wrapper.get('[data-testid="inbox-chatbot-3"]');
    expect(first.find('[data-testid="inbox-chatbot-off"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="inbox-chatbot-open"]').exists()).toBe(
      false
    );

    InboxesAPI.updateChatbots.mockResolvedValue(answer([3, 4]));
    await check(wrapper, 1, true);

    const open = wrapper.getComponent(RouterLinkStub);
    expect(open.props('to')).toEqual({
      name: 'crm_chatbot',
      params: { chatbotId: 4 },
      query: undefined,
    });
  });

  it('saves each check right away', async () => {
    InboxesAPI.getChatbots.mockResolvedValue(answer([3]));
    InboxesAPI.updateChatbots.mockResolvedValue(answer([3, 4]));
    const wrapper = await mountPanel();

    await check(wrapper, 1, true);

    expect(InboxesAPI.updateChatbots).toHaveBeenCalledWith('7', [3, 4]);
    expect(checks(wrapper)).toEqual([true, true]);
    expect(mocks.alert).toHaveBeenCalledWith('CRM_CHATBOTS.INBOX.SAVED');
    expect(wrapper.emitted('linkedCount').at(-1)).toEqual([2]);

    InboxesAPI.updateChatbots.mockResolvedValue(answer([4]));
    await check(wrapper, 0, false);
    expect(InboxesAPI.updateChatbots).toHaveBeenLastCalledWith('7', [4]);
    expect(checks(wrapper)).toEqual([false, true]);
  });

  it('puts the check back and shows the reason when saving fails', async () => {
    InboxesAPI.getChatbots.mockResolvedValue(answer([3]));
    InboxesAPI.updateChatbots.mockRejectedValue({
      response: { data: { message: 'Remova o Agent Bot' } },
    });
    const wrapper = await mountPanel();

    await check(wrapper, 1, true);

    expect(checks(wrapper)).toEqual([true, false]);
    expect(wrapper.get('[data-testid="inbox-chatbots-error"]').text()).toBe(
      'Remova o Agent Bot'
    );
    expect(mocks.alert).not.toHaveBeenCalled();
  });

  it('locks the list while an external bot answers', async () => {
    InboxesAPI.getChatbots.mockResolvedValue(answer([3]));
    const wrapper = await mountPanel({ locked: true });

    expect(boxes(wrapper).every(item => item.element.disabled)).toBe(true);
  });

  it('says when no chatbot exists yet', async () => {
    InboxesAPI.getChatbots.mockResolvedValue(answer([], []));
    const wrapper = await mountPanel();

    expect(wrapper.find('[data-testid="inbox-chatbots-empty"]').exists()).toBe(
      true
    );
    expect(wrapper.emitted('linkedCount').at(-1)).toEqual([0]);
  });

  it('reports a failed load as not loaded', async () => {
    InboxesAPI.getChatbots.mockRejectedValue(new Error('down'));
    const wrapper = await mountPanel();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'CRM_CHATBOTS.LOAD_ERROR'
    );
    expect(wrapper.emitted('loaded')).toEqual([[false]]);
  });

  it('removes every chatbot from the inbox', async () => {
    InboxesAPI.getChatbots.mockResolvedValue(answer([3, 4]));
    InboxesAPI.updateChatbots.mockResolvedValue(answer([]));
    const wrapper = await mountPanel();

    await expect(wrapper.vm.unlinkAll()).resolves.toBe(true);
    expect(InboxesAPI.updateChatbots).toHaveBeenCalledWith('7', []);
    expect(wrapper.emitted('linkedCount').at(-1)).toEqual([0]);
  });

  it('reloads the list when removing them all fails', async () => {
    InboxesAPI.getChatbots.mockResolvedValue(answer([3]));
    InboxesAPI.updateChatbots.mockRejectedValue(new Error('down'));
    const wrapper = await mountPanel();

    await expect(wrapper.vm.unlinkAll()).resolves.toBe(false);
    await flushPromises();
    expect(InboxesAPI.getChatbots).toHaveBeenCalledTimes(2);
    expect(checks(wrapper)).toEqual([true, false]);
  });
});
