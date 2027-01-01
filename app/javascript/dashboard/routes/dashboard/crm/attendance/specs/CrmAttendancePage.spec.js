import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import CrmAttendanceAPI from 'dashboard/api/crmAttendance';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmConversationAnalysesAPI from 'dashboard/api/crmConversationAnalyses';
import SupportCasesAPI from 'dashboard/api/supportCases';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAttendancePage from '../CrmAttendancePage.vue';
import CrmTransferDialog from '../CrmTransferDialog.vue';
import { requestedWindow } from 'dashboard/composables/useAttendanceWindows';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({
    can: permission => !denied.has(permission),
    checkPermissions: () => !denied.has('conversations'),
  }),
}));
afterEach(() => denied.clear());

// What the person has to decide: nothing unless a test says so, so the page
// opens on the conversations.
const decide = vi.hoisted(() => ({ access: {}, summary: {} }));
vi.mock('../../../needsYou/composables/useDecideAccess', async () => {
  const { computed } = await vi.importActual('vue');
  return { useDecideAccess: () => computed(() => decide.access) };
});
vi.mock('../../../needsYou/components/NeedsYouDecide.vue', () => ({
  default: {
    name: 'NeedsYouDecide',
    template: '<div data-testid="needs-you-decide" />',
  },
}));
afterEach(() => {
  decide.access = {};
  decide.summary = {};
});

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  push: vi.fn(),
  replace: vi.fn(),
  dispatch: vi.fn(),
  route: null,
  isAdmin: null,
  userId: 7,
  settings: { reply_only_assignee: false },
  openReminder: vi.fn(),
  give: vi.fn(),
  askToTake: vi.fn(),
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', async () => {
  const { reactive } = await vi.importActual('vue');
  mocks.route = reactive({ query: {} });
  return {
    useRouter: () => ({ push: mocks.push, replace: mocks.replace }),
    useRoute: () => mocks.route,
  };
});
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return {
    useStore: () => ({ dispatch: mocks.dispatch }),
    useMapGetter: key =>
      computed(() => {
        if (key === 'accounts/getAccount') {
          return () => ({ settings: mocks.settings });
        }
        if (key === 'getCurrentUser') return { id: mocks.userId };
        if (key === 'crmAlerts/getSummary') return decide.summary;
        return mocks.userId;
      }),
  };
});
vi.mock('dashboard/api/crmAiAgents', () => ({
  default: {
    getHandoffs: vi.fn(),
    acknowledgeHandoff: vi.fn(),
    getBudgetAlerts: vi.fn(),
    acknowledgeBudgetAlert: vi.fn(),
  },
}));
vi.mock('dashboard/api/crmConversationAnalyses', () => ({
  default: { settle: vi.fn() },
}));
vi.mock('dashboard/api/supportCases', () => ({
  default: { list: vi.fn(), acknowledge: vi.fn() },
}));
vi.mock(
  'dashboard/components-next/ConversationReminders/ReminderDialog.vue',
  () => ({
    default: {
      name: 'ReminderDialog',
      props: ['conversationId', 'inboxId'],
      template: '<div data-testid="reminder-dialog" />',
      methods: { open: mocks.openReminder },
    },
  })
);
vi.mock('dashboard/composables/useAdmin', async () => {
  const { ref: vueRef } = await vi.importActual('vue');
  mocks.isAdmin = vueRef(false);
  return { useAdmin: () => ({ isAdmin: mocks.isAdmin }) };
});
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    currentAccount: ref({ settings: { new_conversations_pending: true } }),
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
vi.mock('../../alerts/CaseReminderSettings.vue', () => ({
  default: { template: '<div data-testid="case-reminders" />' },
}));
vi.mock('../../alerts/GiveBackGuidanceDialog.vue', () => ({
  default: {
    emits: ['done', 'failed'],
    data: () => ({ target: null }),
    methods: {
      open(target) {
        this.target = target;
      },
    },
    template:
      '<div v-if="target" data-testid="fake-guidance" :data-kind="target.kind" :data-id="target.id" :data-conversation="target.conversationId" :data-question="target.question" :data-summary="target.summary"><button data-testid="fake-guidance-done" @click="$emit(\'done\', target)" /></div>',
  },
}));
vi.mock('../../alerts/GiveBackDirectDialog.vue', () => ({
  default: {
    emits: ['done', 'failed', 'guide'],
    data: () => ({ target: null }),
    methods: {
      give(target) {
        this.target = target;
        return mocks.give(target);
      },
    },
    template:
      '<div v-if="target"><button data-testid="fake-direct-done" @click="$emit(\'done\', target)" /><button data-testid="fake-direct-guide" @click="$emit(\'guide\', target)" /></div>',
  },
}));
vi.mock('../../alerts/TakeOverDialog.vue', () => ({
  default: {
    emits: ['take', 'giveBack'],
    data: () => ({ target: null }),
    methods: {
      open(target) {
        this.target = target;
        mocks.askToTake(target);
      },
    },
    template:
      '<div v-if="target"><button data-testid="fake-take" @click="$emit(\'take\')" /><button data-testid="fake-take-give-back" @click="$emit(\'giveBack\')" /></div>',
  },
}));

vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<main><h1>{{ title }}</h1><slot name="actions" /><slot name="tabs" /><slot /></main>',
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

const handoff = (overrides = {}) => ({
  id: 11,
  reason: 'customer_asked',
  status: 'open',
  summary: 'Quer falar com vendas',
  pending_question: 'Tem o tamanho G?',
  agent_name: 'Luna',
  acknowledged_by_name: null,
  acknowledged_at: null,
  created_at: '2026-12-17T10:00:00Z',
  ...overrides,
});

const supportCase = (overrides = {}) => ({
  id: 7,
  title: 'Trocar o tamanho do pedido',
  details: 'Pediu M, quer G',
  status: 'open',
  waiting_on: null,
  attention: null,
  pending_question: 'Dá para trocar o tamanho?',
  pilot_origin: false,
  agent_name: 'Luna',
  acknowledged_by_name: null,
  acknowledged_at: null,
  created_at: '2026-12-17T11:00:00Z',
  ...overrides,
});

