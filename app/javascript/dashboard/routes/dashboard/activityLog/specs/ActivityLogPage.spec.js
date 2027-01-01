import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import { reactive, ref } from 'vue';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import ActivityLogAPI from 'dashboard/api/activityLog';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import { AiTeamActivitiesAPI } from 'dashboard/api/crmAiTeam';
import ActivityLogPage from '../ActivityLogPage.vue';

withFullI18n('pt_BR');
enableAutoUnmount(afterEach);

const state = vi.hoisted(() => ({ hasAi: true, isAdmin: true }));
const route = reactive({ name: 'activity_log', query: {} });
vi.mock('vue-router', async original => ({
  ...(await original()),
  useRoute: () => route,
  useRouter: () => ({
    replace: ({ query }) => {
      route.query = query;
    },
    push: ({ name, query }) => Object.assign(route, { name, query }),
  }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query = {}) => ({ name, params, query }),
    isCloudFeatureEnabled: () => state.hasAi,
  }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: ref(state.isAdmin) }),
}));
vi.mock('dashboard/api/crmAiTeam', () => ({
  AiTeamActivitiesAPI: { list: vi.fn(), approve: vi.fn(), reject: vi.fn() },
}));
vi.mock('dashboard/api/activityLog', () => ({ default: { list: vi.fn() } }));
vi.mock('dashboard/api/crmAiAudit', () => ({ default: { reviews: vi.fn() } }));
vi.mock('../../crm/components/CrmPageLayout.vue', () => ({
  default: {
    props: ['title'],
    template: '<div><h1>{{ title }}</h1><slot /></div>',
  },
}));

const authors = {
  people: [{ id: 4, name: 'Ana Exemplo' }],
  agents: [{ id: 9, name: 'Agente de Vendas' }],
};
const sent = (id, at) => ({
  id,
  type: 'service',
  kind: 'message_sent',
  at,
  actor: { type: 'person', id: 4, name: 'Ana Exemplo' },
  data: { conversation_id: id, contact_name: 'Cliente', inbox_name: 'Loja' },
});
const page = (payload, meta = {}) => ({
  data: { payload, meta: { next_cursor: null, authors, ...meta } },
});
const rating = {
  id: 55,
  channel: 'call',
  date: '2026-12-28',
  status: 'rated',
  score: 8.9,
  handled_by: 'human',
  agent_name: 'Ana Exemplo',
  summary: 'Atendimento cordial.',
  contact_name: 'Cliente Exemplo',
  inbox_name: 'Loja',
  conversation_id: null,
};

const mountPage = async () => {
  const wrapper = mount(ActivityLogPage, {
    global: {
      plugins: [
        createStore({
          getters: {
            'agents/getAgents': () => [],
            'customRole/getCustomRoles': () => [],
          },
          actions: {
            'agents/get': () => {},
            'customRole/getCustomRole': () => {},
          },
        }),
      ],
      stubs: { RouterLink: RouterLinkStub, Spinner: true },
    },
  });
  await flushPromises();
  return wrapper;
};
const all = (wrapper, id) => wrapper.findAll(`[data-testid="${id}"]`);
const choose = async (wrapper, id, value) => {
  await wrapper.get(`[data-testid="${id}"] select`).setValue(value);
  await flushPromises();
};
const lastParams = api => api.mock.calls.at(-1)[0];

