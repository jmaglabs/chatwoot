// The settings hub does not repeat what has another menu (user's request,
// 21/12). This walks the real routes that left it, with the real permissions
// and resources, and proves whoever may open a screen still has a way to it:
// an item of the sidebar, or a card of a "See all in ..." link they can see.
// The social networks are another system: its menu sits on the rail, and its
// home lists every screen of it.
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
import SidebarAreaRail from '../SidebarAreaRail.vue';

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
  ],
  crm: [
    'attributes_list',
    'settings_data_imports',
    'meta_capi_settings',
    'google_ads_settings',
  ],
  ai: ['settings_ai', 'agent_bots'],
  analysis: ['activity_log', 'activity_log_ratings'],
};
// These three made the opposite way: from the menu to the settings.
const MOVED_TO_SETTINGS = [
  'settings_inbox_list',
  'settings_templates',
  'settings_whatsapp_flows',
];
// Items of the old menu that are now tabs of a screen.
const MOVED_TO_TABS = [
  'social_stories',
  'social_library',
  'instagram_comment_automations',
  'google_business_posts',
  'google_business_numbers',
  'google_business_details',
  'google_business_photos',
  'crm_ai_routers_index',
  'crm_chatbots',
];
const MOVED_ROUTES = [
  ...MOVED_TO_TABS,
  ...Object.values(REMOVED).flat(),
  ...MOVED_TO_SETTINGS,
];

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
  // A route may take any one of several resources (Instagram or Facebook).
  ![flag]
    .flat()
    .every(one => ACCOUNT_MODULE_FLAGS.includes(one) && off.includes(one)) &&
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
    'labels/getConversationLabelsOnSidebar',
    'labels/getContactLabelsOnSidebar',
    'teams/getMyTeams',
  ].forEach(name => {
    getters[name] = () => [];
  });
  // An account with Instagram and Google Business: every area has screens.
  getters['inboxes/getInboxes'] = () => [
    { id: 4, channel_type: 'Channel::Instagram', reads_comments: true },
  ];
  getters['googleBusinessReviews/isAvailable'] = () => true;
  return createStore({ getters });
};

const leavesOf = item =>
  item.children ? item.children.flatMap(leavesOf) : [item];
const routesOf = item => [
  item.to?.name,
  ...(item.activeOn || []),
  ...(item.children || []).flatMap(routesOf),
];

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
    global: { plugins },
  });
  await flushPromises();
  const rail = sidebar.getComponent(SidebarAreaRail);
  const areas = rail.props('areas');
  const settings = rail.props('settings');
  const items = areas.flatMap(area => area.items);
  // The menu of the other system, as the rail shows it on its home.
  await router.push('/app/accounts/1/hub/social');
  const systemEntries = rail.props('entries');
  await router.push('/app/accounts/1/hub/settings');
  // Which places light up on a screen: entries of the areas, the screens of
  // a system without areas, or the footer.
  const litOn = async screen => {
    const { path } = router.getRoutes().find(({ name }) => name === screen);
    await router.push(path.replace(/:\w+\??/g, '1'));
    return [
      ...items.filter(item => routesOf(item).includes(screen)),
      ...rail
        .props('entries')
        .filter(({ isActive }) => isActive)
        .map(({ key }) => ({ name: key })),
      ...(rail.props('settings').isActive ? [{ name: 'Settings' }] : []),
    ].map(({ name }) => name);
  };

  // The cards a "See all in ..." link opens, read from the page itself.
  const cardsOf = async hub => {
    // Another mount brings the real components back into the sidebar.
    if (sidebar.exists()) sidebar.unmount();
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

  return {
    allows,
    router,
    areas,
    items,
    settings,
    systemEntries,
    litOn,
    cardsOf,
  };
};

// These pages explain themselves when the person has no screen in them.
const MAY_BE_EMPTY = ['settings', 'social'];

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
      ...MOVED_TO_SETTINGS,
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
      const { allows, router, areas, items, settings, systemEntries, cardsOf } =
        await mountAs(role, MODULES_OFF[off]);
      const reachable = new Set(
        [
          ...items.flatMap(leavesOf),
          ...areas.flatMap(({ tabs }) => tabs),
          ...systemEntries,
        ].map(({ to }) => to?.name)
      );
      const hubs = [...items, settings, ...systemEntries]
        .filter(item => item.to?.name === 'nav_hub')
        .map(item => item.to.params.hub);
      expect(hubs).toContain('social');
      // A "See all" link never opens an empty page.
      await hubs.reduce(async (previous, hub) => {
        await previous;
        const cards = await cardsOf(hub);
        if (!MAY_BE_EMPTY.includes(hub)) {
          expect(cards.length).toBeGreaterThan(0);
        }
        cards.forEach(name => reachable.add(name));
      }, Promise.resolve());

      const allowed = [...MOVED_ROUTES, 'settings_integrations_webhook']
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
      const { allows, router, litOn } = await mountAs(
        'administrator',
        MODULES_OFF[off]
      );
      // The detail pages too: every screen whose address starts with one of
      // them (forms of templates, connections, macros, imports...).
      const paths = [...MOVED_ROUTES, 'settings_integrations_webhook'].map(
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
      const lit = await screens.reduce(
        async (previous, name) => [
          ...(await previous),
          [name, await litOn(name)],
        ],
        Promise.resolve([])
      );
      expect(lit.filter(([, names]) => names.length !== 1)).toEqual([]);
      // Webhooks lights Settings (its own resource is off in "every").
      expect(Object.fromEntries(lit).settings_integrations_webhook).toEqual(
        off === 'every' ? undefined : ['Settings']
      );
    }
  );
});
