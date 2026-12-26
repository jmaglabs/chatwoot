import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import { reactive } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import AiAuditConversations from '../components/AiAuditConversations.vue';

// Real messages: also proves every text of the tab exists.
withFullI18n();
enableAutoUnmount(afterEach);

const mocks = vi.hoisted(() => ({ alert: vi.fn(), dialog: [] }));
const route = reactive({ query: {} });
vi.mock('vue-router', async original => ({
  ...(await original()),
  useRoute: () => route,
  useRouter: () => ({
    replace: ({ query }) => {
      route.query = query;
    },
  }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/crmAiAudit', () => ({
  default: {
    conversations: vi.fn(),
    conversationsEstimate: vi.fn(),
    auditConversations: vi.fn(),
    markConversations: vi.fn(),
  },
}));
// The dialog always shows its content here; open and close are recorded.
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title', 'disableConfirmButton', 'confirmButtonLabel'],
    emits: ['confirm'],
    methods: {
      open() {
        mocks.dialog.push('open');
      },
      close() {
        mocks.dialog.push('close');
      },
    },
    template: `<div data-testid="dialog-stub">
      <h2>{{ title }}</h2>
      <slot />
      <button data-testid="dialog-confirm" :disabled="disableConfirmButton" @click="$emit('confirm')">{{ confirmButtonLabel }}</button>
    </div>`,
  },
}));

// Fictional conversations, as the API sends them.
const row = attributes => ({
  id: 1,
  display_id: 101,
  contact_name: 'Cliente Teste',
  inbox_name: 'Site Teste',
  assignee_name: 'Atendente Teste',
  last_reply_at: '2026-12-19T15:00:00Z',
  state: 'none',
  audit: null,
  ...attributes,
});
const audited = (attributes = {}) =>
  row({
    id: 2,
    display_id: 102,
    state: 'audited',
    audit: {
      status: 'rated',
      score: 8.5,
      date: '2026-12-19',
      summary: 'Atendimento cordial.',
      improvement: 'Confirmar o pedido.',
    },
    ...attributes,
  });
const marked = () =>
  audited({ id: 3, display_id: 103, state: 'marked', assignee_name: null });

const page = (payload, meta = {}) => ({
  data: {
    payload,
    meta: {
      counts: { none: 4, marked: 1, audited: 2, all: 7 },
      page: 1,
      pages: 1,
      ...meta,
    },
  },
});
const estimate = attributes => ({
  data: {
    count: 2,
    pending: 2,
    limit: 200,
    per_review_cents: 0.5,
    total_cents: 1,
    remaining_cents: 500,
    criteria: 3,
    blocked_reason: null,
    running: false,
    ...attributes,
  },
});

