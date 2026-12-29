// The settings hub no longer repeats what has another menu (user's request,
// 21/12). This walks the real routes that left it, with the real permissions
// and resources, and proves whoever may open a screen still has a way to it:
// an item of the sidebar, or a card of a "See all in ..." link they can see.
import { flushPromises, mount, shallowMount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import { ref } from 'vue';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { ACCOUNT_MODULE_FLAGS } from 'dashboard/featureFlags';
import { NAV_HUB_ITEMS } from 'dashboard/helper/navigationHubs';
import NavHub from 'dashboard/routes/dashboard/navHub/NavHub.vue';
import dashboard from 'dashboard/routes/dashboard/dashboard.routes';
import Sidebar from '../Sidebar.vue';

vi.mock('dashboard/composables/usePolicy');
vi.mock('dashboard/composables/useUISettings');
// BackButton imports the router, which imports these routes back.
vi.mock('dashboard/routes/index', () => ({ default: {} }));
vi.mock('dashboard/api/crmAiAudit', () => ({
  default: { mySummary: vi.fn(async () => ({ data: { shared: false } })) },
}));

const REMOVED = {
  service: [
    'assignment_policy_index',
    'labels_list',
    'automation_list',
    'macros_wrapper',
    'conversation_workflow_index',
    'canned_list',
    'settings_templates',
  ],
  crm: [
    'attributes_list',
    'settings_data_imports',
    'meta_capi_settings',
    'google_ads_settings',
  ],
  ai: ['settings_ai', 'agent_bots'],
  analysis: ['activity_log', 'activity_log_ratings'],
  channels: ['settings_inbox_list', 'settings_whatsapp_flows'],
};
const REMOVED_ROUTES = Object.values(REMOVED).flat();

const MODULES_OFF = {
  none: [],
  'AI agents and chatbots': ['ai_agents', 'chatbots'],
  reports: ACCOUNT_MODULE_FLAGS.filter(flag => flag.includes('report')),
  CRM: ACCOUNT_MODULE_FLAGS.filter(flag => flag.startsWith('crm')),
  every: ACCOUNT_MODULE_FLAGS,
};

// What the server sends for each role: a custom one brings its own keys.
const ROLES = {
  administrator: ['administrator'],
  agent: ['agent'],
  'a reports role': ['report_manage', 'custom_role'],
  'a contacts role': ['contact_view', 'custom_role'],
  'a settings and AI role': [
    'campaign_manage',
    'template_manage',
    'ai_agent_manage',
    'team_manage',
    'label_manage',
    'custom_attribute_manage',
    'automation_manage',
    'social_manage',
    'custom_role',
  ],
};

const policyOf = (role, off) => (flag, permissions, installationTypes) =>
  !(ACCOUNT_MODULE_FLAGS.includes(flag) && off.includes(flag)) &&
  (!permissions?.length ||
    permissions.some(one => ROLES[role].includes(one))) &&
  (!installationTypes?.length || installationTypes.includes('community'));

const buildStore = role => {
  const getters = {
    getCurrentAccountId: () => 1,
    getCurrentUserID: () => 2,
    getCurrentRole: () =>
      ROLES[role].includes('custom_role') ? 'custom_role' : role,
    'accounts/isFeatureEnabledonAccount': () => () => false,
    'accounts/isRTL': () => false,
    'globalConfig/isACustomBrandedInstance': () => false,
    'globalConfig/get': () => ({}),
    'sidebarSortPreferences/getSectionSort': () => () => undefined,
  };
  ['Inbox', 'Label', 'Team', 'Folder'].forEach(name => {
    getters[`conversationUnreadCounts/get${name}UnreadCount`] = () => () => 0;
  });
  ['All', 'Mentions', 'Participating', 'Unattended'].forEach(name => {
    getters[`conversationUnreadCounts/get${name}UnreadCount`] = () => 0;
  });
  [
    'customViews/getContactCustomViews',
    'customViews/getConversationCustomViews',
    'inboxes/getInboxes',
    'labels/getConversationLabelsOnSidebar',
    'labels/getContactLabelsOnSidebar',
    'teams/getMyTeams',
  ].forEach(name => {
    getters[name] = () => [];
  });
  return createStore({ getters });
};

const SidebarGroupStub = {
  name: 'SidebarGroup',
  props: ['name', 'label', 'icon', 'to', 'activeOn', 'children', 'getterKeys'],
  template: '<i />',
};

const mountAs = async (role, off) => {
  const allows = policyOf(role, off);
  usePolicy.mockReturnValue({
    shouldShow: allows,
    can: permission =>
      role === 'administrator' || ROLES[role].includes(permission),
  });
  useUISettings.mockReturnValue({
    uiSettings: ref({}),
    updateUISettings: vi.fn(),
  });
  const router = createRouter({
    history: createMemoryHistory(),
    routes: dashboard.routes,
  });
  await router.push('/app/accounts/1/hub/settings');
  const store = buildStore(role);
  vi.spyOn(store, 'dispatch').mockResolvedValue();
  const plugins = [router, store];
  const sidebar = shallowMount(Sidebar, {
    global: {
      plugins,
      stubs: {
        SidebarSection: { template: '<li><slot /></li>' },
        SidebarGroup: SidebarGroupStub,
      },
    },
  });
  await flushPromises();
  const items = sidebar
    .findAllComponents(SidebarGroupStub)
    .map(group => ({ ...group.props() }));
  sidebar.unmount();

  // The cards a "See all in ..." link opens, read from the page itself.
  const cardsOf = async hub => {
    await router.push(`/app/accounts/1/hub/${hub}`);
    const page = mount(NavHub, {
      global: {
        plugins,
        stubs: { Icon: true, CrmPageLayout: { template: '<p><slot /></p>' } },
      },
    });
    await flushPromises();
    return page
      .findAll('a:not([target])')
      .map(link => router.resolve(link.attributes('href')).name);
  };

  return { allows, router, items, cardsOf };
};

const leavesOf = item =>
  item.children ? item.children.flatMap(leavesOf) : [item];
const litBy = item => [
  item.to?.name,
  ...(item.activeOn || []),
  ...(item.children || []).flatMap(litBy),
];

describe('screens that left the settings hub', () => {
  it('leaves only what has no other menu', async () => {
    const { cardsOf } = await mountAs('administrator', []);
    expect(await cardsOf('settings')).toEqual([
      'profile_settings_index',
      'general_settings_index',
      'agent_list',
      'custom_roles_list',
      'settings_teams_list',
      'settings_payment_requests',
      'settings_integrations_webhook',
      'settings_applications',
      'settings_privacy',
    ]);
  });

  it('repeats no settings card in another hub nor in the sidebar', async () => {
    const { items } = await mountAs('administrator', []);
    const elsewhere = [
      ...NAV_HUB_ITEMS.filter(item => item.hub !== 'settings'),
      ...items.flatMap(leavesOf).map(item => ({ route: item.to?.name })),
    ].map(item => item.route);
    const settings = NAV_HUB_ITEMS.filter(
      item => item.hub === 'settings' && item.route
    );
    expect(settings.filter(i => elsewhere.includes(i.route))).toEqual([]);
  });

  const cases = Object.keys(ROLES).flatMap(role =>
    Object.keys(MODULES_OFF).map(off => [role, off])
  );
  it.each(cases)(
    'keeps a way to every screen for %s with %s off',
    async (role, off) => {
      const { allows, router, items, cardsOf } = await mountAs(
        role,
        MODULES_OFF[off]
      );
      const reachable = new Set(items.flatMap(leavesOf).map(i => i.to?.name));
      const hubs = items
        .filter(item => item.to?.name === 'nav_hub')
        .map(item => item.to.params.hub);
      // A "See all" link never opens an empty page.
      await hubs.reduce(async (previous, hub) => {
        await previous;
        const cards = await cardsOf(hub);
        if (hub !== 'settings') expect(cards.length).toBeGreaterThan(0);
        cards.forEach(name => reachable.add(name));
      }, Promise.resolve());

      const allowed = [...REMOVED_ROUTES, 'settings_integrations_webhook']
        .map(name => router.getRoutes().find(route => route.name === name))
        .filter(({ meta }) =>
          allows(meta.featureFlag, meta.permissions, meta.installationTypes)
        )
        .map(route => route.name);
      expect(allowed.filter(name => !reachable.has(name))).toEqual([]);
      if (role === 'administrator') {
        expect(allowed).toEqual(
          expect.arrayContaining(['settings_ai', 'activity_log'])
        );
      }
    }
  );

  it.each(Object.keys(MODULES_OFF))(
    'lights one entry, never two, on each of them with %s off',
    async off => {
      const { allows, router, items } = await mountAs(
        'administrator',
        MODULES_OFF[off]
      );
      // The detail pages too: every screen whose address starts with one of
      // them (forms of templates, connections, macros, imports...).
      const paths = [...REMOVED_ROUTES, 'settings_integrations_webhook'].map(
        name => router.getRoutes().find(route => route.name === name).path
      );
      const screens = router
        .getRoutes()
        .filter(
          route =>
            route.name &&
            !route.redirect &&
            paths.some(
              path => route.path === path || route.path.startsWith(`${path}/`)
            ) &&
            allows(route.meta.featureFlag, route.meta.permissions, [])
        )
        .map(route => route.name);
      const lit = screens.map(name => [
        name,
        items.filter(i => litBy(i).includes(name)).map(i => i.name),
      ]);
      expect(lit.filter(([, names]) => names.length !== 1)).toEqual([]);
      // Webhooks lights Settings (its own resource is off in "every").
      expect(Object.fromEntries(lit).settings_integrations_webhook).toEqual(
        off === 'every' ? undefined : ['Settings']
      );
    }
  );
});
