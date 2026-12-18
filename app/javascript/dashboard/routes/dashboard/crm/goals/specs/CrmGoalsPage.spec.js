import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmGoalsAPI from 'dashboard/api/crmGoals';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import CrmGoalsPage from '../CrmGoalsPage.vue';

withFullI18n('pt_BR');

const role = ref('administrator');
const dispatch = vi.fn();

vi.mock('vuex', () => ({ useStore: () => ({ dispatch }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: key =>
    key === 'getCurrentRole'
      ? role
      : ref([{ id: 7, name: 'Ana Lima', available_name: 'Ana' }]),
}));
vi.mock('dashboard/api/crmGoals', () => ({
  default: {
    progress: vi.fn(),
    create: vi.fn(),
    update: vi.fn(),
    delete: vi.fn(),
  },
}));
vi.mock('dashboard/api/crmFunnels', () => ({ default: { get: vi.fn() } }));
vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<main><h1>{{ title }}</h1><p>{{ description }}</p><slot name="actions" /><slot /></main>',
  },
}));

const goalsOf = (count, value) => ({
  won_count: count,
  won_value: value,
});

const progressAnswer = (extra = {}) => ({
  data: {
    month: '2026-12',
    funnel_id: null,
    timezone: 'America/Sao_Paulo',
    team: {
      won_count: 3,
      won_value_cents: 200000,
      goals: goalsOf(null, { id: 90, target: 400000, percent: 50 }),
    },
    sellers: [
      {
        user: { id: 7, name: 'Ana Lima', available_name: 'Ana' },
        won_count: 2,
        won_value_cents: 150000,
        goals: goalsOf({ id: 91, target: 4, percent: 50 }, null),
      },
    ],
    ...extra,
  },
});

const mountPage = () =>
  mount(CrmGoalsPage, { global: { stubs: { Spinner: true } } });

const rows = wrapper => wrapper.findAll('[data-testid="crm-goal-row"]');

describe('CrmGoalsPage', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(new Date(2026, 11, 18, 10));
    role.value = 'administrator';
    dispatch.mockReset();
    Object.values(CrmGoalsAPI).forEach(mock => mock.mockReset());
    CrmFunnelsAPI.get.mockReset();
    CrmFunnelsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 3, name: 'Vendas' }] },
    });
    CrmGoalsAPI.progress.mockResolvedValue(progressAnswer());
  });

  afterEach(() => vi.useRealTimers());

  it('shows the team first, then each seller against their goals', async () => {
    const wrapper = mountPage();
    await flushPromises();

    expect(CrmGoalsAPI.progress).toHaveBeenCalledWith({
      month: null,
      funnelId: null,
    });
    expect(wrapper.find('[data-testid="crm-goal-month"]').text()).toBe(
      'dezembro de 2026'
    );
    const [team, ana] = rows(wrapper);
    expect(team.text()).toContain('Equipe toda');
    expect(team.find('[data-testid="crm-goal-won_value"]').text()).toMatch(
      /R\$\s2\.000,00 de R\$\s4\.000,00/
    );
    expect(team.find('[data-testid="crm-goal-won_count"]').text()).toContain(
      'Sem meta'
    );
    expect(ana.text()).toContain('Ana');
    expect(ana.find('[data-testid="crm-goal-won_count"]').text()).toContain(
      '2 de 4'
    );
    expect(ana.find('[data-testid="crm-goal-percent"]').text()).toBe('50%');
    expect(dispatch).toHaveBeenCalledWith('agents/get');
  });

  it('starts on the month of the account timezone, not the browser clock', async () => {
    // Browser already in January; the account (server) is still in December.
    vi.setSystemTime(new Date(2027, 0, 1, 1));
    const wrapper = mountPage();
    await flushPromises();

    expect(CrmGoalsAPI.progress).toHaveBeenCalledTimes(1);
    expect(wrapper.find('[data-testid="crm-goal-month"]').text()).toBe(
      'dezembro de 2026'
    );

    await wrapper.find('[data-testid="crm-goal-prev-month"]').trigger('click');
    await flushPromises();
    expect(CrmGoalsAPI.progress).toHaveBeenLastCalledWith({
      month: '2026-11',
      funnelId: null,
    });
  });

  it('changes month and funnel', async () => {
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-testid="crm-goal-next-month"]').trigger('click');
    await flushPromises();
    expect(CrmGoalsAPI.progress).toHaveBeenLastCalledWith({
      month: '2027-01',
      funnelId: null,
    });

    await wrapper.find('select').setValue('3');
    await flushPromises();
    expect(CrmGoalsAPI.progress).toHaveBeenLastCalledWith({
      month: '2027-01',
      funnelId: 3,
    });
  });

  it('lets administrators create a goal from a row and reloads', async () => {
    CrmGoalsAPI.create.mockResolvedValue({ data: {} });
    const wrapper = mountPage();
    await flushPromises();

    await rows(wrapper)[1]
      .find('[data-testid="crm-goal-set"]')
      .trigger('click');
    const form = wrapper.find('[data-testid="crm-goal-form"]');
    expect(form.exists()).toBe(true);
    await wrapper.find('#crm-goal-target').setValue('1.500,00');
    await form.trigger('submit');
    await flushPromises();

    expect(CrmGoalsAPI.create).toHaveBeenCalledWith({
      month: '2026-12',
      user_id: 7,
      funnel_id: null,
      metric: 'won_value',
      target: 150000,
    });
    expect(wrapper.find('[data-testid="crm-goal-form"]').exists()).toBe(false);
    expect(CrmGoalsAPI.progress).toHaveBeenCalledTimes(2);
  });

  it('shows the API message when the goal is refused', async () => {
    CrmGoalsAPI.create.mockRejectedValue({
      response: {
        data: {
          message: 'Já existe uma meta para este vendedor, funil e mês.',
        },
      },
    });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-testid="crm-goal-new"]').trigger('click');
    await wrapper.find('#crm-goal-target').setValue('10');
    await wrapper.find('[data-testid="crm-goal-form"]').trigger('submit');
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'Já existe uma meta para este vendedor, funil e mês.'
    );
  });

  it('deletes a goal only after confirming', async () => {
    CrmGoalsAPI.delete.mockResolvedValue({});
    const wrapper = mountPage();
    await flushPromises();

    await rows(wrapper)[1]
      .find('[data-testid="crm-goal-delete"]')
      .trigger('click');
    expect(CrmGoalsAPI.delete).not.toHaveBeenCalled();
    await rows(wrapper)[1]
      .find('[data-testid="crm-goal-confirm-delete"]')
      .trigger('click');
    await flushPromises();

    expect(CrmGoalsAPI.delete).toHaveBeenCalledWith(91);
  });

  it('gives agents a read-only view without loading the agent list', async () => {
    role.value = 'agent';
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-testid="crm-goal-new"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="crm-goal-edit"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="crm-goal-set"]').exists()).toBe(false);
    expect(dispatch).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('Sua meta do mês');
  });

  it('tells when no seller has a goal or a win yet', async () => {
    CrmGoalsAPI.progress.mockResolvedValue(progressAnswer({ sellers: [] }));
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-testid="crm-goals-empty"]').exists()).toBe(true);
    expect(rows(wrapper)).toHaveLength(1);
  });

  it('offers to try again when loading fails', async () => {
    CrmGoalsAPI.progress.mockRejectedValueOnce(new Error('offline'));
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('Não foi possível carregar as metas.');
    await wrapper
      .findAll('button')
      .find(button => button.text() === 'Tentar de novo')
      .trigger('click');
    await flushPromises();
    expect(rows(wrapper)).toHaveLength(2);
  });
});