const budgetRow = (overrides = {}) => ({
  id: 3,
  status: 'open',
  percent: 80,
  month: '2026-12-01',
  budget_cents: 2500,
  spent_cents: 2000.5,
  acknowledged_by_name: null,
  acknowledged_at: null,
  created_at: '2026-12-17T12:00:00Z',
  ...overrides,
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

const openDetails = card =>
  card.get('[data-testid="attendance-details-toggle"]').trigger('click');

beforeEach(() => {
  vi.clearAllMocks();
  mocks.isAdmin.value = false;
  mocks.route.query = {};
  mocks.replace.mockImplementation(({ query }) => {
    mocks.route.query = query;
  });
  CrmAttendanceAPI.list.mockResolvedValue(listResponse([row()]));
  CrmAiAgentsAPI.getBudgetAlerts.mockResolvedValue({ data: { payload: [] } });
});

afterEach(() => {
  // Unmounting removes the bus listeners, so tests do not leak into others.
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

  it('marks the card of a contact with the AI blocked', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([row({ contact_ai_blocked: true }), row({ id: 43 })])
    );
    const wrapper = await mountPage();

    const badges = wrapper.findAll('[data-testid="attendance-ai-blocked"]');
    expect(badges).toHaveLength(1);
    expect(badges[0].text()).toBe('CRM_ATTENDANCE.CARD.AI_BLOCKED');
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
    ).toMatch(/^Maria\s+#42$/);
    expect(wrapper.find('[data-testid="attendance-main"]').text()).toBe(
      'Quero um orçamento'
    );
    expect(wrapper.find('[data-testid="attendance-ai-passed"]').exists()).toBe(
      false
    );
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
    const [plain, ...owned] = wrapper.findAll('[data-testid="attendance-row"]');

    // Nothing else to show about the first one.
    expect(
      plain.find('[data-testid="attendance-details-toggle"]').exists()
    ).toBe(false);
    await Promise.all(owned.map(openDetails));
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

    expect(CrmAttendanceAPI.take).toHaveBeenCalledWith(42, {
      takeOver: false,
    });
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'inbox_conversation',
      params: { conversation_id: 42 },
    });
  });

  describe('when only the assignee answers', () => {
    beforeEach(() => {
      mocks.settings = {};
      requestedWindow.value = null;
      CrmAttendanceAPI.take.mockResolvedValue({});
    });
    afterEach(() => {
      mocks.settings = { reply_only_assignee: false };
    });
    const takeIn = wrapper => wrapper.find('[data-testid="attendance-take"]');

    it('takes it only after the window is confirmed', async () => {
      const wrapper = await mountPage();
      await takeIn(wrapper).trigger('click');
      await flushPromises();
      expect(CrmAttendanceAPI.take).not.toHaveBeenCalled();

      await requestedWindow.value.run();
      expect(CrmAttendanceAPI.take).toHaveBeenCalledWith(42, {
        takeOver: false,
      });
      expect(mocks.push).toHaveBeenCalled();
    });

    it('lets an administrator take over from a colleague', async () => {
      mocks.route.query = { tab: 'team' };
      CrmAttendanceAPI.list.mockResolvedValue(
        listResponse([row({ assignee_id: 8, assignee_name: 'Ana' })])
      );
      const agentPage = await mountPage();
      expect(takeIn(agentPage).exists()).toBe(false);

      mocks.isAdmin.value = true;
      const wrapper = await mountPage();
      await takeIn(wrapper).trigger('click');
      await flushPromises();
      await requestedWindow.value.run();
      expect(CrmAttendanceAPI.take).toHaveBeenCalledWith(42, {
        takeOver: true,
      });
    });

    it('says what I lose before a transfer', async () => {
      mocks.route.query = { tab: 'mine' };
      CrmAttendanceAPI.list.mockResolvedValue(
        listResponse([row({ assignee_id: 7 })])
      );
      CrmAttendanceAPI.targets.mockResolvedValue({
        data: { agents: [], teams: [{ id: 3, name: 'vendas' }] },
      });
      const wrapper = await mountPage();
      await wrapper
        .find('[data-testid="attendance-transfer"]')
        .trigger('click');
      await flushPromises();
      await wrapper.find('[data-testid="transfer-target"]').setValue('team:3');

      const points = wrapper.get('[data-testid="attendance-points"]').text();
      expect(points).toContain('TRANSFER.YOU_STOP');
      expect(points).toContain('TRANSFER.YOU_LOSE_CSAT');
      expect(points).toContain('TRANSFER.TEAM_QUEUE');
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

  describe('Espera (what was the tab Atrasadas)', () => {
    const hoursAgo = hours =>
      new Date(Date.now() - hours * 3600000).toISOString();
    const lateRow = (overrides = {}) =>
      row({
        id: 51,
        contact_name: 'Bruno',
        inbox_id: 2,
        waiting_since: hoursAgo(30),
        ...overrides,
      });
    const lateSelect = wrapper =>
      wrapper.get('[data-testid="attendance-late-filter"]');
    // Like the server: each tab has its own, and the counts are of the filter.
    const answerByTab = (rows, counts) =>
      CrmAttendanceAPI.list.mockImplementation(({ tab }) =>
        Promise.resolve(listResponse(rows[tab] || [], counts))
      );

    it('keeps only who waits long, in every tab, through the address', async () => {
      const wrapper = await mountPage();
      expect(
        lateSelect(wrapper)
          .findAll('option')
          .map(option => option.element.value)
      ).toEqual(['', '4', '24', '48']);
      expect(wrapper.find('[data-testid="attendance-remind"]').exists()).toBe(
        false
      );

      await lateSelect(wrapper).setValue('4');
      await flushPromises();
      expect(mocks.route.query).toEqual({ late: 4 });
      expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
        tab: 'queue',
        page: 1,
        late: 4,
      });

      await wrapper.get('[data-testid="tab-mine"]').trigger('click');
      await flushPromises();
      expect(mocks.route.query).toEqual({ tab: 'mine', late: 4 });
      expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
        tab: 'mine',
        page: 1,
        late: 4,
      });

      await lateSelect(wrapper).setValue('');
      await flushPromises();
      expect(mocks.route.query).toEqual({ tab: 'mine' });
      expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
        tab: 'mine',
        page: 1,
      });
    });

    it('opens an old link to Atrasadas on the first tab that has any, with 24 h', async () => {
      mocks.route.query = { tab: 'late' };
      answerByTab(
        { team: [lateRow({ assignee_id: 9, assignee_name: 'Ana' })] },
        { queue: 0, guidance: 0, automatic: 0, mine: 0, shared: 0, team: 1 }
      );
      const wrapper = await mountPage();

      expect(CrmAttendanceAPI.list.mock.calls[0][0]).toEqual({
        tab: 'queue',
        page: 1,
        late: 24,
      });
      expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith(
        expect.objectContaining({ tab: 'team', late: 24 })
      );
      expect(mocks.route.query).toEqual({ tab: 'team', late: 24 });
      expect(wrapper.findAll('[data-testid="attendance-row"]')).toHaveLength(1);
      expect(lateSelect(wrapper).element.value).toBe('24');
    });

    it('stays on the Fila when the old link finds nobody waiting', async () => {
      mocks.route.query = { tab: 'late' };
      answerByTab({}, { queue: 0, automatic: 0, mine: 0, pending: 5 });
      const wrapper = await mountPage();

      expect(CrmAttendanceAPI.list).toHaveBeenCalledTimes(1);
      expect(mocks.route.query).toEqual({ tab: 'queue', late: 24 });
      const empty = wrapper.get('[data-testid="attendance-empty"]').text();
      expect(empty).toContain('CRM_ATTENDANCE.EMPTY.LATE');
      expect(empty).toContain('CRM_ATTENDANCE.LATE.EMPTY_HINT');
    });

    it('opens a wait of the address, and ignores one it does not have', async () => {
      mocks.route.query = { tab: 'team', late: '48' };
      await mountPage();
      expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith(
        expect.objectContaining({ tab: 'team', late: 48 })
      );

      mocks.route.query = { late: '7' };
      await mountPage();
      expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
        tab: 'queue',
        page: 1,
      });
    });

    it('offers Lembrar and says how long each one waits', async () => {
      mocks.route.query = { late: '24' };
      CrmAttendanceAPI.list.mockResolvedValue(
        listResponse([
          lateRow(),
          lateRow({ id: 53, waiting_since: hoursAgo(50) }),
        ])
      );
      const wrapper = await mountPage();

      const waits = wrapper.findAll('[data-testid="attendance-late-wait"]');
      expect(waits[0].text()).toContain('CRM_ATTENDANCE.LATE.HOURS');
      expect(waits[1].text()).toContain('CRM_ATTENDANCE.LATE.DAYS');

      await wrapper.get('[data-testid="attendance-remind"]').trigger('click');
      await flushPromises();
      expect(mocks.openReminder).toHaveBeenCalled();
      expect(wrapper.findComponent({ name: 'ReminderDialog' }).props()).toEqual(
        { conversationId: 51, inboxId: 2 }
      );
    });

    it('is not in Pendências, nor in a link to one conversation', async () => {
      mocks.route.query = { tab: 'pending', late: '24' };
      const pending = await mountPage();
      expect(
        pending.find('[data-testid="attendance-late-filter"]').exists()
      ).toBe(false);
      expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
        tab: 'pending',
        page: 1,
      });

      mocks.route.query = { conversation: '42', late: '24' };
      const one = await mountPage();
      expect(one.find('[data-testid="attendance-late-filter"]').exists()).toBe(
        false
      );
      expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith(
        expect.not.objectContaining({ late: expect.anything() })
      );
    });
  });
});