const mountIt = async () => {
  const wrapper = mount(AiAuditConversations, {
    global: {
      stubs: { RouterLink: RouterLinkStub, Icon: true, AiAuditScore: true },
    },
  });
  await flushPromises();
  return wrapper;
};
const get = (wrapper, id) => wrapper.get(`[data-testid="${id}"]`);
const has = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`).exists();
const check = async (wrapper, index) => {
  const boxes = wrapper
    .findAllComponents(Checkbox)
    .filter(
      box => box.attributes('data-testid') === 'audit-conversation-check'
    );
  boxes[index].vm.$emit('update:modelValue', true);
  await flushPromises();
};

describe('Uso e auditoria da IA > Conversas', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(new Date('2026-12-20T12:00:00'));
    route.query = {};
    mocks.alert.mockReset();
    mocks.dialog = [];
    Object.values(CrmAiAuditAPI).forEach(fn => fn.mockReset());
    CrmAiAuditAPI.conversations.mockResolvedValue(page([row(), audited()]));
  });
  afterEach(() => {
    vi.useRealTimers();
  });

  it('lists the not audited ones of the last 7 days, with the counts', async () => {
    const wrapper = await mountIt();

    expect(CrmAiAuditAPI.conversations).toHaveBeenCalledWith({
      since: '2026-12-13',
      state: 'none',
      page: 1,
    });
    expect(
      get(wrapper, 'audit-conversations-state')
        .findAll('option')
        .map(option => option.text())
    ).toEqual([
      'Not audited (4)',
      'Marked to audit again (1)',
      'Audited (2)',
      'All (7)',
    ]);
    expect(get(wrapper, 'audit-conversations-all').text()).toBe(
      'Audit all not audited in the period (5)'
    );
    const titles = wrapper
      .findAll('[data-testid="audit-conversation-title"]')
      .map(node => node.text());
    expect(titles).toEqual([
      'Conversation #101 · Cliente Teste',
      'Conversation #102 · Cliente Teste',
    ]);
    const states = wrapper
      .findAll('[data-testid="audit-conversation-state"]')
      .map(node => node.text());
    expect(states).toEqual(['Not audited', 'Audited']);
    const open = get(wrapper, 'audit-conversation-open');
    expect(open.text()).toBe('Open conversation #101');
    expect(open.findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'inbox_conversation',
      params: { conversation_id: 101 },
      query: undefined,
    });
  });

  it('reads the period, the status and the page from the address', async () => {
    route.query = {
      de: '2026-12-01',
      ate: '2026-12-10',
      situacao: 'audited',
      pagina: '2',
    };
    const wrapper = await mountIt();

    expect(CrmAiAuditAPI.conversations).toHaveBeenCalledWith({
      since: '2026-12-01',
      until: '2026-12-10',
      state: 'audited',
      page: 2,
    });

    await get(wrapper, 'audit-conversations-state').setValue('marked');
    expect(route.query).toEqual({
      de: '2026-12-01',
      ate: '2026-12-10',
      situacao: 'marked',
    });
  });

  it('says when the end comes before the start, with no request', async () => {
    route.query = { de: '2026-12-10', ate: '2026-12-01' };
    const wrapper = await mountIt();

    expect(CrmAiAuditAPI.conversations).not.toHaveBeenCalled();
    expect(get(wrapper, 'audit-conversations-error').text()).toBe(
      'The end date must be the same as or after the start date, within 1 year.'
    );
  });

  it('shows the result of an audited one and links its day', async () => {
    const wrapper = await mountIt();
    expect(has(wrapper, 'audit-conversation-result')).toBe(false);

    await get(wrapper, 'audit-conversation-toggle').trigger('click');
    const result = get(wrapper, 'audit-conversation-result');
    expect(result.text()).toContain('Atendimento cordial.');
    expect(result.text()).toContain('To improve: Confirmar o pedido.');
    expect(result.findComponent(RouterLinkStub).props('to').query).toEqual({
      aba: 'resumo',
      dia: '2026-12-19',
    });
  });

  it.each([
    ['no_customer', 'No customer message', 'The customer never wrote'],
    ['not_applicable', 'Criteria do not apply', 'no criterion fits it'],
    ['error', 'The rating failed', 'The rating brought no summary.'],
  ])('says why there is no score: %s', async (status, label, reason) => {
    const audit = { status, score: null, date: '2026-12-19' };
    CrmAiAuditAPI.conversations.mockResolvedValue(page([audited({ audit })]));
    const wrapper = await mountIt();
    expect(wrapper.text()).toContain(label);

    await get(wrapper, 'audit-conversation-toggle').trigger('click');
    expect(get(wrapper, 'audit-conversation-result').text()).toContain(reason);
  });

  it('says in the confirmation how many get no score, at no cost', async () => {
    CrmAiAuditAPI.conversationsEstimate.mockResolvedValue(
      estimate({ count: 20, no_customer: 8 })
    );
    const wrapper = await mountIt();
    await get(wrapper, 'audit-conversations-all').trigger('click');
    await flushPromises();
    expect(get(wrapper, 'audit-conversations-no-customer').text()).toBe(
      'In 8 the customer never wrote: they get no score and have no cost.'
    );
  });

  it('marks and unmarks to audit again, one or the selected ones', async () => {
    CrmAiAuditAPI.conversations.mockResolvedValue(
      page([row(), audited(), marked()], {})
    );
    CrmAiAuditAPI.markConversations.mockResolvedValue({ data: { marked: 1 } });
    const wrapper = await mountIt();

    await get(wrapper, 'audit-conversation-mark').trigger('click');
    await flushPromises();
    expect(CrmAiAuditAPI.markConversations).toHaveBeenLastCalledWith({
      since: '2026-12-13',
      ids: [2],
      marked: true,
    });
    expect(mocks.alert).toHaveBeenLastCalledWith(
      '1 conversation marked to audit again.'
    );

    await get(wrapper, 'audit-conversation-unmark').trigger('click');
    await flushPromises();
    expect(CrmAiAuditAPI.markConversations).toHaveBeenLastCalledWith({
      since: '2026-12-13',
      ids: [3],
      marked: false,
    });

    get(wrapper, 'audit-conversations-select-all')
      .findComponent(Checkbox)
      .vm.$emit('update:modelValue', true);
    await flushPromises();
    expect(get(wrapper, 'audit-conversations-selected').text()).toBe(
      'Audit selected (2)'
    );
    expect(get(wrapper, 'audit-conversations-mark').text()).toBe(
      'Mark to audit again (1)'
    );
    expect(get(wrapper, 'audit-conversations-unmark').text()).toBe(
      'Remove mark (1)'
    );
  });

  it('shows the count and the cost, then audits all of the period', async () => {
    CrmAiAuditAPI.conversationsEstimate.mockResolvedValue(
      estimate({ count: 200, pending: 203, total_cents: 600 })
    );
    CrmAiAuditAPI.auditConversations.mockResolvedValue({
      data: { queued: 200, run_id: 9 },
    });
    const wrapper = await mountIt();

    await get(wrapper, 'audit-conversations-all').trigger('click');
    await flushPromises();
    expect(CrmAiAuditAPI.conversationsEstimate).toHaveBeenCalledWith({
      since: '2026-12-13',
      all: 1,
    });
    expect(mocks.dialog).toEqual(['open']);
    const dialog = get(wrapper, 'dialog-stub');
    expect(dialog.find('h2').text()).toBe('Audit 200 conversations?');
    expect(get(wrapper, 'audit-conversations-confirm').text()).toContain(
      'Estimated cost: $6.00 ($0.005 per conversation).'
    );
    expect(get(wrapper, 'audit-conversations-left-over').text()).toBe(
      'Each audit rates up to 200 conversations: the other 3 are left for the next one.'
    );
    expect(get(wrapper, 'audit-conversations-budget').text()).toContain(
      'The monthly AI limit has $5.00 left.'
    );
    expect(has(wrapper, 'audit-conversations-no-customer')).toBe(false);

    await get(wrapper, 'dialog-confirm').trigger('click');
    await flushPromises();
    expect(CrmAiAuditAPI.auditConversations).toHaveBeenCalledWith({
      since: '2026-12-13',
      all: true,
    });
    expect(mocks.dialog).toEqual(['open', 'close']);
    expect(get(wrapper, 'audit-conversations-queued').text()).toContain(
      'Audit of 200 conversations queued, in the background.'
    );
    expect(
      get(wrapper, 'audit-conversations-queued')
        .findComponent(RouterLinkStub)
        .props('to')
    ).toEqual({
      name: 'crm_ai_activity',
      params: {},
      query: {
        aba: 'execucoes',
        ver: 'segundo-plano',
        tipo: 'audit_on_demand',
      },
    });
  });

  it('audits only the selected ones not audited', async () => {
    CrmAiAuditAPI.conversationsEstimate.mockResolvedValue(
      estimate({ count: 1 })
    );
    CrmAiAuditAPI.auditConversations.mockResolvedValue({
      data: { queued: 1, run_id: 9 },
    });
    const wrapper = await mountIt();

    await check(wrapper, 0);
    await check(wrapper, 1);
    await get(wrapper, 'audit-conversations-selected').trigger('click');
    await flushPromises();
    expect(CrmAiAuditAPI.conversationsEstimate).toHaveBeenCalledWith({
      since: '2026-12-13',
      ids: [1],
    });
    expect(has(wrapper, 'audit-conversations-left-over')).toBe(false);
    expect(has(wrapper, 'audit-conversations-budget')).toBe(false);

    await get(wrapper, 'dialog-confirm').trigger('click');
    await flushPromises();
    expect(CrmAiAuditAPI.auditConversations).toHaveBeenCalledWith({
      since: '2026-12-13',
      ids: [1],
    });
  });

  it.each([
    [{ running: true }, 'An audit of a period is already running.'],
    [{ count: 0 }, 'Nothing to audit'],
    [{ criteria: 0 }, 'Create at least one active criterion'],
    [{ blocked_reason: 'over_budget' }, 'monthly AI limit'],
  ])('does not audit when %o', async (changes, text) => {
    CrmAiAuditAPI.conversationsEstimate.mockResolvedValue(estimate(changes));
    const wrapper = await mountIt();

    await get(wrapper, 'audit-conversations-all').trigger('click');
    await flushPromises();
    expect(get(wrapper, 'audit-conversations-blocker').text()).toContain(text);
    expect(get(wrapper, 'dialog-confirm').attributes('disabled')).toBeDefined();
  });

  it('leads to the audit setup when there is no criterion', async () => {
    CrmAiAuditAPI.conversationsEstimate.mockResolvedValue(
      estimate({ criteria: 0 })
    );
    const wrapper = await mountIt();

    await get(wrapper, 'audit-conversations-all').trigger('click');
    await flushPromises();
    await get(wrapper, 'audit-conversations-confirm')
      .find('button')
      .trigger('click');
    expect(wrapper.emitted('configure')).toHaveLength(1);
    expect(mocks.dialog).toEqual(['open', 'close']);
  });

  it('says why the audit did not start', async () => {
    CrmAiAuditAPI.conversationsEstimate.mockResolvedValue(estimate());
    CrmAiAuditAPI.auditConversations.mockRejectedValue({
      response: { data: { error: 'running' } },
    });
    const wrapper = await mountIt();

    await get(wrapper, 'audit-conversations-all').trigger('click');
    await flushPromises();
    await get(wrapper, 'dialog-confirm').trigger('click');
    await flushPromises();
    expect(mocks.alert).toHaveBeenLastCalledWith(
      'An audit of a period is already running. Wait for it to finish.'
    );
    expect(has(wrapper, 'audit-conversations-queued')).toBe(false);
  });

  it('turns the page through the address', async () => {
    CrmAiAuditAPI.conversations.mockResolvedValue(
      page([row()], { page: 1, pages: 3 })
    );
    const wrapper = await mountIt();

    expect(get(wrapper, 'audit-conversations-pages').text()).toContain(
      'Page 1 of 3'
    );
    await get(wrapper, 'audit-conversations-next').trigger('click');
    expect(route.query).toEqual({ pagina: 2 });
    await flushPromises();
    expect(CrmAiAuditAPI.conversations).toHaveBeenLastCalledWith({
      since: '2026-12-13',
      state: 'none',
      page: 2,
    });
  });

  it('shows an empty state and a load error', async () => {
    CrmAiAuditAPI.conversations.mockResolvedValue(page([]));
    let wrapper = await mountIt();
    expect(has(wrapper, 'audit-conversations-empty')).toBe(true);
    wrapper.unmount();

    CrmAiAuditAPI.conversations.mockRejectedValue(new Error('offline'));
    wrapper = await mountIt();
    expect(get(wrapper, 'audit-conversations-error').text()).toBe(
      'Could not load the conversations.'
    );
  });
});
