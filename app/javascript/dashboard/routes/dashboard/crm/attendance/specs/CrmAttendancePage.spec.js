import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import CrmAttendanceAPI from 'dashboard/api/crmAttendance';
import CrmAttendancePage from '../CrmAttendancePage.vue';
import CrmTransferDialog from '../CrmTransferDialog.vue';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  push: vi.fn(),
  isAdmin: { value: false },
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', () => ({ useRouter: () => ({ push: mocks.push }) }));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: mocks.isAdmin }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmAttendance', () => ({
  default: {
    list: vi.fn(),
    take: vi.fn(),
    targets: vi.fn(),
    transfer: vi.fn(),
  },
}));

vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<main><h1>{{ title }}</h1><slot name="tabs" /><slot /></main>',
  },
}));
vi.mock('dashboard/components-next/tabbar/TabBar.vue', () => ({
  default: {
    props: ['tabs', 'initialActiveTab'],
    emits: ['tabChanged'],
    template:
      '<nav><button v-for="tab in tabs" :key="tab.key" :data-testid="\'tab-\' + tab.key" @click="$emit(\'tabChanged\', tab)">{{ tab.label }} {{ tab.count }}</button></nav>',
  },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title', 'description', 'disableConfirmButton', 'isLoading'],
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
      '<section v-if="shown" data-testid="dialog"><h2>{{ title }}</h2><slot /><button data-testid="dialog-confirm" :disabled="disableConfirmButton" @click="$emit(\'confirm\')">ok</button></section>',
  },
}));

const row = (overrides = {}) => ({
  id: 42,
  status: 'open',
  contact_name: 'Maria',
  inbox_id: 1,
  inbox_name: 'Site',
  assignee_id: null,
  assignee_name: null,
  team_name: null,
  waiting_since: '2026-12-17T10:00:00Z',
  last_activity_at: '2026-12-17T10:05:00Z',
  preview: 'Quero um orçamento',
  ai_paused_reason: null,
  contact_owner_id: null,
  contact_owner_name: null,
  contact_owned_by_me: false,
  ...overrides,
});

const listResponse = (
  payload,
  counts = { queue: 1, automatic: 2, mine: 3 }
) => ({
  data: { meta: { counts, per_page: 25, page: 1 }, payload },
});

const mounted = [];

const mountPage = async () => {
  const wrapper = mount(CrmAttendancePage, {
    attachTo: document.body,
    global: { stubs: { RouterLink: RouterLinkStub, Spinner: true } },
  });
  mounted.push(wrapper);
  await flushPromises();
  return wrapper;
};

beforeEach(() => {
  vi.clearAllMocks();
  mocks.isAdmin.value = false;
  CrmAttendanceAPI.list.mockResolvedValue(listResponse([row()]));
});

afterEach(() => {
  mounted.splice(0).forEach(wrapper => wrapper.unmount());
  vi.useRealTimers();
});