describe('Atendimento with the AI alerts merged in', () => {
  const alertCard = (overrides = {}) =>
    row({
      ai_paused_reason: 'customer_asked',
      handoff: handoff(),
      cases: [supportCase(), supportCase({ id: 8, title: 'Nota fiscal' })],
      ...overrides,
    });

  const actionIds = card =>
    card
      .findAll('[data-testid="attendance-actions"] button')
      .map(button => button.attributes('data-testid'));

  it('shows the conversation once, closed: who, one text and where', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(listResponse([alertCard()]));
    const wrapper = await mountPage();

    const cards = wrapper.findAll('[data-testid="attendance-row"]');
    expect(cards).toHaveLength(1);
    const card = cards[0];
    expect(card.attributes('data-alert')).toBe('true');
    expect(card.find('[data-testid="attendance-type-handoff"]').exists()).toBe(
      true
    );
    // Open cases are the AI asking for help: they stand out.
    expect(card.get('[data-testid="attendance-type-case"]').text()).toBe(
      'CRM_ATTENDANCE.CARD.AI_OPENED_CASES'
    );
    expect(card.get('[data-testid="attendance-main"]').text()).toBe(
      'Tem o tamanho G?'
    );

    const toggle = card.get('[data-testid="attendance-details-toggle"]');
    expect(toggle.attributes('aria-expanded')).toBe('false');
    expect(card.find('[data-testid="attendance-details"]').exists()).toBe(
      false
    );
    ['Quero um orçamento', 'Quer falar com vendas', 'Nota fiscal'].forEach(
      text => expect(card.text()).not.toContain(text)
    );
    // Nobody assigned is what one expects of the Fila.
    expect(card.text()).not.toContain('UNASSIGNED');
  });

  it('does not say the team has a conversation whose person left it', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        alertCard({
          cases: [],
          ai_paused_reason: 'manual',
          handoff: handoff({
            reason: 'manual',
            status: 'acknowledged',
            acknowledged_by_name: null,
          }),
        }),
      ])
    );
    const card = (await mountPage()).get('[data-testid="attendance-row"]');
    expect(card.find('[data-testid="attendance-type-handoff"]').exists()).toBe(
      false
    );
  });

  it('says the AI passed it on only when it did', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        alertCard({ cases: [] }),
        alertCard({
          id: 43,
          cases: [],
          ai_paused_reason: 'manual',
          handoff: handoff({
            reason: 'manual',
            status: 'acknowledged',
            acknowledged_by_name: 'Ana',
          }),
        }),
      ])
    );
    const wrapper = await mountPage();
    const cards = wrapper.findAll('[data-testid="attendance-row"]');
    const badge = card =>
      card
        .findAll('[data-testid="attendance-type-handoff"]')
        .map(i => i.text());
    expect(badge(cards[0])).toEqual([
      'CRM_ATTENDANCE.CARD.AI_ASKED_HELP_REASON',
    ]);
    expect(cards[0].attributes('data-help')).toBe('true');
    expect(cards[1].attributes('data-help')).toBe('false');
    expect(badge(cards[1])).toEqual(['CRM_ATTENDANCE.CARD.WITH_TEAM']);

    await openDetails(cards[0]);
    await openDetails(cards[1]);
    const passed = card =>
      card.get('[data-testid="attendance-ai-passed"]').text();
    expect(passed(cards[0])).toContain('CRM_ATTENDANCE.AI_PASSED');
    expect(passed(cards[1])).toBe('CRM_AI_AGENTS.REASONS.MANUAL');
  });

  it('keeps everything else under Ver detalhes', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([alertCard({ contact_owner_name: 'Ana' })])
    );
    const wrapper = await mountPage();
    const card = wrapper.get('[data-testid="attendance-row"]');
    const toggle = card.get('[data-testid="attendance-details-toggle"]');

    await toggle.trigger('click');
    expect(toggle.attributes('aria-expanded')).toBe('true');
    expect(toggle.attributes('aria-controls')).toBe(
      card.get('[data-testid="attendance-details"]').attributes('id')
    );
    const text = id => card.get(`[data-testid="attendance-${id}"]`).text();
    expect(text('ai-passed')).toContain('Luna');
    expect(text('handoff-status')).toBe('CRM_ALERTS.UNASSIGNED');
    expect(text('preview')).toBe('Quero um orçamento');
    expect(text('handoff-summary')).toBe('Quer falar com vendas');
    expect(text('owner')).toBe('CRM_ATTENDANCE.OWNER');
    expect(
      card
        .findAll('[data-testid="attendance-question"]')
        .map(item => item.text())
    ).toEqual(['Dá para trocar o tamanho?', 'Dá para trocar o tamanho?']);
    expect(card.findAll('[data-testid="attendance-case-status"]')).toHaveLength(
      2
    );
    const titles = card
      .findAllComponents(RouterLinkStub)
      .filter(
        link => link.attributes('data-testid') === 'attendance-case-title'
      );
    expect(titles.map(link => link.props('to'))).toEqual([
      { name: 'crm_attendance_case', params: { caseId: 7 } },
      { name: 'crm_attendance_case', params: { caseId: 8 } },
    ]);

    await toggle.trigger('click');
    expect(card.find('[data-testid="attendance-details"]').exists()).toBe(
      false
    );
  });

  it('shows one text only: the question, else the case, else the last message', async () => {
    const noQuestion = supportCase({ pending_question: null });
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        alertCard(),
        alertCard({ id: 43, handoff: handoff({ pending_question: null }) }),
        alertCard({ id: 44, handoff: null, cases: [noQuestion] }),
        alertCard({
          id: 45,
          handoff: handoff({ pending_question: null }),
          cases: [],
        }),
        row({ id: 46, preview: null }),
      ])
    );
    const wrapper = await mountPage();
    const cards = wrapper.findAll('[data-testid="attendance-row"]');

    expect(
      cards.map(card => {
        const main = card.find('[data-testid="attendance-main"]');
        return main.exists() ? [main.attributes('data-kind'), main.text()] : [];
      })
    ).toEqual([
      ['question', 'Tem o tamanho G?'],
      ['question', 'Dá para trocar o tamanho?'],
      ['case', 'Trocar o tamanho do pedido'],
      ['preview', 'Quero um orçamento'],
      [],
    ]);

    // The question of the first case is already the text of the card.
    await openDetails(cards[1]);
    expect(
      cards[1].findAll('[data-testid="attendance-question"]')
    ).toHaveLength(1);
    // So is the last message, on a card without a question or a case.
    await openDetails(cards[3]);
    expect(cards[3].find('[data-testid="attendance-preview"]').exists()).toBe(
      false
    );
  });

  it('offers giving it back before Assumir while the AI has a doubt', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(listResponse([alertCard()]));
    const wrapper = await mountPage();
    const card = wrapper.get('[data-testid="attendance-row"]');

    expect(actionIds(card)).toEqual(['attendance-guide', 'attendance-take']);
    expect(card.get('[data-testid="attendance-guide"]').text()).toBe(
      'CRM_AI_AGENTS.GIVE_BACK.OPEN'
    );
    expect(
      card.get('[data-testid="attendance-take"]').attributes('data-kind')
    ).toBe('handoff');
    expect(
      card.get('[data-testid="attendance-guide"]').attributes('data-kind')
    ).toBe('handoff');
    expect(card.text()).not.toContain('CRM_ALERTS.GIVE_BACK');
  });

  it('does not offer to give back what a person opened for good', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([alertCard({ handoff: handoff({ can_give_back: false }) })])
    );
    const wrapper = await mountPage();
    const card = wrapper.get('[data-testid="attendance-row"]');

    expect(card.find('[data-testid="attendance-guide"]').exists()).toBe(false);
    expect(card.text()).not.toContain('CRM_ALERTS.GIVE_BACK');
    // What the AI could not answer no longer matters to who has it.
    expect(card.text()).not.toContain(handoff().pending_question);
  });

  it('does not show what the AI could not answer once a person took it', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        alertCard({ handoff: handoff({ status: 'acknowledged' }) }),
        alertCard({ handoff: handoff() }),
      ])
    );
    const wrapper = await mountPage();
    const [taken, waiting] = wrapper.findAll('[data-testid="attendance-row"]');

    expect(taken.text()).not.toContain('Tem o tamanho G?');
    expect(waiting.text()).toContain('Tem o tamanho G?');
  });

  it('shows the title of the case, not its question, once a person has it', async () => {
    const person = { assignee_id: 9, assignee_name: 'Ana' };
    const taken = supportCase({ status: 'acknowledged' });
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        alertCard({
          ...person,
          handoff: handoff({ status: 'acknowledged' }),
          cases: [supportCase()],
        }),
        alertCard({ ...person, handoff: null, cases: [taken] }),
        alertCard({ handoff: null, cases: [supportCase()] }),
      ])
    );
    const wrapper = await mountPage();
    const cards = wrapper.findAll('[data-testid="attendance-row"]');
    await Promise.all(
      cards.map(card =>
        card.find('[data-testid="attendance-details-toggle"]').trigger('click')
      )
    );

    cards.slice(0, 2).forEach(card => {
      const main = card.find('[data-testid="attendance-main"]');
      expect(main.attributes('data-kind')).toBe('case');
      expect(main.text()).toBe(supportCase().title);
      expect(card.text()).not.toContain(supportCase().pending_question);
    });
    expect(cards[2].find('[data-testid="attendance-main"]').text()).toBe(
      supportCase().pending_question
    );
  });

  it('only offers Assumir to a role that cannot pass conversations on', async () => {
    denied.add('conversation_assign');
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([alertCard({ assignee_id: 7 })])
    );
    const wrapper = await mountPage();
    const card = wrapper.get('[data-testid="attendance-row"]');

    expect(actionIds(card)).toEqual(['attendance-take']);
    expect(card.text()).not.toContain('CRM_ATTENDANCE.TRANSFER');
  });

  it('does not offer to answer a case to a role that only reads', async () => {
    denied.add('conversation_reply');
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([alertCard({ handoff: null })])
    );
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="attendance-guide"]').exists()).toBe(
      false
    );
  });

  it('gives it back at once when the AI has no doubt, with the guidance in the "…" menu', async () => {
    let finish;
    mocks.give.mockReturnValue(
      new Promise(resolve => {
        finish = resolve;
      })
    );
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        alertCard({
          cases: [],
          handoff: handoff({ pending_question: '', needs_guidance: false }),
        }),
      ])
    );
    const wrapper = await mountPage();
    const card = wrapper.get('[data-testid="attendance-row"]');
    expect(actionIds(card)).toEqual([
      'attendance-give-back',
      'attendance-take',
      'attendance-more',
    ]);

    const direct = card.get('[data-testid="attendance-give-back"]');
    await direct.trigger('click');
    expect(mocks.give).toHaveBeenCalledWith({
      kind: 'handoff',
      id: 11,
      conversationId: 42,
      question: '',
      summary: 'Quer falar com vendas',
    });
    expect(direct.attributes('disabled')).toBeDefined();
    finish();
    await flushPromises();
    expect(direct.attributes('disabled')).toBeUndefined();
    await wrapper.get('[data-testid="fake-direct-done"]').trigger('click');
    await flushPromises();
    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(CrmAttendanceAPI.list).toHaveBeenCalledTimes(2);

    await card.get('[data-testid="attendance-more"]').trigger('click');
    const guide = card.get(
      '[data-testid="attendance-menu"] [data-testid="attendance-guide"]'
    );
    expect(guide.text()).toBe('CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT');
    await guide.trigger('click');
    expect(card.find('[data-testid="attendance-menu"]').exists()).toBe(false);
    expect(
      wrapper.get('[data-testid="fake-guidance"]').attributes()
    ).toMatchObject({ 'data-kind': 'handoff', 'data-id': '11' });
  });

  it('opens the guidance when the person chooses it over giving back at once', async () => {
    mocks.give.mockResolvedValue();
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([alertCard({ handoff: handoff({ needs_guidance: false }) })])
    );
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="attendance-give-back"]').trigger('click');
    await flushPromises();
    await wrapper.get('[data-testid="fake-direct-guide"]').trigger('click');
    expect(
      wrapper.get('[data-testid="fake-guidance"]').attributes('data-id')
    ).toBe('11');
  });

  it('takes the handoff once confirmed and opens the conversation', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([alertCard({ status: 'pending' })])
    );
    CrmAiAgentsAPI.acknowledgeHandoff.mockResolvedValue({});
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="attendance-take"]').trigger('click');
    await flushPromises();
    expect(CrmAiAgentsAPI.acknowledgeHandoff).not.toHaveBeenCalled();
    expect(mocks.askToTake).toHaveBeenCalledWith({
      kind: 'handoff',
      id: 11,
      conversationId: 42,
      question: 'Tem o tamanho G?',
      summary: 'Quer falar com vendas',
      needsGuidance: true,
      untilResolved: true,
      takesCase: false,
    });
    await wrapper.get('[data-testid="fake-take"]').trigger('click');
    await flushPromises();

    expect(CrmAiAgentsAPI.acknowledgeHandoff).toHaveBeenCalledWith(11);
    expect(CrmAttendanceAPI.take).not.toHaveBeenCalled();
    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(mocks.alert).toHaveBeenCalledWith('CRM_ALERTS.ATTENDED');
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'inbox_conversation',
      params: { conversation_id: 42 },
    });
  });

  it('takes the open case when there is no handoff, and opens the case', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([alertCard({ handoff: null, ai_paused_reason: null })])
    );
    SupportCasesAPI.acknowledge.mockResolvedValue({});
    const wrapper = await mountPage();
    const card = wrapper.get('[data-testid="attendance-row"]');

    expect(
      card.get('[data-testid="attendance-guide"]').attributes('data-kind')
    ).toBe('case');
    await card.get('[data-testid="attendance-take"]').trigger('click');
    expect(mocks.askToTake).toHaveBeenCalledWith(
      expect.objectContaining({ kind: 'case', takesCase: true })
    );
    await wrapper.get('[data-testid="fake-take"]').trigger('click');
    await flushPromises();

    expect(SupportCasesAPI.acknowledge).toHaveBeenCalledWith(7);
    expect(mocks.alert).toHaveBeenCalledWith('CRM_ALERTS.CASE_TAKEN');
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'crm_attendance_case',
      params: { caseId: 7 },
    });
  });

  it('gives it back from the confirmation of Assumir', async () => {
    mocks.give.mockResolvedValue();
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        alertCard(),
        alertCard({ id: 43, handoff: handoff({ needs_guidance: false }) }),
      ])
    );
    const wrapper = await mountPage();
    const takes = wrapper.findAll('[data-testid="attendance-take"]');

    await takes[0].trigger('click');
    await wrapper.get('[data-testid="fake-take-give-back"]').trigger('click');
    expect(wrapper.find('[data-testid="fake-guidance"]').exists()).toBe(true);
    expect(mocks.give).not.toHaveBeenCalled();

    await takes[1].trigger('click');
    await wrapper.get('[data-testid="fake-take-give-back"]').trigger('click');
    await flushPromises();
    expect(mocks.give).toHaveBeenCalledWith(
      expect.objectContaining({ id: 11, conversationId: 43 })
    );
    expect(CrmAiAgentsAPI.acknowledgeHandoff).not.toHaveBeenCalled();
  });

  it('warns and refreshes when the alert was taken meanwhile', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(listResponse([alertCard()]));
    CrmAiAgentsAPI.acknowledgeHandoff.mockRejectedValue({
      response: { data: { message: 'Já foi assumido.' } },
    });
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="attendance-take"]').trigger('click');
    await wrapper.get('[data-testid="fake-take"]').trigger('click');
    await flushPromises();

    expect(mocks.push).not.toHaveBeenCalled();
    expect(mocks.alert).toHaveBeenCalledWith('Já foi assumido.');
    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(CrmAttendanceAPI.list).toHaveBeenCalledTimes(2);
  });

  it('opens the guidance with what the AI could not answer, and refreshes when done', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(listResponse([alertCard()]));
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="attendance-guide"]').trigger('click');
    const dialog = wrapper.get('[data-testid="fake-guidance"]');
    expect(dialog.attributes()).toMatchObject({
      'data-kind': 'handoff',
      'data-id': '11',
      'data-conversation': '42',
      'data-question': 'Tem o tamanho G?',
      'data-summary': 'Quer falar com vendas',
    });

    await dialog.get('[data-testid="fake-guidance-done"]').trigger('click');
    await flushPromises();
    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(CrmAttendanceAPI.list).toHaveBeenCalledTimes(2);
  });

  it('answers a case with its details, and skips cases that cannot take an answer now', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        alertCard({
          handoff: null,
          cases: [
            supportCase({ waiting_on: 'customer' }),
            supportCase({ id: 8, status: 'acknowledged' }),
          ],
        }),
        alertCard({
          id: 43,
          handoff: null,
          cases: [supportCase({ id: 9, pilot_origin: true })],
        }),
      ])
    );
    const wrapper = await mountPage();
    const [first, second] = wrapper.findAll('[data-testid="attendance-row"]');

    expect(second.find('[data-testid="attendance-guide"]').exists()).toBe(
      false
    );
    await first.get('[data-testid="attendance-guide"]').trigger('click');
    expect(
      wrapper.get('[data-testid="fake-guidance"]').attributes()
    ).toMatchObject({
      'data-kind': 'case',
      'data-id': '8',
      'data-summary': 'Pediu M, quer G',
    });
  });

  it('puts Transferir in the "…" menu when the card has two actions', async () => {
    mocks.isAdmin.value = true;
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([alertCard(), row({ id: 43 })])
    );
    CrmAttendanceAPI.targets.mockResolvedValue({
      data: { agents: [{ id: 8, name: 'Ana' }], teams: [] },
    });
    const wrapper = await mountPage();
    const [merged, plain] = wrapper.findAll('[data-testid="attendance-row"]');

    expect(plain.find('[data-testid="attendance-transfer"]').exists()).toBe(
      true
    );
    expect(plain.find('[data-testid="attendance-more"]').exists()).toBe(false);
    expect(merged.find('[data-testid="attendance-transfer"]').exists()).toBe(
      false
    );
    const more = merged.get('[data-testid="attendance-more"]');
    expect(more.attributes('aria-label')).toBe('CRM_ATTENDANCE.MORE');
    expect(more.attributes('aria-expanded')).toBe('false');

    await more.trigger('click');
    expect(more.attributes('aria-expanded')).toBe('true');
    await merged
      .get(
        '[data-testid="attendance-menu"] [data-testid="attendance-transfer"]'
      )
      .trigger('click');
    await flushPromises();

    expect(CrmAttendanceAPI.targets).toHaveBeenCalledWith(42);
    expect(merged.find('[data-testid="attendance-menu"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="dialog"]').exists()).toBe(true);
  });

  it('closes the "…" menu with Esc and with a click outside', async () => {
    mocks.isAdmin.value = true;
    CrmAttendanceAPI.list.mockResolvedValue(listResponse([alertCard()]));
    const wrapper = await mountPage();
    const more = wrapper.get('[data-testid="attendance-more"]');
    const menu = () => wrapper.find('[data-testid="attendance-menu"]');

    await more.trigger('click');
    await flushPromises();
    expect(document.activeElement.dataset.testid).toBe('attendance-transfer');
    await menu().trigger('keydown', { key: 'Escape' });
    expect(menu().exists()).toBe(false);
    expect(document.activeElement).toBe(more.element);

    await more.trigger('click');
    expect(menu().exists()).toBe(true);
    // useEventListener of onClickOutside starts on the next tick.
    await new Promise(resolve => {
      setTimeout(resolve);
    });
    document.body.dispatchEvent(
      new MouseEvent('click', { bubbles: true, composed: true })
    );
    await flushPromises();
    expect(menu().exists()).toBe(false);
  });

  it('keeps the guidance in the "…" menu on Minhas too, with nobody left to take it', async () => {
    mocks.route.query = { tab: 'mine' };
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        alertCard({
          assignee_id: 7,
          cases: [],
          handoff: handoff({ status: 'acknowledged', needs_guidance: false }),
        }),
      ])
    );
    const wrapper = await mountPage();
    const card = wrapper.get('[data-testid="attendance-row"]');

    expect(actionIds(card)).toEqual([
      'attendance-give-back',
      'attendance-more',
    ]);
    await card.get('[data-testid="attendance-more"]').trigger('click');
    const menu = card.get('[data-testid="attendance-menu"]');
    expect(actionIds(menu)).toEqual([
      'attendance-guide',
      'attendance-transfer',
    ]);
    expect(menu.get('[data-testid="attendance-guide"]').text()).toBe(
      'CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT'
    );
  });

  it('shows who attended the handoff on Minhas, with only the guidance', async () => {
    mocks.route.query = { tab: 'mine' };
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        alertCard({
          assignee_id: 7,
          assignee_name: 'Eu',
          cases: [],
          handoff: handoff({
            status: 'acknowledged',
            acknowledged_by_name: 'Eu',
            acknowledged_at: '2026-12-17T10:30:00Z',
          }),
        }),
      ])
    );
    const wrapper = await mountPage();
    const card = wrapper.get('[data-testid="attendance-row"]');

    expect(CrmAttendanceAPI.list).toHaveBeenCalledWith({
      tab: 'mine',
      page: 1,
    });
    expect(card.get('[data-testid="attendance-who-name"]').text()).toBe('Eu');
    await openDetails(card);
    expect(card.get('[data-testid="attendance-handoff-status"]').text()).toBe(
      'CRM_ALERTS.ATTENDED_BY'
    );
    expect(actionIds(card)).toEqual([
      'attendance-guide',
      'attendance-transfer',
    ]);
  });
});

