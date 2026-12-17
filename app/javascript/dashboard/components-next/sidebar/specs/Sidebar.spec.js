import { flushPromises, shallowMount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import { ref } from 'vue';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useUISettings } from 'dashboard/composables/useUISettings';
import Sidebar from '../Sidebar.vue';

vi.mock('dashboard/composables/usePolicy');
vi.mock('dashboard/composables/useUISettings');

const ADMIN = ['administrator'];
const REPORTS = ['administrator', 'report_manage'];
const EVERYONE = ['administrator', 'agent'];

// Every route the sidebar links to, with the permissions that matter here.
const ROUTES = {
  home: EVERYONE,
  conversation_mentions: EVERYONE,
  conversation_participating: EVERYONE,
  conversation_unattended: EVERYONE,
  inbox_view: EVERYONE,
  webmail_dashboard: EVERYONE,
  crm_radar: EVERYONE,
  canned_list: EVERYONE,
  crm_funnels: EVERYONE,
  contacts_dashboard_index: EVERYONE,
  contacts_dashboard_active: EVERYONE,
  crm_reminders: EVERYONE,
  crm_ai_agents_index: ADMIN,
  crm_followups: ADMIN,
  crm_cases: EVERYONE,
  settings_inbox_list: ADMIN,
  settings_integrations_webhook: ADMIN,
  portals_articles_index: ADMIN,
  portals_categories_index: ADMIN,
  portals_locales_index: ADMIN,
  portals_settings_index: ADMIN,
  account_overview_reports: REPORTS,
  csat_reports: REPORTS,
};

const page = { template: '<div />' };
const buildRouter = () =>
  createRouter({
    history: createMemoryHistory(),
    routes: [
      { path: '/', component: page },
      {
        path: '/app/accounts/:accountId/hub/:hub',
        name: 'nav_hub',
        meta: { permissions: [...EVERYONE, 'custom_role'] },
        component: page,
      },
      {
        path: '/app/accounts/:accountId/portals/:navigationPath',
        name: 'portals_index',
        component: page,
      },
      ...Object.entries(ROUTES).map(([name, permissions]) => ({
        path: `/app/accounts/:accountId/${name}`,
        name,
        meta: { permissions },
        component: page,
      })),
    ],
  });

const buildStore = role =>
  createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getCurrentUserID: () => 2,
      getCurrentRole: () => role,
      'accounts/isFeatureEnabledonAccount': () => () => false,
      'accounts/isRTL': () => false,
      'globalConfig/isACustomBrandedInstance': () => false,
      'conversationUnreadCounts/getAllUnreadCount': () => 0,
      'conversationUnreadCounts/getFolderUnreadCount': () => () => 0,
      'conversationUnreadCounts/getInboxUnreadCount': () => () => 0,
      'conversationUnreadCounts/getLabelUnreadCount': () => () => 0,
      'conversationUnreadCounts/getMentionsUnreadCount': () => 0,
      'conversationUnreadCounts/getParticipatingUnreadCount': () => 0,
      'conversationUnreadCounts/getTeamUnreadCount': () => () => 0,
      'conversationUnreadCounts/getUnattendedUnreadCount': () => 0,
      'customViews/getContactCustomViews': () => [],
      'customViews/getConversationCustomViews': () => [],
      'inboxes/getInboxes': () => [],
      'labels/getLabelsOnSidebar': () => [],
      'sidebarSortPreferences/getSectionSort': () => () => undefined,
      'teams/getMyTeams': () => [],
    },
  });

const SidebarSectionStub = {
  name: 'SidebarSection',
  props: ['name', 'label', 'isFolded'],
  emits: ['toggle'],
  template: '<li :data-section="name"><slot /></li>',
};
const SidebarGroupStub = {
  name: 'SidebarGroup',
  props: ['name', 'label', 'icon', 'to', 'activeOn', 'children', 'getterKeys'],
  template: '<i :data-item="name" />',
};

