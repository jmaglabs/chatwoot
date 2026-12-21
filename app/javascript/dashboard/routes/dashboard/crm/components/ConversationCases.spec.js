import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import SupportCasesAPI from 'dashboard/api/supportCases';
import ConversationCases from './ConversationCases.vue';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/api/supportCases', () => ({ default: { list: vi.fn() } }));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params = {}, query = {}) => ({
      name,
      params,
      query,
    }),
  }),
}));

enableAutoUnmount(afterEach);

const RouterLinkStub = {
  props: ['to'],
  template: '<a :data-route="to.name"><slot /></a>',
};

const buildCase = id => ({ id, title: `Caso ${id}`, conversation_id: 12 });

const mountSection = async (conversationId = 12) => {
  const wrapper = mount(ConversationCases, {
    props: { conversationId },
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};

describe('ConversationCases', () => {
  afterEach(() => {
    vi.clearAllMocks();
    denied.clear();
  });

  it('asks only for the cases of this conversation', async () => {
    SupportCasesAPI.list.mockResolvedValue({
      data: { payload: [], next_page: null },
    });
    await mountSection(12);

    expect(SupportCasesAPI.list).toHaveBeenCalledWith({ conversation_id: 12 });
  });

  it('shows a one-line empty state with a zero count', async () => {
    SupportCasesAPI.list.mockResolvedValue({
      data: { payload: [], next_page: null },
    });
    const wrapper = await mountSection();

    expect(wrapper.find('[data-test="no-cases"]').text()).toBe(
      'CRM_CASES.PANEL.EMPTY'
    );
    expect(wrapper.find('[data-test="cases-count"]').text()).toBe('0');
  });

  it('has no way to open a case by hand: only the AI opens one', async () => {
    SupportCasesAPI.list.mockResolvedValue({
      data: { payload: [buildCase(1)], next_page: null },
    });
    const wrapper = await mountSection();

    expect(wrapper.find('[data-test="new-case"]').exists()).toBe(false);
    expect(wrapper.findAll('[data-route="crm_case_new"]')).toHaveLength(0);
    expect(
      wrapper.find('[data-test="case-link"]').attributes('data-route')
    ).toBe('crm_attendance_case');
    expect(
      wrapper.find('[data-test="cases-title"]').attributes('data-route')
    ).toBe('crm_attendance');
  });

  it('lists up to three open cases and links to the rest', async () => {
    SupportCasesAPI.list.mockResolvedValue({
      data: { payload: [1, 2, 3, 4].map(buildCase), next_page: null },
    });
    const wrapper = await mountSection();

    expect(wrapper.findAll('[data-test="case-link"]')).toHaveLength(3);
    expect(wrapper.find('[data-test="cases-count"]').text()).toBe('4');
    expect(wrapper.find('[data-test="all-cases"]').exists()).toBe(true);
  });

  it('marks the count when there are more pages', async () => {
    SupportCasesAPI.list.mockResolvedValue({
      data: { payload: [buildCase(1)], next_page: 2 },
    });
    const wrapper = await mountSection();

    expect(wrapper.find('[data-test="cases-count"]').text()).toBe('1+');
  });

  it('offers to try again when loading fails', async () => {
    SupportCasesAPI.list.mockRejectedValueOnce(new Error('down'));
    const wrapper = await mountSection();

    expect(wrapper.find('[role="alert"]').exists()).toBe(true);

    SupportCasesAPI.list.mockResolvedValue({
      data: { payload: [], next_page: null },
    });
    await wrapper.find('[role="alert"] button').trigger('click');
    await flushPromises();

    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    expect(wrapper.find('[data-test="no-cases"]').exists()).toBe(true);
  });

  it('has no link to Atendimento for who does not have that page', async () => {
    denied.add('attendance_view');
    SupportCasesAPI.list.mockResolvedValue({
      data: { payload: [1, 2, 3, 4].map(buildCase), next_page: null },
    });
    const wrapper = await mountSection();

    expect(wrapper.text()).toContain('CRM_CASES.TITLE');
    expect(wrapper.findAll('[data-test="case-link"]')).toHaveLength(3);
    expect(wrapper.findAll('[data-route="crm_attendance"]')).toHaveLength(0);
  });
});