describe('Atendimento filters', () => {
  const typeValues = wrapper =>
    wrapper
      .findAll('[data-testid="attendance-type-filter"] option')
      .map(option => option.element.value);

  it('filters what the AI asks for by type, through the address', async () => {
    mocks.route.query = { tab: 'guidance' };
    const wrapper = await mountPage();
    expect(typeValues(wrapper)).toEqual(['all', 'handoff', 'case']);

    await wrapper
      .get('[data-testid="attendance-type-filter"]')
      .setValue('case');
    await flushPromises();

    expect(mocks.replace).toHaveBeenLastCalledWith({
      query: { tab: 'guidance', type: 'case' },
    });
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'guidance',
      page: 1,
      type: 'case',
    });

    await wrapper.get('[data-testid="tab-automatic"]').trigger('click');
    await flushPromises();
    expect(mocks.route.query).toEqual({ tab: 'automatic' });
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'automatic',
      page: 1,
    });
    expect(
      wrapper.find('[data-testid="attendance-type-filter"]').exists()
    ).toBe(false);
  });

  it('opens on the cases of one conversation, until the chip is cleared', async () => {
    mocks.route.query = { type: 'case', conversation: '50' };
    const wrapper = await mountPage();

    expect(CrmAttendanceAPI.list).toHaveBeenCalledWith({
      tab: 'guidance',
      page: 1,
      type: 'case',
      conversationId: '50',
    });
    const chip = wrapper.get('[data-testid="attendance-conversation-filter"]');
    expect(chip.text()).toBe('CRM_ALERTS.FILTER.CONVERSATION');

    await chip.trigger('click');
    await flushPromises();
    expect(mocks.route.query).toEqual({ type: 'case' });
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'guidance',
      page: 1,
      type: 'case',
    });
    expect(
      wrapper.find('[data-testid="attendance-conversation-filter"]').exists()
    ).toBe(false);
  });

  it('follows a link to another tab while the page is open', async () => {
    const wrapper = await mountPage();

    mocks.route.query = { tab: 'mine' };
    await flushPromises();

    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'mine',
      page: 1,
    });
    expect(
      wrapper.find('[data-testid="attendance-type-filter"]').exists()
    ).toBe(false);
  });

  it('reloads when the AI opens a case or someone updates a handoff', async () => {
    await mountPage();

    emitter.emit(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, { created: true });
    await flushPromises();
    emitter.emit(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, { created: false });
    await flushPromises();

    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(CrmAttendanceAPI.list).toHaveBeenCalledTimes(3);
  });
});

