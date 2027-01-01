import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import DOMPurify from 'dompurify';
import CrmAiDeliveriesAPI from 'dashboard/api/crmAiDeliveries';
import AiDeliveriesPage from '../pages/AiDeliveriesPage.vue';

withFullI18n('pt_BR');
enableAutoUnmount(afterEach);

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  copy: vi.fn(),
  isAdmin: true,
  goals: true,
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: ref(mocks.isAdmin) }),
}));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref(() => mocks.goals),
}));
vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: mocks.copy,
}));
vi.mock('dashboard/api/crmAiDeliveries', () => ({
  default: { get: vi.fn(), retry: vi.fn(), delete: vi.fn() },
}));
vi.mock('dashboard/components-next/screenTabs/ScreenTabs.vue', () => ({
  default: { template: '<nav />' },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    emits: ['confirm'],
    methods: { open() {}, close() {} },
    template:
      '<button data-testid="confirm" @click="$emit(\'confirm\')">ok</button>',
  },
}));
vi.mock('../components/AiSetupWarning.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: {
    props: ['title'],
    template: '<div><h1>{{ title }}</h1><slot /></div>',
  },
}));

const delivery = (id, extra = {}) => ({
  id,
  agent_id: 3,
  agent_name: 'Redator',
  title: `Tarefa ${id}`,
  request: 'Escreva.',
  content: 'Texto pronto.',
  status: 'done',
  error_code: null,
  cost_cents: 1.5,
  routine_id: null,
  created_at: 1_798_000_000,
  ...extra,
});

const answer = (payload, meta = {}) => ({
  data: {
    payload,
    meta: {
      count: payload.length,
      deliveries_cents: 3,
      spent_cents: 250,
      budget_cents: 1000,
      general_agent_on: true,
      ...meta,
    },
  },
});

const mountPage = async () => {
  const wrapper = mount(AiDeliveriesPage, {
    global: {
      // As the app registers it: the HTML is cleaned before it is shown.
      directives: {
        dompurifyHtml: (el, binding) => {
          el.innerHTML = DOMPurify.sanitize(binding.value);
        },
      },
      stubs: { Spinner: true, RouterLink: { template: '<a><slot /></a>' } },
    },
  });
  await flushPromises();
  return wrapper;
};

const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);

