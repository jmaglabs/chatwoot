import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import { ref } from 'vue';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import { ROUTES } from '../helpers/constants';
import FunnelsIndexPage from './FunnelsIndexPage.vue';

const mocks = vi.hoisted(() => ({ push: vi.fn(), role: null }));

vi.mock('vue-router', () => ({ useRouter: () => ({ push: mocks.push }) }));

vi.mock('dashboard/composables/store', async () => {
  const { ref: vueRef } = await import('vue');
  return { useMapGetter: () => vueRef(mocks.role) };
});

vi.mock('dashboard/api/crmFunnels', () => ({ default: { get: vi.fn() } }));

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params = {}) => ({
      name,
      params: { accountId: 1, ...params },
    }),
  }),
}));

vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<main><h1>{{ title }}</h1><div data-actions><slot name="actions" /></div><slot /></main>',
  },
}));

enableAutoUnmount(afterEach);

const FUNNELS = [
  {
    id: 3,
    name: 'Vendas',
    description: 'Novos negócios',
    stages: [{ id: 1 }, { id: 2 }, { id: 3 }],
    tasks_count: 12,
    open_tasks_count: 4,
  },
  {
    id: 4,
    name: 'Suporte',
    description: null,
    stages: [{ id: 5 }],
    tasks_count: 0,
    open_tasks_count: 0,
  },
];

const mountPage = () =>
  mount(FunnelsIndexPage, {
    global: {
      stubs: { RouterLink: RouterLinkStub },
    },
  });

describe('FunnelsIndexPage', () => {
  beforeEach(() => {
    mocks.role = 'administrator';
  });
  afterEach(() => vi.clearAllMocks());

  it('lists the funnels with stages and cards, each opening its own board', async () => {
    CrmFunnelsAPI.get.mockResolvedValue({ data: { payload: FUNNELS } });
    const wrapper = mountPage();
    await flushPromises();

    const items = wrapper.findAll('li[data-funnel-id]');
    expect(items).toHaveLength(2);
    expect(items[0].text()).toContain('Vendas');
    expect(items[0].text()).toContain('Novos negócios');
    expect(items[0].find('[data-funnel-stages]').text()).toContain(
      'CRM_FUNNELS.INDEX.STAGES_COUNT'
    );
    expect(items[1].text()).toContain('Suporte');

    const boardLinks = wrapper
      .findAllComponents(RouterLinkStub)
      .filter(link => link.props('to').name === ROUTES.BOARD);
    expect(boardLinks.map(link => link.props('to').params.funnelId)).toEqual([
      3, 4,
    ]);
  });

  it('never jumps to a board on its own', async () => {
    CrmFunnelsAPI.get.mockResolvedValue({ data: { payload: [FUNNELS[0]] } });
    mountPage();
    await flushPromises();

    expect(mocks.push).not.toHaveBeenCalled();
  });

  it('gives administrators create, manage and settings', async () => {
    CrmFunnelsAPI.get.mockResolvedValue({ data: { payload: FUNNELS } });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-funnel-create]').trigger('click');
    expect(mocks.push).toHaveBeenCalledWith({
      name: ROUTES.NEW,
      params: { accountId: 1 },
    });
    expect(wrapper.findAll('[data-funnel-settings]')).toHaveLength(2);
    const settings = wrapper
      .findAllComponents(RouterLinkStub)
      .filter(link => link.props('to').name === ROUTES.SETTINGS);
    expect(settings[0].props('to').params.funnelId).toBe(3);
  });

  it('shows agents only the list, without admin actions', async () => {
    mocks.role = 'agent';
    CrmFunnelsAPI.get.mockResolvedValue({ data: { payload: FUNNELS } });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.findAll('[data-funnel-open]')).toHaveLength(2);
    expect(wrapper.find('[data-funnel-create]').exists()).toBe(false);
    expect(wrapper.find('[data-funnel-settings]').exists()).toBe(false);
  });

  it('explains how to start when there are no funnels', async () => {
    CrmFunnelsAPI.get.mockResolvedValue({ data: { payload: [] } });
    const wrapper = mountPage();
    await flushPromises();
    expect(wrapper.find('[data-funnels-empty]').text()).toContain(
      'CRM_FUNNELS.INDEX.EMPTY_ADMIN_TITLE'
    );

    mocks.role = 'agent';
    const agentView = mountPage();
    await flushPromises();
    expect(agentView.find('[data-funnels-empty]').text()).toContain(
      'CRM_FUNNELS.INDEX.EMPTY_AGENT_TITLE'
    );
    expect(agentView.find('[data-funnel-create]').exists()).toBe(false);
  });

  it('reports a load failure and retries', async () => {
    mocks.role = 'agent';
    CrmFunnelsAPI.get.mockRejectedValueOnce(new Error('offline'));
    CrmFunnelsAPI.get.mockResolvedValueOnce({ data: { payload: FUNNELS } });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'CRM_FUNNELS.INDEX.LOAD_ERROR'
    );
    await wrapper.find('button').trigger('click');
    await flushPromises();
    expect(wrapper.findAll('li[data-funnel-id]')).toHaveLength(2);
  });
});