describe('Atendimento when a conversation changes status', () => {
  it('drops the conversation that was resolved, with one load for several', async () => {
    vi.useFakeTimers();
    const wrapper = await mountPage();
    expect(wrapper.findAll('[data-testid="attendance-row"]')).toHaveLength(1);

    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([], { queue: 0, automatic: 2, mine: 3 })
    );
    [42, 43, 44].forEach(id =>
      emitter.emit(BUS_EVENTS.CONVERSATION_STATUS_CHANGED, {
        id,
        status: 'resolved',
      })
    );
    await vi.advanceTimersByTimeAsync(1000);
    await flushPromises();

    expect(CrmAttendanceAPI.list).toHaveBeenCalledTimes(2);
    expect(wrapper.findAll('[data-testid="attendance-row"]')).toHaveLength(0);
    expect(wrapper.get('[data-testid="tab-queue"]').text()).not.toContain('1');
  });

  it('loads nothing after the page is closed', async () => {
    vi.useFakeTimers();
    const wrapper = await mountPage();
    emitter.emit(BUS_EVENTS.CONVERSATION_STATUS_CHANGED, { id: 42 });
    mounted.splice(mounted.indexOf(wrapper), 1);
    wrapper.unmount();
    await vi.advanceTimersByTimeAsync(5000);

    expect(CrmAttendanceAPI.list).toHaveBeenCalledTimes(1);
  });
});

describe('AI spending alerts in Atendimento', () => {
  beforeEach(() => {
    mocks.isAdmin.value = true;
    CrmAiAgentsAPI.getBudgetAlerts.mockResolvedValue({
      data: { payload: [budgetRow()] },
    });
  });

  it('shows administrators the alert on top of the queue, closed without leaving', async () => {
    CrmAiAgentsAPI.acknowledgeBudgetAlert.mockResolvedValue({});
    const wrapper = await mountPage();

    expect(CrmAiAgentsAPI.getBudgetAlerts).toHaveBeenCalledWith({
      status: 'open',
    });
    expect(wrapper.find('[data-testid="case-reminders"]').exists()).toBe(true);
    expect(
      wrapper.find('[data-testid="attendance-type-filter"]').exists()
    ).toBe(false);
    const budget = wrapper.get('[data-testid="attendance-budget-row"]');
    expect(budget.text()).toContain('CRM_ALERTS.BUDGET.NEAR_LIMIT');

    await budget.get('[data-testid="crm-alert-budget-seen"]').trigger('click');
    await flushPromises();

    expect(CrmAiAgentsAPI.acknowledgeBudgetAlert).toHaveBeenCalledWith(3);
    expect(mocks.alert).toHaveBeenCalledWith('CRM_ALERTS.BUDGET.ACKNOWLEDGED');
    expect(mocks.push).not.toHaveBeenCalled();
    expect(wrapper.find('[data-testid="attendance-budget-row"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="attendance-row"]').exists()).toBe(true);
  });

  it('opens an old link to the spending alerts on the queue', async () => {
    mocks.route.query = { type: 'budget' };
    const wrapper = await mountPage();

    expect(CrmAttendanceAPI.list).toHaveBeenCalledWith({
      tab: 'queue',
      page: 1,
    });
    expect(wrapper.find('[data-testid="attendance-budget-row"]').exists()).toBe(
      true
    );
  });

  it('asks for them neither for agents, nor for one conversation, nor on other tabs', async () => {
    mocks.route.query = { conversation: '42' };
    await mountPage();
    mocks.route.query = { tab: 'mine' };
    await mountPage();
    mocks.route.query = {};
    mocks.isAdmin.value = false;
    const wrapper = await mountPage();

    expect(CrmAiAgentsAPI.getBudgetAlerts).not.toHaveBeenCalled();
    expect(wrapper.find('[data-testid="case-reminders"]').exists()).toBe(false);
  });
});