describe('CrmAttendancePage', () => {
  it('caps a long tab count so the tabs fit a narrow screen', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([row()], { queue: 1, automatic: 0, mine: 128 })
    );
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="tab-mine"]').text()).toContain('99+');
  });

  it('opens on the queue with the counts of each tab', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([row({ ai_paused_reason: 'customer_asked' })])
    );
    const wrapper = await mountPage();

    expect(CrmAttendanceAPI.list).toHaveBeenCalledWith({
      tab: 'queue',
      page: 1,
    });
    expect(wrapper.find('[data-testid="tab-queue"]').text()).toContain('1');
    expect(wrapper.find('[data-testid="tab-mine"]').text()).toContain('3');
    expect(
      wrapper.find('[data-testid="attendance-conversation"]').text()
    ).toContain('#42 · Maria');
    expect(wrapper.find('[data-testid="attendance-preview"]').text()).toBe(
      'Quero um orçamento'
    );
    expect(
      wrapper.find('[data-testid="attendance-ai-passed"]').classes()
    ).toContain('text-n-amber-11');
    expect(wrapper.find('[data-testid="attendance-take"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="attendance-transfer"]').exists()).toBe(
      false
    );
  });

  it('shows the seller who owns the contact, or that it is mine', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        row(),
        row({ id: 43, contact_owner_id: 7, contact_owner_name: 'Ana' }),
        row({
          id: 44,
          contact_owner_id: 8,
          contact_owner_name: 'Eu',
          contact_owned_by_me: true,
        }),
      ])
    );
    const wrapper = await mountPage();

    const owners = wrapper.findAll('[data-testid="attendance-owner"]');
    expect(owners).toHaveLength(2);
    expect(owners[0].text()).toBe('CRM_ATTENDANCE.OWNER');
    expect(owners[1].text()).toBe('CRM_ATTENDANCE.YOUR_CONTACT');
  });

  it('takes a conversation and opens it', async () => {
    CrmAttendanceAPI.take.mockResolvedValue({});
    const wrapper = await mountPage();

    await wrapper.find('[data-testid="attendance-take"]').trigger('click');
    await flushPromises();

    expect(CrmAttendanceAPI.take).toHaveBeenCalledWith(42);
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'inbox_conversation',
      params: { conversation_id: 42 },
    });
  });

  it('refreshes the list when someone else took it first', async () => {
    CrmAttendanceAPI.take.mockRejectedValue({
      response: { data: { message: 'Outra pessoa já assumiu esta conversa.' } },
    });
    const wrapper = await mountPage();

    await wrapper.find('[data-testid="attendance-take"]').trigger('click');
    await flushPromises();

    expect(mocks.push).not.toHaveBeenCalled();
    expect(mocks.alert).toHaveBeenCalledWith(
      'Outra pessoa já assumiu esta conversa.'
    );
    expect(CrmAttendanceAPI.list).toHaveBeenCalledTimes(2);
  });

  it('shows Transferir on my conversations and transfers with a note', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([row({ assignee_id: 7 })])
    );
    CrmAttendanceAPI.targets.mockResolvedValue({
      data: {
        agents: [{ id: 8, name: 'Ana' }],
        teams: [{ id: 3, name: 'vendas' }],
      },
    });
    CrmAttendanceAPI.transfer.mockResolvedValue({});
    const wrapper = await mountPage();

    await wrapper.find('[data-testid="tab-mine"]').trigger('click');
    await flushPromises();
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'mine',
      page: 1,
    });
    expect(wrapper.find('[data-testid="attendance-take"]').exists()).toBe(
      false
    );

    await wrapper.find('[data-testid="attendance-transfer"]').trigger('click');
    await flushPromises();
    const select = wrapper.find('[data-testid="transfer-target"]');
    expect(select.element.value).toBe('');
    expect(
      wrapper.find('[data-testid="dialog-confirm"]').attributes('disabled')
    ).toBeDefined();

    await select.setValue('team:3');
    await wrapper
      .find('[data-testid="transfer-note"]')
      .setValue('  Cliente VIP ');
    await wrapper.find('[data-testid="dialog-confirm"]').trigger('click');
    await flushPromises();

    expect(CrmAttendanceAPI.transfer).toHaveBeenCalledWith(42, {
      assigneeId: null,
      teamId: 3,
      note: 'Cliente VIP',
    });
    expect(wrapper.find('[data-testid="dialog"]').exists()).toBe(false);
    expect(CrmAttendanceAPI.list).toHaveBeenCalledTimes(3);
  });

  it('lets administrators transfer from every tab', async () => {
    mocks.isAdmin.value = true;
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="attendance-transfer"]').exists()).toBe(
      true
    );
    expect(wrapper.findComponent(CrmTransferDialog).exists()).toBe(true);
  });

  it('loads more pages and keeps them on the automatic refresh', async () => {
    vi.useFakeTimers();
    const fullPage = Array.from({ length: 25 }, (_, index) =>
      row({ id: index + 1 })
    );
    CrmAttendanceAPI.list
      .mockResolvedValueOnce(listResponse(fullPage))
      .mockResolvedValueOnce(listResponse([row({ id: 99 })]));
    const wrapper = await mountPage();

    await wrapper.find('[data-testid="attendance-load-more"]').trigger('click');
    await flushPromises();

    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'queue',
      page: 2,
    });
    expect(wrapper.findAll('[data-testid="attendance-row"]')).toHaveLength(26);
    expect(wrapper.find('[data-testid="attendance-load-more"]').exists()).toBe(
      false
    );

    vi.advanceTimersByTime(30000);
    await flushPromises();
    expect(CrmAttendanceAPI.list).toHaveBeenCalledTimes(2);
  });

  it('refreshes the first page every 30 seconds and on focus', async () => {
    vi.useFakeTimers();
    await mountPage();

    vi.advanceTimersByTime(30000);
    await flushPromises();
    window.dispatchEvent(new Event('focus'));
    await flushPromises();

    expect(CrmAttendanceAPI.list).toHaveBeenCalledTimes(3);
  });

  it('shows an error with a retry and an empty state per tab', async () => {
    CrmAttendanceAPI.list.mockRejectedValueOnce(new Error('down'));
    const wrapper = await mountPage();

    expect(wrapper.find('[role="alert"]').classes()).toContain(
      'text-n-ruby-11'
    );

    CrmAttendanceAPI.list.mockResolvedValue(listResponse([]));
    // The last button is "Try again" (the tabs come first).
    await wrapper.findAll('button').at(-1).trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-testid="attendance-empty"]').exists()).toBe(
      true
    );
  });
});