describe('AI deliveries page', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.isAdmin = true;
    mocks.goals = true;
    CrmAiDeliveriesAPI.get.mockResolvedValue(answer([delivery(1)]));
  });

  afterEach(() => vi.useRealTimers());

  it('shows the deliveries, the cost and the general agent', async () => {
    const wrapper = await mountPage();

    expect(find(wrapper, 'general-agent-state').text()).toBe('Ligado');
    expect(find(wrapper, 'general-agent-talk').exists()).toBe(true);
    expect(find(wrapper, 'general-agent-goals').exists()).toBe(true);
    expect(find(wrapper, 'deliveries-spent').text()).toContain('US$');
    expect(find(wrapper, 'delivery').text()).toContain('Tarefa 1');
    expect(find(wrapper, 'delivery-content').exists()).toBe(false);

    await find(wrapper, 'delivery-toggle').trigger('click');
    expect(find(wrapper, 'delivery-content').text()).toBe('Texto pronto.');

    await find(wrapper, 'delivery-copy').trigger('click');
    expect(mocks.copy).toHaveBeenCalledWith('Texto pronto.');
  });

  it('shows the Markdown of a delivery formatted and copies it as written', async () => {
    const content = '**Post 1**\n\n- preço\n\n<img src=x onerror=alert(1)>';
    CrmAiDeliveriesAPI.get.mockResolvedValue(
      answer([delivery(1, { content })])
    );
    const wrapper = await mountPage();

    await find(wrapper, 'delivery-toggle').trigger('click');
    const shown = find(wrapper, 'delivery-content');
    expect(shown.find('strong').text()).toBe('Post 1');
    expect(shown.find('li').text()).toBe('preço');
    expect(shown.find('img').exists()).toBe(false);
    expect(shown.text()).toContain('<img src=x');

    await find(wrapper, 'delivery-copy').trigger('click');
    expect(mocks.copy).toHaveBeenCalledWith(content);
  });

  it('never loads an image of a delivery: it is a link to tap', async () => {
    const content = 'Arte: ![banner](https://evil.example/x.png?d=segredo)';
    CrmAiDeliveriesAPI.get.mockResolvedValue(
      answer([delivery(1, { content })])
    );
    const wrapper = await mountPage();

    await find(wrapper, 'delivery-toggle').trigger('click');
    const shown = find(wrapper, 'delivery-content');
    expect(shown.find('img').exists()).toBe(false);
    expect(shown.find('a').attributes()).toMatchObject({
      href: 'https://evil.example/x.png?d=segredo',
      rel: 'noreferrer noopener nofollow',
    });
    expect(shown.find('a').text()).toBe('banner');
  });

  it('offers to switch the general agent on, only to administrators', async () => {
    CrmAiDeliveriesAPI.get.mockResolvedValue(
      answer([], { general_agent_on: false, budget_cents: null })
    );
    const wrapper = await mountPage();
    expect(find(wrapper, 'general-agent-turn-on').exists()).toBe(true);
    expect(find(wrapper, 'general-agent-talk').exists()).toBe(false);
    expect(find(wrapper, 'deliveries-empty').exists()).toBe(true);
    expect(find(wrapper, 'deliveries-spent').text()).toContain('sem limite');

    mocks.isAdmin = false;
    const other = await mountPage();
    expect(find(other, 'general-agent-turn-on').exists()).toBe(false);
    expect(find(other, 'general-agent-admin-only').exists()).toBe(true);
  });

  it('reads again while an agent is writing', async () => {
    vi.useFakeTimers();
    CrmAiDeliveriesAPI.get
      .mockResolvedValueOnce(
        answer([delivery(1, { status: 'running', content: '' })])
      )
      .mockResolvedValue(answer([delivery(1)]));
    const wrapper = await mountPage();
    expect(find(wrapper, 'delivery-status').text()).toBe('Escrevendo');

    await vi.advanceTimersByTimeAsync(5000);
    expect(find(wrapper, 'delivery-status').text()).toBe('Pronta');

    await vi.advanceTimersByTimeAsync(20000);
    expect(CrmAiDeliveriesAPI.get).toHaveBeenCalledTimes(2);
  });

  it('says why one failed and asks again', async () => {
    CrmAiDeliveriesAPI.get.mockResolvedValue(
      answer([
        delivery(1, {
          status: 'failed',
          content: '',
          error_code: 'provider_missing',
        }),
      ])
    );
    CrmAiDeliveriesAPI.retry.mockResolvedValue({ data: delivery(1) });
    const wrapper = await mountPage();
    expect(wrapper.text()).toContain('Falta a chave de IA');

    await find(wrapper, 'delivery-retry').trigger('click');
    await flushPromises();

    expect(CrmAiDeliveriesAPI.retry).toHaveBeenCalledWith(1);
    expect(find(wrapper, 'delivery-status').text()).toBe('Pronta');
  });

  it('deletes only after the confirmation', async () => {
    CrmAiDeliveriesAPI.delete.mockResolvedValue({});
    const wrapper = await mountPage();

    await find(wrapper, 'delivery-delete').trigger('click');
    expect(CrmAiDeliveriesAPI.delete).not.toHaveBeenCalled();

    await find(wrapper, 'confirm').trigger('click');
    await flushPromises();

    expect(CrmAiDeliveriesAPI.delete).toHaveBeenCalledWith(1);
    expect(find(wrapper, 'delivery').exists()).toBe(false);
  });

  it('loads older deliveries on request', async () => {
    CrmAiDeliveriesAPI.get
      .mockResolvedValueOnce(answer([delivery(2)], { count: 2 }))
      .mockResolvedValueOnce(answer([delivery(1)], { count: 2 }));
    const wrapper = await mountPage();

    await find(wrapper, 'deliveries-more').trigger('click');
    await flushPromises();

    expect(CrmAiDeliveriesAPI.get).toHaveBeenLastCalledWith(2);
    expect(wrapper.findAll('[data-testid="delivery"]')).toHaveLength(2);
    expect(find(wrapper, 'deliveries-more').exists()).toBe(false);
  });
});