describe('Histórico moved to Uso e auditoria da IA', () => {
  it('has one tab for each way a conversation can be attended', async () => {
    const wrapper = await mountPage();

    expect(
      wrapper.findAll('nav button').map(tab => tab.attributes('data-testid'))
    ).toEqual([
      'tab-queue',
      'tab-guidance',
      'tab-mine',
      'tab-shared',
      'tab-automatic',
      'tab-team',
      'tab-pending',
    ]);
    expect(wrapper.find('[data-testid="tab-history"]').exists()).toBe(false);
  });

  it('sends a link to the old tab, while the page is open, to Auditoria > Histórico', async () => {
    await mountPage();

    mocks.route.params = { accountId: '1' };
    mocks.route.query = { tab: 'history', type: 'case', conversation: '42' };
    await flushPromises();

    expect(mocks.replace).toHaveBeenLastCalledWith({
      name: 'crm_ai_activity',
      params: { accountId: '1' },
      query: { type: 'case', conversation: '42', aba: 'historico' },
    });
    expect(CrmAttendanceAPI.list).not.toHaveBeenCalledWith(
      expect.objectContaining({ tab: 'history' })
    );
  });
});

describe('Com a equipe', () => {
  const teamMeta = {
    agents: [
      { id: 9, name: 'Ana', avatar_url: '', count: 2 },
      { id: 7, name: 'Eu', avatar_url: '', count: 1 },
    ],
    teams: [{ id: 3, name: 'vendas' }],
    inboxes: [{ id: 1, name: 'Site' }],
  };
  const teamResponse = (payload, team = teamMeta) => ({
    data: {
      meta: {
        counts: { queue: 1, automatic: 2, team: 3, mine: 1 },
        per_page: 25,
        page: 1,
        team,
      },
      payload,
    },
  });
  const assigned = (overrides = {}) =>
    row({
      assignee_id: 9,
      assignee_name: 'Ana',
      assignee_avatar_url: 'https://example.test/ana.png',
      team_id: 3,
      team_name: 'vendas',
      assigned_at: '2026-12-17T09:00:00Z',
      assigned_by_name: 'Bruno',
      last_agent_message: {
        content: 'Já vejo isso',
        created_at: '2026-12-17T09:10:00Z',
        sender_name: 'Ana',
      },
      last_customer_message: {
        content: 'Obrigado',
        created_at: '2026-12-17T09:20:00Z',
        sender_name: null,
      },
      ...overrides,
    });

  beforeEach(() => {
    mocks.route.query = { tab: 'team' };
  });

  it('lists who has each conversation, with the count on the tab', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      teamResponse([
        assigned({ waiting_since: null }),
        assigned({
          id: 43,
          waiting_since: new Date(Date.now() - 30 * 3600000).toISOString(),
          last_customer_message: {
            content: '',
            created_at: '2026-12-17T09:30:00Z',
            sender_name: null,
          },
        }),
        assigned({
          id: 44,
          waiting_since: new Date(Date.now() - 20 * 60000).toISOString(),
          assigned_by_name: 'Ana',
        }),
      ])
    );
    const wrapper = await mountPage();

    expect(CrmAttendanceAPI.list).toHaveBeenCalledWith({
      tab: 'team',
      page: 1,
      assigneeId: '',
      teamId: '',
      inboxId: '',
    });
    expect(wrapper.get('[data-testid="tab-team"]').text()).toContain('3');
    const rows = wrapper.findAll('[data-testid="attendance-row"]');
    const who = rows[0].get('[data-testid="attendance-who"]');
    expect(who.get('[data-testid="attendance-who-name"]').text()).toBe('Ana');
    expect(who.get('[data-testid="attendance-who-place"]').text()).toBe(
      'vendas · Site'
    );
    expect(who.get('[data-testid="attendance-who-since"]').text()).toBe(
      'CRM_ATTENDANCE.WHO.SINCE_BY'
    );
    expect(
      rows.map(card =>
        card
          .get('[data-testid="attendance-who-status"]')
          .attributes('data-kind')
      )
    ).toEqual(['customer', 'late', 'agent']);
    // Self-assigned.
    expect(rows[2].get('[data-testid="attendance-who-since"]').text()).toBe(
      'CRM_ATTENDANCE.WHO.TOOK'
    );
    // The place line no longer repeats who, the team and the inbox.
    expect(rows[0].get('[data-testid="attendance-place"]').text()).not.toMatch(
      /Site|vendas|LATE.ASSIGNEE/
    );

    await openDetails(rows[0]);
    expect(
      rows[0].get('[data-testid="attendance-last-agent"]').text()
    ).toContain('Já vejo isso');
    expect(
      rows[0].get('[data-testid="attendance-last-customer"]').text()
    ).toContain('Obrigado');
    // The customer's message with its time replaces the plain preview.
    expect(rows[0].find('[data-testid="attendance-preview"]').exists()).toBe(
      false
    );
    // An attachment without text still says something.
    await openDetails(rows[1]);
    expect(
      rows[1].get('[data-testid="attendance-last-customer"]').text()
    ).toContain('CRM_ATTENDANCE.WHO.NO_TEXT');
  });

  // A person answered without taking the conversation (nobody assigned): the
  // handoff and the list say who has it, so the card shows "quem atende" too.
  it('shows who took a conversation through an AI alert without being assigned', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      teamResponse([
        row({
          id: 547,
          contact_ai_blocked: true,
          ai_paused_reason: 'manual',
          taken_by_id: 5,
          taken_by_name: 'Bruno',
          taken_by_avatar_url: 'https://example.test/bruno.png',
          taken_at: '2026-12-17T09:00:00Z',
          last_customer_message: {
            content: 'E aí?',
            created_at: '2026-12-17T09:30:00Z',
            sender_name: null,
          },
          handoff: handoff({
            reason: 'manual',
            status: 'acknowledged',
            acknowledged_by_name: 'Bruno',
            acknowledged_at: '2026-12-17T09:00:00Z',
            pending_question: null,
          }),
        }),
      ])
    );
    const wrapper = await mountPage();
    const card = wrapper.get('[data-testid="attendance-row"]');
    const who = card.get('[data-testid="attendance-who"]');
    expect(who.get('[data-testid="attendance-who-name"]').text()).toBe('Bruno');
    expect(who.get('[data-testid="attendance-who-since"]').text()).toBe(
      'CRM_ATTENDANCE.WHO.TOOK'
    );
    expect(card.get('[data-testid="attendance-place"]').text()).not.toMatch(
      /LATE.ASSIGNEE|Site/
    );
    // Still assigned to nobody: someone can take it.
    expect(card.find('[data-testid="attendance-take"]').exists()).toBe(true);

    await openDetails(card);
    expect(
      card.get('[data-testid="attendance-last-customer"]').text()
    ).toContain('E aí?');
  });

  it('filters by person, team and inbox through the address', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(teamResponse([assigned()]));
    const wrapper = await mountPage();

    const people = wrapper.findAll('[data-testid="attendance-team-person"]');
    expect(
      people.map(chip => [
        chip.get('[data-testid="attendance-team-person-name"]').text(),
        chip.get('[data-testid="attendance-team-person-count"]').text(),
      ])
    ).toEqual([
      ['Ana', '2'],
      ['Eu', '1'],
    ]);

    await people[0].trigger('click');
    await flushPromises();
    expect(mocks.route.query).toEqual({ tab: 'team', assignee_id: '9' });
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'team',
      page: 1,
      assigneeId: '9',
      teamId: '',
      inboxId: '',
    });
    expect(
      wrapper
        .findAll('[data-testid="attendance-team-person"]')[0]
        .attributes('aria-pressed')
    ).toBe('true');

    await wrapper
      .get('[data-testid="attendance-filter-team_id"]')
      .setValue('3');
    await flushPromises();
    await wrapper
      .get('[data-testid="attendance-filter-inbox_id"]')
      .setValue('1');
    await flushPromises();
    expect(mocks.route.query).toEqual({
      tab: 'team',
      assignee_id: '9',
      team_id: '3',
      inbox_id: '1',
    });
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'team',
      page: 1,
      assigneeId: '9',
      teamId: '3',
      inboxId: '1',
    });

    // The same chip again clears the person; "Limpar filtros" clears all.
    await wrapper
      .findAll('[data-testid="attendance-team-person"]')[0]
      .trigger('click');
    await flushPromises();
    expect(mocks.route.query.assignee_id).toBeUndefined();
    await wrapper
      .get('[data-testid="attendance-clear-filters"]')
      .trigger('click');
    await flushPromises();
    expect(mocks.route.query).toEqual({ tab: 'team' });
  });

  it('drops the filters when leaving the tab, and says when none matches', async () => {
    mocks.route.query = { tab: 'team', team_id: '3' };
    CrmAttendanceAPI.list.mockResolvedValue(teamResponse([]));
    const wrapper = await mountPage();

    expect(wrapper.get('[data-testid="attendance-empty"]').text()).toContain(
      'CRM_ATTENDANCE.EMPTY.TEAM_FILTERED'
    );
    expect(
      wrapper.get('[data-testid="attendance-filter-team_id"]').element.value
    ).toBe('3');

    CrmAttendanceAPI.list.mockResolvedValue(listResponse([]));
    await wrapper.get('[data-testid="tab-mine"]').trigger('click');
    await flushPromises();
    expect(mocks.route.query).toEqual({ tab: 'mine' });
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'mine',
      page: 1,
    });
    expect(
      wrapper.find('[data-testid="attendance-team-filters"]').exists()
    ).toBe(false);
  });

  it('lets only the person or an administrator transfer', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      teamResponse([assigned(), assigned({ id: 43, assignee_id: 7 })])
    );
    const wrapper = await mountPage();

    const rows = wrapper.findAll('[data-testid="attendance-row"]');
    expect(rows[0].find('[data-testid="attendance-transfer"]').exists()).toBe(
      false
    );
    expect(rows[1].find('[data-testid="attendance-transfer"]').exists()).toBe(
      true
    );
    expect(rows[0].find('[data-testid="attendance-take"]').exists()).toBe(
      false
    );
  });
});