describe('Registro de atividades', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    Object.assign(route, { name: 'activity_log', query: {} });
    state.hasAi = true;
    state.isAdmin = true;
    AiTeamActivitiesAPI.list.mockResolvedValue({
      data: { payload: [], next_page: null },
    });
    ActivityLogAPI.list.mockResolvedValue(
      page([sent(2, '2026-12-28T15:00:00Z'), sent(1, '2026-12-27T15:00:00Z')])
    );
    CrmAiAuditAPI.reviews.mockResolvedValue({
      data: {
        payload: [rating],
        meta: { count: 1, average: 8.9, page: 1, pages: 2, authors },
      },
    });
  });

  it('shows everything by day and links each line', async () => {
    const wrapper = await mountPage();
    expect(all(wrapper, 'activity-day')).toHaveLength(2);
    expect(all(wrapper, 'activity-row')).toHaveLength(2);
    expect(wrapper.text()).toContain('Enviou uma mensagem ao cliente');
    expect(
      wrapper.findAllComponents(RouterLinkStub)[0].props('to')
    ).toMatchObject({ name: 'inbox_conversation' });
    expect(all(wrapper, 'activity-end')).toHaveLength(1);
  });

  it('filters by one person or one AI agent of the account', async () => {
    const wrapper = await mountPage();
    await choose(wrapper, 'filter-who', 'agente-9');
    expect(route.query).toEqual({ quem: 'agente-9' });
    expect(lastParams(ActivityLogAPI.list).who).toBe('agent-9');
    await wrapper.get('[data-testid="filter-clear"]').trigger('click');
    expect(route.query).toEqual({});
  });

  it('loads what is older after the last line, without repeating one', async () => {
    ActivityLogAPI.list.mockResolvedValueOnce(
      page([sent(2, '2026-12-28T15:00:00Z')], { next_cursor: 'abc' })
    );
    const wrapper = await mountPage();
    await wrapper.get('[data-testid="activity-more"]').trigger('click');
    await flushPromises();
    expect(lastParams(ActivityLogAPI.list).cursor).toBe('abc');
    expect(all(wrapper, 'activity-row')).toHaveLength(2);
    expect(all(wrapper, 'activity-more')).toHaveLength(0);
  });

  it('keeps the lines and offers to try again when the next ones fail', async () => {
    ActivityLogAPI.list.mockResolvedValueOnce(
      page([sent(2, '2026-12-28T15:00:00Z')], { next_cursor: 'abc' })
    );
    const wrapper = await mountPage();
    ActivityLogAPI.list.mockRejectedValueOnce(new Error('x'));
    await wrapper.get('[data-testid="activity-more"]').trigger('click');
    await flushPromises();
    expect(all(wrapper, 'activity-row')).toHaveLength(1);
    await wrapper.get('[data-testid="activity-error"] button').trigger('click');
    await flushPromises();
    expect(all(wrapper, 'activity-row')).toHaveLength(2);
  });

  it('opens the ratings at an address of their own and goes back to the rest', async () => {
    route.query = { quem: 'pessoa-4', tipo: 'configuracoes', busca: 'ana' };
    const wrapper = await mountPage();
    await choose(wrapper, 'filter-type', 'avaliacoes');
    expect(route).toEqual({
      name: 'activity_log_ratings',
      query: { quem: 'pessoa-4' },
    });
    expect(wrapper.get('h1').text()).toBe('Avaliações');

    await choose(wrapper, 'filter-score', 'baixa');
    await choose(wrapper, 'filter-type', 'vendas');
    expect(route).toEqual({
      name: 'activity_log',
      query: { quem: 'pessoa-4', tipo: 'vendas' },
    });
    expect(wrapper.get('h1').text()).toBe('Registro de atividades');
  });

  it('shows only what has a score, and why the others have none when asked', async () => {
    route.name = 'activity_log_ratings';
    const wrapper = await mountPage();
    expect(lastParams(CrmAiAuditAPI.reviews).score).toBe('rated');

    CrmAiAuditAPI.reviews.mockResolvedValue({
      data: {
        payload: [
          { ...rating, status: 'no_transcript', score: null, summary: null },
        ],
        meta: { count: 1, average: null, page: 1, pages: 1, authors },
      },
    });
    await choose(wrapper, 'filter-score', 'sem');
    expect(lastParams(CrmAiAuditAPI.reviews).score).toBe('unrated');
    expect(wrapper.get('[data-testid="rating-row"]').text()).toContain(
      'Esta ligação não tem transcrição nem gravação'
    );
    await choose(wrapper, 'filter-score', 'todas');
    expect(lastParams(CrmAiAuditAPI.reviews)).not.toHaveProperty('score');
    await wrapper.get('[data-testid="filter-clear"]').trigger('click');
    expect(route.query).toEqual({});
  });

  it('lists the ratings of calls and conversations', async () => {
    route.name = 'activity_log_ratings';
    const wrapper = await mountPage();
    expect(all(wrapper, 'rating-row')).toHaveLength(1);
    expect(wrapper.text()).toContain('Ligação · Cliente Exemplo');
    expect(wrapper.text()).toContain('Nota média 8,9');
    expect(
      wrapper
        .findAllComponents(RouterLinkStub)
        .find(link => link.attributes('data-testid') === 'rating-row')
        .props('to')
    ).toMatchObject({
      name: 'activity_log_rating',
      params: { reviewId: 55 },
    });

    await choose(wrapper, 'filter-channel', 'ligacoes');
    expect(lastParams(CrmAiAuditAPI.reviews)).toMatchObject({
      channel: 'call',
      page: 1,
    });
    await wrapper.get('[data-testid="ratings-next"]').trigger('click');
    await flushPromises();
    expect(lastParams(CrmAiAuditAPI.reviews).page).toBe(2);
  });

  it('has no ratings to pick when the account has no AI agents', async () => {
    state.hasAi = false;
    const wrapper = await mountPage();
    expect(wrapper.find('option[value="avaliacoes"]').exists()).toBe(false);
  });

  it('searches the settings after a pause', async () => {
    route.query = { tipo: 'configuracoes' };
    const wrapper = await mountPage();
    vi.useFakeTimers();
    await wrapper.get('[data-testid="filter-search"]').setValue('ana');
    await vi.advanceTimersByTimeAsync(600);
    vi.useRealTimers();
    expect(route.query).toEqual({ tipo: 'configuracoes', busca: 'ana' });
  });

  it('asks for right dates before it loads', async () => {
    route.query = { periodo: 'datas', de: '2026-12-10', ate: '2026-12-01' };
    const wrapper = await mountPage();
    expect(all(wrapper, 'period-invalid')).toHaveLength(1);
    expect(ActivityLogAPI.list).not.toHaveBeenCalled();
  });

  it('says when there is nothing', async () => {
    ActivityLogAPI.list.mockResolvedValue(page([]));
    const wrapper = await mountPage();
    expect(wrapper.text()).toContain('Nada foi feito neste período');
  });

  it('opens the Equipe de IA at its address, with filters of its own', async () => {
    route.query = { quem: 'pessoa-4', periodo: '7' };
    const wrapper = await mountPage();
    await choose(wrapper, 'filter-type', 'equipe');
    expect(route.name).toBe('activity_log_ai_team');
    // No period nor "Quem fez": the team list has all its history.
    expect(all(wrapper, 'filter-period')).toHaveLength(0);
    expect(all(wrapper, 'filter-who')).toHaveLength(0);
    expect(all(wrapper, 'filter-clear')).toHaveLength(0);

    await choose(wrapper, 'filter-agent', 'analyst');
    await choose(wrapper, 'filter-status', 'proposed');
    expect(route.query).toMatchObject({
      agente: 'analyst',
      situacao: 'proposed',
    });
    expect(lastParams(AiTeamActivitiesAPI.list)).toEqual({
      agent_kind: 'analyst',
      status: 'proposed',
      page: 1,
    });
    await wrapper.get('[data-testid="filter-clear"]').trigger('click');
    expect(route.query).toEqual({});

    await choose(wrapper, 'filter-type', 'vendas');
    expect(route).toMatchObject({
      name: 'activity_log',
      query: { tipo: 'vendas' },
    });
  });

  it('shows who is not an administrator only what they asked the team', async () => {
    state.isAdmin = false;
    route.name = 'activity_log_ai_team';
    const wrapper = await mountPage();
    expect(all(wrapper, 'filter-type')).toHaveLength(0);
    expect(all(wrapper, 'filter-agent')).toHaveLength(1);
    expect(AiTeamActivitiesAPI.list).toHaveBeenCalled();
    expect(ActivityLogAPI.list).not.toHaveBeenCalled();
    expect(CrmAiAuditAPI.reviews).not.toHaveBeenCalled();
  });
});
