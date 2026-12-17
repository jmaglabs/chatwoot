import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import CrmLeadSourcesAPI from 'dashboard/api/crmLeadSources';
import { ROUTES } from '../helpers/constants';
import LeadSourcesPage from './LeadSourcesPage.vue';

const push = vi.fn();

vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));

vi.mock('dashboard/api/crmLeadSources', () => ({
  default: { get: vi.fn() },
}));

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params = {}) => ({
      name,
      params: { accountId: 1, ...params },
    }),
  }),
}));

vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<header><h1>{{ title }}</h1><p>{{ description }}</p><slot name="actions" /></header>',
  },
}));

enableAutoUnmount(afterEach);

const SOURCES = [
  {
    id: 5,
    name: 'Site',
    active: true,
    rules: [
      { id: 7, name: 'Site', active: true, funnel_name: 'Vendas' },
      { id: 8, name: 'Antiga', active: false, funnel_name: 'Vendas' },
    ],
    received_count: 3,
    last_received_at: '2026-12-15T12:00:00Z',
  },
  {
    id: 6,
    name: 'Landing page',
    active: false,
    rules: [],
    received_count: 0,
    last_received_at: null,
  },
];

const mountPage = () =>
  mount(LeadSourcesPage, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });

describe('LeadSourcesPage', () => {
  afterEach(() => vi.clearAllMocks());

  it('lists the sources with their state, each opening its own screen', async () => {
    CrmLeadSourcesAPI.get.mockResolvedValue({ data: { payload: SOURCES } });
    const wrapper = mountPage();
    await flushPromises();

    const items = wrapper.findAll('li');
    expect(items).toHaveLength(2);
    expect(items[0].text()).toContain('Site');
    expect(items[0].find('[data-active="true"]').text()).toBe(
      'CRM_LEAD_SOURCES.LIST.ACTIVE'
    );
    expect(items[1].find('[data-active="false"]').text()).toBe(
      'CRM_LEAD_SOURCES.LIST.INACTIVE'
    );
    expect(items[1].text()).toContain('CRM_LEAD_SOURCES.LIST.NEVER_RECEIVED');
    expect(items[0].findComponent(RouterLinkStub).props('to')).toEqual({
      name: ROUTES.LEAD_SOURCE,
      params: { accountId: 1, sourceId: 5 },
    });
  });

  it('shows the switched-on rules of each source or warns there is none', async () => {
    CrmLeadSourcesAPI.get.mockResolvedValue({ data: { payload: SOURCES } });
    const wrapper = mountPage();
    await flushPromises();

    const rules = wrapper.findAll('[data-field="rules"]');
    expect(rules[0].text()).toBe('CRM_LEAD_SOURCES.LIST.RULES');
    expect(rules[1].text()).toBe('CRM_LEAD_SOURCES.LIST.NO_RULE');
  });

  it('links back to the list of funnels', async () => {
    CrmLeadSourcesAPI.get.mockResolvedValue({ data: { payload: [] } });
    const wrapper = mountPage();
    await flushPromises();

    const back = wrapper.findComponent(RouterLinkStub);
    expect(back.text()).toBe('CRM_LEAD_SOURCES.LIST.BACK');
    expect(back.props('to')).toEqual({
      name: ROUTES.MANAGE,
      params: { accountId: 1 },
    });
  });

  it('says when there are no sources yet', async () => {
    CrmLeadSourcesAPI.get.mockResolvedValue({ data: { payload: [] } });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('CRM_LEAD_SOURCES.LIST.EMPTY');
  });

  it('offers to try again when loading fails', async () => {
    CrmLeadSourcesAPI.get.mockRejectedValueOnce(new Error('offline'));
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'CRM_LEAD_SOURCES.LIST.LOAD_ERROR'
    );

    CrmLeadSourcesAPI.get.mockResolvedValue({ data: { payload: SOURCES } });
    await wrapper
      .findAll('button')
      .find(button => button.text() === 'CRM_LEAD_SOURCES.RETRY')
      .trigger('click');
    await flushPromises();

    expect(wrapper.findAll('li')).toHaveLength(2);
  });

  it('opens the new source screen', async () => {
    CrmLeadSourcesAPI.get.mockResolvedValue({ data: { payload: [] } });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper
      .findAll('button')
      .find(button => button.text() === 'CRM_LEAD_SOURCES.LIST.CREATE')
      .trigger('click');

    expect(push).toHaveBeenCalledWith({
      name: ROUTES.LEAD_SOURCE_NEW,
      params: { accountId: 1 },
    });
  });
});