describe('Atendimento: the AI asking for help stands out', () => {
  it('says the AI asked for help, without a reason when it gave none', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        row({
          ai_paused_reason: 'requested_by_ai',
          handoff: handoff({ reason: 'requested_by_ai' }),
        }),
      ])
    );
    const wrapper = await mountPage();
    const card = wrapper.get('[data-testid="attendance-row"]');

    expect(card.attributes('data-help')).toBe('true');
    expect(card.get('[data-testid="attendance-type-handoff"]').text()).toBe(
      'CRM_ATTENDANCE.CARD.AI_ASKED_HELP'
    );
    // The same buttons as the conversation: Assumir and Devolver com orientação.
    const ids = card
      .findAll('[data-testid="attendance-actions"] button')
      .map(button => button.attributes('data-testid'));
    expect(ids).toEqual(
      expect.arrayContaining(['attendance-take', 'attendance-guide'])
    );
  });

  it('counts each type in the Tipo filter', async () => {
    mocks.route.query = { tab: 'guidance' };
    CrmAttendanceAPI.list.mockResolvedValue({
      data: {
        meta: {
          counts: { queue: 31, guidance: 1, automatic: 4, mine: 0 },
          type_counts: { handoff: 1, case: 0 },
          per_page: 25,
          page: 1,
        },
        payload: [row()],
      },
    });
    const wrapper = await mountPage();

    const labels = wrapper
      .findAll('[data-testid="attendance-type-filter"] option')
      .map(option => option.text());
    expect(labels).toEqual([
      expect.not.stringContaining('('),
      expect.stringContaining('(1)'),
      expect.stringContaining('(0)'),
    ]);
  });
});

describe('Atendimento search', () => {
  const input = wrapper =>
    wrapper.get('[data-testid="attendance-search-input"]');

  it('searches on the server a moment after typing, in every tab', async () => {
    vi.useFakeTimers();
    const wrapper = await mountPage();
    expect(
      wrapper.find('[data-testid="attendance-search-hint"]').exists()
    ).toBe(false);

    await input(wrapper).setValue('Joana');
    expect(CrmAttendanceAPI.list).toHaveBeenCalledTimes(1);
    vi.advanceTimersByTime(400);
    await flushPromises();

    expect(mocks.replace).toHaveBeenLastCalledWith({ query: { q: 'Joana' } });
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'queue',
      page: 1,
      q: 'Joana',
    });
    expect(
      wrapper.find('[data-testid="attendance-search-hint"]').exists()
    ).toBe(true);

    await wrapper.get('[data-testid="tab-mine"]').trigger('click');
    await flushPromises();
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'mine',
      page: 1,
      q: 'Joana',
    });
  });

  it('searches at once on Enter and clears with the button', async () => {
    const wrapper = await mountPage();

    await input(wrapper).setValue('  #4242 ');
    await input(wrapper).trigger('keydown', { key: 'Enter' });
    await flushPromises();
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'queue',
      page: 1,
      q: '#4242',
    });

    await wrapper
      .get('[data-testid="attendance-search-clear"]')
      .trigger('click');
    await flushPromises();
    expect(mocks.route.query).toEqual({});
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'queue',
      page: 1,
    });
    expect(input(wrapper).element.value).toBe('');
    expect(
      wrapper.find('[data-testid="attendance-search-clear"]').exists()
    ).toBe(false);
  });

  it('opens with the search of the address and says when nothing matched', async () => {
    mocks.route.query = { q: '1190000' };
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([], { queue: 0, automatic: 0, mine: 0 })
    );
    const wrapper = await mountPage();

    expect(CrmAttendanceAPI.list).toHaveBeenCalledWith({
      tab: 'queue',
      page: 1,
      q: '1190000',
    });
    expect(input(wrapper).element.value).toBe('1190000');
    expect(wrapper.get('[data-testid="attendance-empty"]').text()).toContain(
      'CRM_ATTENDANCE.SEARCH.EMPTY'
    );
  });

  it('searches the late conversations too', async () => {
    mocks.route.query = { late: '24', q: 'Maria' };
    await mountPage();

    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'queue',
      page: 1,
      q: 'Maria',
      late: 24,
    });
  });

  it('steps aside while one conversation is open from a link', async () => {
    mocks.route.query = { type: 'case', conversation: '50', q: 'Maria' };
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="attendance-search"]').exists()).toBe(
      false
    );
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith(
      expect.not.objectContaining({ q: expect.anything() })
    );
  });
});

