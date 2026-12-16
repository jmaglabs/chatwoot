import { reactive } from 'vue';
import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { useAlert } from 'dashboard/composables';
import { ROUTES, SETTINGS_SECTIONS } from '../helpers/constants';
import FunnelSettingsPage from './FunnelSettingsPage.vue';

const push = vi.fn();
const route = reactive({ name: 'crm_funnel_settings', params: {}, query: {} });

vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
vi.mock('dashboard/api/crmFunnels', () => ({ default: { show: vi.fn() } }));
vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: vi.fn() }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    route,
    accountScopedRoute: (name, params = {}) => ({
      name,
      params: { accountId: 1, ...params },
    }),
  }),
}));

enableAutoUnmount(afterEach);

const FUNNEL = { id: 7, name: 'Vendas', stages: [] };

const sectionStub = name => ({
  name,
  props: ['funnel'],
  emits: ['updated'],
  template: `<div data-stub="${name}">{{ funnel.name }}</div>`,
});

const STUBS = {
  GeneralSection: sectionStub('GeneralSection'),
  StagesSection: sectionStub('StagesSection'),
  MembersSection: sectionStub('MembersSection'),
  InboxesSection: sectionStub('InboxesSection'),
  AutomationsSection: sectionStub('AutomationsSection'),
  RoutesSection: sectionStub('RoutesSection'),
  DangerZoneSection: sectionStub('DangerZoneSection'),
};

const mountPage = () =>
  mount(FunnelSettingsPage, {
    attachTo: document.body,
    global: { stubs: STUBS },
  });

describe('FunnelSettingsPage', () => {
  let scrollIntoView;

  beforeEach(() => {
    route.params = { accountId: 1, funnelId: '7' };
    route.query = {};
    scrollIntoView = vi.fn();
    Element.prototype.scrollIntoView = scrollIntoView;
    CrmFunnelsAPI.show.mockResolvedValue({ data: FUNNEL });
  });

  afterEach(() => vi.clearAllMocks());

  it('shows every section on one page, in order, with no tabs', async () => {
    const wrapper = mountPage();
    await flushPromises();

    const sections = wrapper.findAll('section[data-section]');
    expect(sections.map(s => s.attributes('data-section'))).toEqual(
      SETTINGS_SECTIONS
    );
    expect(SETTINGS_SECTIONS[SETTINGS_SECTIONS.length - 1]).toBe('danger');
    expect(wrapper.find('[role="tablist"]').exists()).toBe(false);
    expect(wrapper.find('h1').text()).toBe('Vendas');
    expect(wrapper.text()).toContain('CRM_FUNNELS.SETTINGS.DANGER_ZONE');
    expect(scrollIntoView).not.toHaveBeenCalled();
  });

  it('scrolls to the section of an old ?section= link', async () => {
    route.query = { section: 'inboxes' };
    mountPage();
    await flushPromises();

    expect(scrollIntoView).toHaveBeenCalledTimes(1);
    expect(scrollIntoView.mock.instances[0].id).toBe(
      'crm-funnel-settings-inboxes'
    );
  });

  it('ignores an unknown section in the link', async () => {
    route.query = { section: 'nope' };
    mountPage();
    await flushPromises();

    expect(scrollIntoView).not.toHaveBeenCalled();
  });

  it('keeps changes from one section for the others', async () => {
    const wrapper = mountPage();
    await flushPromises();

    wrapper
      .findComponent({ name: 'GeneralSection' })
      .vm.$emit('updated', { name: 'Vendas B2B' });
    await flushPromises();

    expect(wrapper.find('h1').text()).toBe('Vendas B2B');
    expect(wrapper.find('[data-stub="StagesSection"]').text()).toBe(
      'Vendas B2B'
    );
  });

  it('copies the funnel ID and goes back to the board', async () => {
    const wrapper = mountPage();
    await flushPromises();

    await wrapper
      .find('header button[type="button"]:last-child')
      .trigger('click');
    await flushPromises();
    expect(copyTextToClipboard).toHaveBeenCalledWith('7');
    expect(useAlert).toHaveBeenCalledWith('CRM_FUNNELS.SETTINGS.ID_COPIED');

    await wrapper.find('header button').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: ROUTES.BOARD,
      params: { accountId: 1, funnelId: 7 },
    });
  });

  it('offers a retry when the funnel cannot be loaded', async () => {
    CrmFunnelsAPI.show.mockRejectedValueOnce(new Error('boom'));
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'CRM_FUNNELS.SETTINGS.LOAD_ERROR'
    );
    expect(wrapper.findAll('section[data-section]')).toHaveLength(0);
  });
});
