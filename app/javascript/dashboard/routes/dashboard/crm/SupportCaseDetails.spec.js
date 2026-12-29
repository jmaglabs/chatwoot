import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import SupportCasesAPI from 'dashboard/api/supportCases';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import SupportCaseDetails from './SupportCaseDetails.vue';

const dispatch = vi.hoisted(() => vi.fn());
const alert = vi.hoisted(() => vi.fn());

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/api/supportCases', () => ({
  default: {
    show: vi.fn(),
    resolve: vi.fn(),
    acknowledge: vi.fn(),
    reply: vi.fn(),
    retryReply: vi.fn(),
    stopWaiting: vi.fn(),
  },
}));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
}));
vi.mock('vue-router', () => ({
  useRouter: () => ({}),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    route: { params: { caseId: '23' }, query: {}, fullPath: '/crm/cases/23' },
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));

vi.mock('../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<header><h1>{{ title }}</h1><p>{{ description }}</p><slot name="meta" /><slot name="tabs" /><slot name="actions" /></header>',
  },
}));

withFullI18n();

const mountDetails = async () => {
  const wrapper = mount(SupportCaseDetails, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};

describe('Case details in Atendimento', () => {
  afterEach(() => {
    vi.clearAllMocks();
    denied.clear();
  });

  it('lets a person take a new case, with no way to open one by hand', async () => {
    const item = {
      id: 23,
      title: 'Trocar produto',
      details: 'Cliente quer trocar o tamanho',
      conversation_id: 54,
      status: 'open',
      pilot_origin: false,
    };
    SupportCasesAPI.show.mockResolvedValue({ data: item });
    SupportCasesAPI.acknowledge.mockResolvedValue({
      data: { ...item, status: 'acknowledged', acknowledged_by_name: 'Ana' },
    });
    const wrapper = await mountDetails();

    expect(wrapper.text()).toContain('Case opened by the AI');
    expect(wrapper.text()).toContain('Not taken yet');
    expect(wrapper.text()).not.toContain('Open a case');

    await wrapper.get('[data-testid="case-take"]').trigger('click');
    await flushPromises();

    expect(SupportCasesAPI.acknowledge).toHaveBeenCalledWith('23');
    expect(dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(wrapper.text()).toContain('Taken by Ana');
    expect(wrapper.find('[data-testid="case-take"]').exists()).toBe(false);
    expect(wrapper.find('form').exists()).toBe(true);
    wrapper.unmount();
  });

  it('goes back to Atendimento filtered by cases', async () => {
    SupportCasesAPI.show.mockResolvedValue({
      data: { id: 23, title: 'X', conversation_id: 54, status: 'open' },
    });
    const wrapper = await mountDetails();

    const targets = wrapper
      .findAllComponents(RouterLinkStub)
      .map(link => link.props('to'));
    expect(targets).toContainEqual({
      name: 'crm_attendance',
      params: {},
      query: { tab: 'guidance', type: 'case' },
    });
    wrapper.unmount();
  });
});

describe('Answering a case', () => {
  const event = overrides => ({
    id: 1,
    kind: 'done',
    content: 'It leaves today',
    user_name: 'Ana',
    created_at: '2026-12-18T10:00:00Z',
    ...overrides,
  });
  const caseItem = overrides => ({
    id: 23,
    title: 'Invoice copy',
    details: 'The customer needs the invoice',
    conversation_id: 54,
    status: 'acknowledged',
    pilot_origin: false,
    waiting_on: null,
    attention: null,
    delivery_block: null,
    can_retry: false,
    events: [],
    ...overrides,
  });
  const show = async overrides => {
    SupportCasesAPI.show.mockResolvedValue({ data: caseItem(overrides) });
    return mountDetails();
  };
  const option = (wrapper, value) => wrapper.get(`input[value="${value}"]`);

  afterEach(() => {
    vi.clearAllMocks();
    denied.clear();
  });

  it('hides the answer and the new attempt from a role that only reads', async () => {
    denied.add('conversation_reply');
    const open = await show({ status: 'open' });
    expect(open.find('input[type="radio"]').exists()).toBe(false);
    open.unmount();

    const failed = await show({
      status: 'open',
      attention: 'not_sent',
      can_retry: true,
    });
    expect(failed.find('[data-testid="case-retry"]').exists()).toBe(false);
    failed.unmount();
  });

  it('sends the answer once and shows that the AI is telling the customer', async () => {
    let finish;
    SupportCasesAPI.reply.mockReturnValue(
      new Promise(resolve => {
        finish = resolve;
      })
    );
    const wrapper = await show();
    expect(wrapper.find('textarea').exists()).toBe(false);

    await option(wrapper, 'done').setValue();
    await wrapper.get('textarea').setValue(' It leaves today ');
    await wrapper.get('form').trigger('submit');
    await wrapper.get('form').trigger('submit');

    expect(SupportCasesAPI.reply).toHaveBeenCalledTimes(1);
    expect(SupportCasesAPI.reply).toHaveBeenCalledWith('23', {
      outcome: 'done',
      content: 'It leaves today',
      request_token: expect.stringMatching(/.+/),
    });

    finish({
      data: caseItem({
        waiting_on: 'delivery',
        events: [event({ delivery_status: 'pending' })],
      }),
    });
    await flushPromises();

    expect(alert).toHaveBeenCalledTimes(1);
    expect(wrapper.find('form').exists()).toBe(false);
    expect(wrapper.get('[data-testid="case-notice"]').text()).toContain(
      'The AI is telling the customer'
    );
    expect(wrapper.get('[data-testid="case-event"]').text()).toContain(
      'It leaves today'
    );
    wrapper.unmount();
  });

  it('keeps the text and the same token when the request fails', async () => {
    SupportCasesAPI.reply.mockRejectedValue({
      response: { data: { message: 'A person took the conversation' } },
    });
    const wrapper = await show();
    await option(wrapper, 'done').setValue();
    await wrapper.get('textarea').setValue('It leaves today');
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(wrapper.get('[role="alert"]').text()).toBe(
      'A person took the conversation'
    );
    expect(wrapper.get('textarea').element.value).toBe('It leaves today');

    await wrapper.get('form').trigger('submit');
    await flushPromises();
    const [first, second] = SupportCasesAPI.reply.mock.calls;
    expect(second[1].request_token).toBe(first[1].request_token);
    expect(alert).not.toHaveBeenCalled();
    wrapper.unmount();
  });

  it('says why the AI cannot write now and leaves only the options that do not need it', async () => {
    const wrapper = await show({
      delivery_block: {
        code: 'messaging_window_closed',
        message: 'The 24 hours are over.',
      },
    });

    expect(wrapper.get('[data-testid="case-block"]').text()).toContain(
      'The 24 hours are over.'
    );
    expect(option(wrapper, 'done').element.disabled).toBe(true);
    expect(option(wrapper, 'ask_customer').element.disabled).toBe(true);
    expect(option(wrapper, 'escalate').element.disabled).toBe(false);
    expect(option(wrapper, 'close').element.disabled).toBe(false);
    wrapper.unmount();
  });

  it('shows why the answer did not arrive and tries again', async () => {
    const wrapper = await show({
      status: 'open',
      attention: 'not_sent',
      can_retry: true,
      events: [
        event({
          delivery_status: 'not_sent',
          delivery_reason: 'messaging_window_closed',
          delivery_message: 'The 24 hours are over.',
        }),
      ],
    });
    expect(wrapper.get('[data-testid="case-notice"]').text()).toContain(
      'The 24 hours are over.'
    );

    SupportCasesAPI.retryReply.mockResolvedValue({
      data: caseItem({ waiting_on: 'delivery' }),
    });
    await wrapper.get('[data-testid="case-retry"]').trigger('click');
    await flushPromises();

    expect(SupportCasesAPI.retryReply).toHaveBeenCalledWith('23');
    expect(wrapper.find('[data-testid="case-retry"]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('shows the new request the customer made while the case was open', async () => {
    const wrapper = await show({
      status: 'open',
      attention: 'customer_added',
      events: [
        event({
          kind: 'customer_added',
          content: 'Also the shipping to Recife',
          user_name: null,
        }),
      ],
    });
    const notice = wrapper.get('[data-testid="case-notice"]').text();

    expect(notice).toContain('The customer asked for something new');
    expect(notice).toContain('Also the shipping to Recife');
    expect(notice).not.toContain('The customer answered');
    wrapper.unmount();
  });

  it('waits for the customer until the team gives up', async () => {
    const wrapper = await show({
      waiting_on: 'customer',
      events: [event({ kind: 'ask_customer', delivery_status: 'sent' })],
    });
    expect(wrapper.find('form').exists()).toBe(false);

    SupportCasesAPI.stopWaiting.mockResolvedValue({ data: caseItem() });
    await wrapper.get('[data-testid="case-stop-waiting"]').trigger('click');
    await flushPromises();
    expect(wrapper.find('form').exists()).toBe(true);
    wrapper.unmount();
  });

  it('follows the case live without losing what the person typed', async () => {
    const wrapper = await show();
    await option(wrapper, 'close').setValue();
    await wrapper.get('textarea').setValue('Duplicate');

    emitter.emit(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, {
      support_case: { id: 99 },
    });
    await flushPromises();
    expect(SupportCasesAPI.show).toHaveBeenCalledTimes(1);

    emitter.emit(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, {
      support_case: { id: 23 },
    });
    await flushPromises();
    expect(SupportCasesAPI.show).toHaveBeenCalledTimes(2);
    expect(wrapper.get('textarea').element.value).toBe('Duplicate');
    wrapper.unmount();
  });
});

describe('Pilot case details', () => {
  it('labels the pilot reply and shows the recorded answer after resolving', async () => {
    const item = {
      id: 23,
      title: 'Check delivery',
      details: 'Confirm the shipping status',
      conversation_id: 54,
      pilot_origin: true,
    };
    SupportCasesAPI.show.mockResolvedValue({ data: item });
    SupportCasesAPI.resolve.mockResolvedValue({
      data: {
        ...item,
        resolved_at: '2026-12-15T15:00:00Z',
        resolution: 'We confirmed your delivery.',
      },
    });
    const wrapper = mount(SupportCaseDetails, {
      global: { stubs: { RouterLink: RouterLinkStub } },
    });
    await flushPromises();

    expect(wrapper.text()).toContain('Resolve and reply to the test contact');
    await wrapper.get('textarea').setValue('We confirmed your delivery.');
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(SupportCasesAPI.resolve).toHaveBeenCalledWith(
      '23',
      'We confirmed your delivery.'
    );
    expect(wrapper.text()).toContain('We confirmed your delivery.');
    expect(wrapper.find('form').exists()).toBe(false);
    wrapper.unmount();
  });
});