describe('Pendências: what the AI analysis says is left to do', () => {
  const analysis = (overrides = {}) => ({
    situation: 'needs_reply',
    reason: 'O cliente perguntou o prazo e ninguém respondeu',
    next_step: 'Responder o prazo de entrega',
    analyzed_at: '2026-12-24T10:00:00Z',
    error_code: null,
    changed_since: false,
    queued: false,
    ...overrides,
  });

  it('lists the pending conversations with the analysis on the card', async () => {
    mocks.route.query = { tab: 'pending' };
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([row({ ai_analysis: analysis() })], { pending: 4 })
    );
    const wrapper = await mountPage();

    expect(CrmAttendanceAPI.list).toHaveBeenCalledWith({
      tab: 'pending',
      page: 1,
    });
    expect(wrapper.find('[data-testid="tab-pending"]').text()).toContain('4');
    const card = wrapper.find('[data-testid="attendance-row"]');
    expect(card.find('[data-testid="ai-analysis-situation"]').text()).toBe(
      'CRM_PENDING_ANALYSIS.SITUATIONS.NEEDS_REPLY'
    );
    expect(card.find('[data-testid="ai-analysis-reason"]').text()).toBe(
      'O cliente perguntou o prazo e ninguém respondeu'
    );
  });

  it('says if it is resolved or snoozed, only in this tab', async () => {
    mocks.route.query = { tab: 'pending' };
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        row({ id: 1, status: 'resolved', ai_analysis: analysis() }),
        row({ id: 2, status: 'snoozed', ai_analysis: analysis() }),
      ])
    );
    const wrapper = await mountPage();
    expect(
      wrapper
        .findAll('[data-testid="attendance-closed"]')
        .map(pill => pill.text())
    ).toEqual(['CRM_ATTENDANCE.CARD.RESOLVED', 'CRM_ATTENDANCE.CARD.SNOOZED']);

    mocks.route.query = {};
    const queue = await mountPage();
    expect(queue.find('[data-testid="attendance-closed"]').exists()).toBe(
      false
    );
    expect(queue.find('[data-testid="attendance-settle"]').exists()).toBe(
      false
    );
  });

  it('takes out of the list what is marked as done, and loads it again', async () => {
    mocks.route.query = { tab: 'pending' };
    CrmAttendanceAPI.list.mockResolvedValueOnce(
      listResponse([
        row({ id: 1, status: 'resolved', ai_analysis: analysis() }),
        row({ id: 2, status: 'resolved', ai_analysis: analysis() }),
      ])
    );
    const wrapper = await mountPage();
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        row({ id: 2, status: 'resolved', ai_analysis: analysis() }),
      ])
    );
    CrmConversationAnalysesAPI.settle.mockResolvedValue({ data: {} });
    CrmAttendanceAPI.list.mockClear();
    await wrapper.find('[data-testid="attendance-settle"]').trigger('click');
    await flushPromises();

    expect(CrmConversationAnalysesAPI.settle).toHaveBeenCalledWith(1);
    expect(wrapper.findAll('[data-testid="attendance-row"]')).toHaveLength(1);
    expect(CrmAttendanceAPI.list).toHaveBeenCalledTimes(1);
    expect(mocks.alert).toHaveBeenCalledWith('CRM_ATTENDANCE.SETTLED');
  });

  it('keeps it in the list when marking it as done fails', async () => {
    mocks.route.query = { tab: 'pending' };
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([
        row({ id: 1, status: 'resolved', ai_analysis: analysis() }),
      ])
    );
    const wrapper = await mountPage();
    CrmConversationAnalysesAPI.settle.mockRejectedValue(new Error('x'));
    await wrapper.find('[data-testid="attendance-settle"]').trigger('click');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith('CRM_ATTENDANCE.ERROR');
    expect(wrapper.findAll('[data-testid="attendance-row"]')).toHaveLength(1);
  });

  it('filters the pending tab by situation', async () => {
    mocks.route.query = { tab: 'pending' };
    const wrapper = await mountPage();

    const values = wrapper
      .findAll('[data-testid="attendance-type-filter"] option')
      .map(option => option.attributes('value'));
    expect(values).toEqual(['all', 'needs_reply', 'team_promise']);

    await wrapper
      .find('[data-testid="attendance-type-filter"]')
      .setValue('team_promise');
    await flushPromises();

    expect(mocks.route.query.type).toBe('team_promise');
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'pending',
      type: 'team_promise',
      page: 1,
    });
  });

  it('keeps the analysis in the details on the other tabs', async () => {
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse([row({ ai_analysis: analysis() })])
    );
    const wrapper = await mountPage();

    const card = wrapper.find('[data-testid="attendance-row"]');
    expect(card.find('[data-testid="ai-analysis-situation"]').exists()).toBe(
      false
    );
    await openDetails(card);
    expect(card.find('[data-testid="ai-analysis-next-step"]').text()).toContain(
      'Responder o prazo de entrega'
    );
  });

  // The analysis is asked for in Equipe de IA; here are only its results.
  it('has no way to ask for the analysis, not even for administrators', async () => {
    mocks.isAdmin.value = true;
    const wrapper = await mountPage();
    expect(wrapper.text()).not.toContain('Analisar com IA');
    expect(
      wrapper.find('[data-testid="pending-analysis-progress"]').exists()
    ).toBe(false);
  });
});

describe('Compartilhadas: mine and somebody else of the team', () => {
  it('says who has each one, with nothing to take', async () => {
    mocks.route.query = { tab: 'shared' };
    CrmAttendanceAPI.list.mockResolvedValue(
      listResponse(
        [
          row({ id: 60, assignee_id: 9, assignee_name: 'Ana' }),
          row({ id: 61, assignee_id: 7, assignee_name: 'Eu' }),
        ],
        { queue: 0, guidance: 0, automatic: 0, mine: 0, shared: 2, team: 2 }
      )
    );
    const wrapper = await mountPage();

    expect(CrmAttendanceAPI.list).toHaveBeenCalledWith({
      tab: 'shared',
      page: 1,
    });
    expect(wrapper.get('[data-testid="tab-shared"]').text()).toContain('2');
    expect(
      wrapper
        .findAll('[data-testid="attendance-who-name"]')
        .map(name => name.text())
    ).toEqual(['Ana', 'Eu']);
    expect(wrapper.find('[data-testid="attendance-take"]').exists()).toBe(
      false
    );
  });
});

describe('Para decidir: what waits for a decision, in the same page', () => {
  const tabKeys = wrapper =>
    wrapper
      .findAll('[data-testid^="tab-"]')
      .map(tab => tab.attributes('data-testid').slice(4));

  beforeEach(() => {
    decide.access = { approvals: true };
    decide.summary = { total: 3, guidance: 1, decide: 2 };
  });

  it('is the first tab, before the ones of the conversations', async () => {
    const wrapper = await mountPage();

    expect(tabKeys(wrapper)).toEqual([
      'decide',
      'queue',
      'guidance',
      'mine',
      'shared',
      'automatic',
      'team',
      'pending',
    ]);
    expect(wrapper.find('h1').text()).toBe('NEEDS_YOU.TITLE');
    expect(wrapper.find('[data-testid="tab-decide"]').text()).toContain('2');
    expect(wrapper.find('[data-testid="needs-you-decide"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-testid="attendance-toolbar"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="attendance-card"]').exists()).toBe(
      false
    );
    // The counts of the other tabs are read on the side.
    expect(CrmAttendanceAPI.list).toHaveBeenCalledWith({
      tab: 'queue',
      page: 1,
    });
    expect(wrapper.find('[data-testid="tab-mine"]').text()).toContain('3');
  });

  it('goes to the conversations and back through the address', async () => {
    const wrapper = await mountPage();

    await wrapper.find('[data-testid="tab-mine"]').trigger('click');
    await flushPromises();
    expect(mocks.route.query).toEqual({ tab: 'mine' });
    expect(wrapper.find('[data-testid="needs-you-decide"]').exists()).toBe(
      false
    );
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'mine',
      page: 1,
    });

    await wrapper.find('[data-testid="tab-decide"]').trigger('click');
    await flushPromises();
    expect(mocks.route.query).toEqual({ tab: 'decide' });
    expect(wrapper.find('[data-testid="needs-you-decide"]').exists()).toBe(
      true
    );
  });

  it('reads everything again with Atualizar', async () => {
    const wrapper = await mountPage();
    const before = wrapper.findComponent({ name: 'NeedsYouDecide' }).vm;

    await wrapper.find('[data-testid="needs-you-refresh"]').trigger('click');
    await flushPromises();

    expect(wrapper.findComponent({ name: 'NeedsYouDecide' }).vm).not.toBe(
      before
    );
    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
  });

  it('opens on who asks for help when there is nothing to decide', async () => {
    decide.summary = { total: 1, guidance: 1, decide: 0 };
    await mountPage();

    expect(mocks.route.query).toEqual({ tab: 'guidance' });
    expect(CrmAttendanceAPI.list).toHaveBeenCalledWith({
      tab: 'guidance',
      page: 1,
    });
  });

  it('opens on who asks for help once the numbers arrive', async () => {
    decide.summary = { total: 0, guidance: 0, decide: 0 };
    mocks.dispatch.mockImplementationOnce(async () =>
      Object.assign(decide.summary, { total: 1, guidance: 1 })
    );
    await mountPage();

    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(mocks.route.query).toEqual({ tab: 'guidance' });
    expect(CrmAttendanceAPI.list).toHaveBeenLastCalledWith({
      tab: 'guidance',
      page: 1,
    });
  });

  it('shows the spending alerts the menu counts, with what there is to decide', async () => {
    mocks.isAdmin.value = true;
    CrmAiAgentsAPI.getBudgetAlerts.mockResolvedValue({
      data: { payload: [budgetRow()] },
    });
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="needs-you-decide"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-testid="attendance-budget-row"]').exists()).toBe(
      true
    );
  });

  it('keeps the tab of the address', async () => {
    decide.summary = { total: 1, guidance: 1, decide: 0 };
    mocks.route.query = { tab: 'decide' };
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="needs-you-decide"]').exists()).toBe(
      true
    );
    expect(mocks.replace).not.toHaveBeenCalled();
  });

  it('shows no empty tab to who only attends', async () => {
    decide.access = { approvals: false };
    const wrapper = await mountPage();

    expect(tabKeys(wrapper)[0]).toBe('queue');
    expect(wrapper.find('[data-testid="needs-you-refresh"]').exists()).toBe(
      false
    );
  });

  it('has only Para decidir for who does not see the conversations', async () => {
    denied.add('conversations');
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="needs-you-decide"]').exists()).toBe(
      true
    );
    expect(tabKeys(wrapper)).toEqual([]);
    expect(CrmAttendanceAPI.list).not.toHaveBeenCalled();
  });
});