let updateUISettings;
const mountSidebar = async ({ role = 'administrator', folded = [] } = {}) => {
  usePolicy.mockReturnValue({
    shouldShow: (_flag, permissions) =>
      !permissions.length || permissions.includes(role),
  });
  updateUISettings = vi.fn();
  useUISettings.mockReturnValue({
    uiSettings: ref({ sidebar_folded_sections: folded }),
    updateUISettings,
  });
  const router = buildRouter();
  await router.push('/');
  await router.isReady();
  const store = buildStore(role);
  vi.spyOn(store, 'dispatch').mockResolvedValue();
  const wrapper = shallowMount(Sidebar, {
    global: {
      plugins: [router, store],
      stubs: {
        SidebarSection: SidebarSectionStub,
        SidebarGroup: SidebarGroupStub,
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const sectionNames = wrapper =>
  wrapper.findAll('[data-section]').map(s => s.attributes('data-section'));
const itemsOf = (wrapper, section) =>
  wrapper
    .find(`[data-section="${section}"]`)
    .findAll('[data-item]')
    .map(i => i.attributes('data-item'));
const groupNamed = (wrapper, name) =>
  wrapper
    .findAllComponents(SidebarGroupStub)
    .find(group => group.props('name') === name);

describe('Sidebar sections', () => {
  it('groups the daily screens by goal, in order', async () => {
    const wrapper = await mountSidebar();
    expect(sectionNames(wrapper)).toEqual([
      'service',
      'crm',
      'ai',
      'channels',
      'analysis',
    ]);
    expect(itemsOf(wrapper, 'service')).toEqual([
      'Conversation',
      'Inbox',
      'Webmail',
      'CRM Radar',
      'Canned Responses',
    ]);
    expect(itemsOf(wrapper, 'crm')).toEqual([
      'CRM Funnels',
      'Contacts',
      'CRM Reminders',
      'See all crm',
    ]);
    expect(itemsOf(wrapper, 'ai')).toEqual([
      'CRM AI Agents',
      'CRM Followups',
      'CRM Cases',
      'See all ai',
    ]);
    expect(itemsOf(wrapper, 'channels')).toEqual([
      'Connections',
      'Webhooks',
      'Portals',
    ]);
    expect(itemsOf(wrapper, 'analysis')).toEqual([
      'Performance',
      'Satisfaction',
      'See all analysis',
    ]);
  });

  it('keeps settings out of the sections, in the footer', async () => {
    const wrapper = await mountSidebar();
    const settings = groupNamed(wrapper, 'Settings');
    expect(settings.props('to')).toMatchObject({
      name: 'nav_hub',
      params: { hub: 'settings' },
    });
    expect(wrapper.find('[data-section] [data-item="Settings"]').exists()).toBe(
      false
    );
  });

  it('hides a section with no screen the user may open', async () => {
    const wrapper = await mountSidebar({ role: 'agent' });
    expect(sectionNames(wrapper)).toEqual(['service', 'crm', 'ai']);
    expect(itemsOf(wrapper, 'ai')).toEqual(['CRM Cases', 'See all ai']);
  });

  it('gives an agent the daily screens and the settings hub, nothing of admin', async () => {
    const wrapper = await mountSidebar({ role: 'agent' });
    expect(itemsOf(wrapper, 'service')).toEqual([
      'Conversation',
      'Inbox',
      'Webmail',
      'CRM Radar',
      'Canned Responses',
    ]);
    expect(itemsOf(wrapper, 'crm')).toEqual([
      'CRM Funnels',
      'Contacts',
      'CRM Reminders',
      'See all crm',
    ]);
    const items = wrapper
      .findAll('[data-section] [data-item]')
      .map(i => i.attributes('data-item'));
    ['CRM AI Agents', 'CRM Followups', 'Connections', 'Webhooks', 'Portals']
      .concat(['Performance', 'Satisfaction', 'See all analysis'])
      .forEach(name => expect(items).not.toContain(name));
    // The settings hub opens for agents (profile and the cards they may use).
    expect(groupNamed(wrapper, 'Settings')).toBeTruthy();
  });

  it('lights "See all" only on screens without their own entry', async () => {
    const wrapper = await mountSidebar();
    const crm = groupNamed(wrapper, 'See all crm').props('activeOn');
    expect(crm).toContain('leads_dashboard_index');
    expect(crm).toContain('companies_dashboard_show');
    expect(crm).not.toContain('crm_funnels');
    expect(crm).not.toContain('contacts_dashboard_index');

    const settings = groupNamed(wrapper, 'Settings').props('activeOn');
    expect(settings).toContain('agent_list');
    expect(settings).toContain('settings_teams_edit');
    expect(settings).not.toContain('settings_inbox_list');
    expect(settings).not.toContain('canned_list');
    // Labels belong to CRM: only one entry lights up.
    expect(settings).not.toContain('labels_list');
  });

  it('saves which sections are folded', async () => {
    const wrapper = await mountSidebar({ folded: ['crm'] });
    const sections = wrapper.findAllComponents(SidebarSectionStub);
    expect(
      sections.find(s => s.props('name') === 'crm').props('isFolded')
    ).toBe(true);
    sections.find(s => s.props('name') === 'ai').vm.$emit('toggle', 'ai');
    expect(updateUISettings).toHaveBeenCalledWith({
      sidebar_folded_sections: ['crm', 'ai'],
    });
    sections.find(s => s.props('name') === 'crm').vm.$emit('toggle', 'crm');
    expect(updateUISettings).toHaveBeenLastCalledWith({
      sidebar_folded_sections: [],
    });
  });
});
