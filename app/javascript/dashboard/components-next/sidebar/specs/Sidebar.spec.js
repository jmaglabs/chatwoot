import { flushPromises, shallowMount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import { ref } from 'vue';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useUISettings } from 'dashboard/composables/useUISettings';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import { NAV_HUBS, hubRouteNames } from 'dashboard/helper/navigationHubs';
import { tabRouteNames } from 'dashboard/helper/screenTabs';
import CrmAlertsWatcher from 'dashboard/routes/dashboard/crm/alerts/CrmAlertsWatcher.vue';
import GoogleReviewsWatcher from 'dashboard/routes/dashboard/googleBusiness/GoogleReviewsWatcher.vue';
import Sidebar from '../Sidebar.vue';
import SidebarAreaPanel from '../SidebarAreaPanel.vue';
import SidebarAreaRail from '../SidebarAreaRail.vue';
import SidebarMobileAreas from '../SidebarMobileAreas.vue';
import SidebarOrganizer from '../SidebarOrganizer.vue';
import SidebarProfileMenu from '../SidebarProfileMenu.vue';
import SidebarSearchRow from '../SidebarSearchRow.vue';
import SidebarSystemSwitcher from '../SidebarSystemSwitcher.vue';

vi.mock('dashboard/composables/usePolicy');
vi.mock('dashboard/composables/useUISettings');
vi.mock('dashboard/api/crmAiAudit', () => ({
  default: { mySummary: vi.fn() },
}));

const ADMIN = ['administrator'];
const REPORTS = ['administrator', 'report_manage'];
const AI_TEAM = ['administrator', 'report_manage', 'contact_edit'];
const EVERYONE = ['administrator', 'agent'];

// Every route the sidebar links to, with the permissions that matter here.
const ROUTES = {
  home: EVERYONE,
  conversation_mentions: EVERYONE,
  conversation_participating: EVERYONE,
  conversation_unattended: EVERYONE,
  inbox_view: EVERYONE,
  needs_you: EVERYONE,
  webmail_dashboard: EVERYONE,
  canned_list: EVERYONE,
  crm_funnels: EVERYONE,
  contacts_dashboard_index: EVERYONE,
  companies_dashboard_index: EVERYONE,
  contacts_blacklist_index: EVERYONE,
  contacts_dashboard_ai_blocked: EVERYONE,
  leads_company_search: EVERYONE,
  leads_dashboard_index: EVERYONE,
  crm_lead_sources: ADMIN,
  crm_lead_rules: ADMIN,
  crm_reminders: EVERYONE,
  crm_goals: EVERYONE,
  crm_ads: ADMIN,
  campaigns_whatsapp_index: ADMIN,
  campaigns_livechat_index: ADMIN,
  campaigns_sms_index: ADMIN,
  crm_attendance: EVERYONE,
  twilio_dialer: EVERYONE,
  call_log: EVERYONE,
  social_posts: ADMIN,
  social_stories: ADMIN,
  social_library: ADMIN,
  instagram_comments: EVERYONE,
  google_business_reviews: EVERYONE,
  google_business_posts: ADMIN,
  google_business_numbers: ADMIN,
  google_business_details: ADMIN,
  google_business_photos: ADMIN,
  instagram_comment_automations: ADMIN,
  crm_ai_team: AI_TEAM,
  crm_ai_team_settings: ['administrator', 'ai_agent_manage'],
  activity_log_ai_team: AI_TEAM,
  crm_ai_agents_index: ADMIN,
  crm_ai_agents_store: ADMIN,
  crm_ai_org: ADMIN,
  crm_ai_deliveries: ADMIN,
  crm_ai_routines: ADMIN,
  crm_ai_routers_index: ADMIN,
  crm_ai_tools_index: ADMIN,
  crm_ai_knowledge: ADMIN,
  crm_ai_memory: ADMIN,
  crm_ai_activity: EVERYONE,
  crm_ai_audit: ADMIN,
  crm_ai_audit_conversations: ADMIN,
  crm_ai_history: ADMIN,
  crm_ai_runs: ADMIN,
  crm_ai_usage: ADMIN,
  settings_ai: ADMIN,
  crm_chatbots: ADMIN,
  crm_followups: ADMIN,
  crm_followup_queue: EVERYONE,
  settings_inbox_list: ADMIN,
  settings_templates: ADMIN,
  settings_whatsapp_flows: ADMIN,
  settings_integrations_webhook: ADMIN,
  portals_articles_index: ADMIN,
  portals_categories_index: ADMIN,
  portals_locales_index: ADMIN,
  portals_settings_index: ADMIN,
  account_overview_reports: REPORTS,
  email_reports: REPORTS,
  sales_reports: REPORTS,
  ai_reports: REPORTS,
  call_reports: REPORTS,
  activity_log: ADMIN,
  activity_log_ratings: ADMIN,
  conversation_reports: REPORTS,
  agent_reports_index: REPORTS,
  team_reports_index: REPORTS,
  inbox_reports_index: REPORTS,
  label_reports_index: REPORTS,
  csat_reports: REPORTS,
  short_links: EVERYONE,
  short_links_report: EVERYONE,
  short_links_campaigns: EVERYONE,
};

// Account resources (Super Admin > Recursos) gating a route.
const FLAGS = {
  inbox_view: 'inbox_hub',
  webmail_dashboard: 'webmail',
  twilio_dialer: 'channel_twilio',
  social_posts: ['channel_instagram', 'channel_facebook'],
  social_stories: ['channel_instagram', 'channel_facebook'],
  social_library: ['channel_instagram', 'channel_facebook'],
  instagram_comments: ['channel_instagram', 'channel_facebook'],
  instagram_comment_automations: ['channel_instagram', 'channel_facebook'],
  crm_ai_team: 'ai_agents',
  crm_ai_team_settings: 'ai_agents',
  activity_log_ai_team: 'ai_agents',
  crm_ai_agents_index: 'ai_agents',
  crm_ai_agents_store: 'ai_agents',
  crm_ai_org: 'ai_agents',
  crm_ai_deliveries: 'ai_agents',
  crm_ai_routines: 'ai_agents',
  crm_ai_routers_index: 'ai_agents',
  crm_ai_tools_index: 'ai_agents',
  crm_ai_knowledge: 'ai_agents',
  crm_ai_memory: 'ai_agents',
  crm_ai_activity: 'ai_agents',
  crm_ai_audit: 'ai_agents',
  crm_ai_audit_conversations: 'ai_agents',
  crm_ai_history: 'ai_agents',
  crm_ai_runs: 'ai_agents',
  crm_ai_usage: 'ai_agents',
  activity_log_ratings: 'ai_agents',
  crm_chatbots: 'chatbots',
  settings_integrations_webhook: 'api_and_webhooks',
};

// The screens of the Social media system say so on the route, as the real
// ones do (useSocialAccess, googleBusiness.routes).
const isSocialScreen = name =>
  /^(social_|instagram_comment|google_business_)/.test(name);
// The ones of the Short links system too (shortLinks.routes).
const isLinksScreen = name => name.startsWith('short_links');
const systemOf = name => {
  if (isSocialScreen(name)) return { system: 'social' };
  return isLinksScreen(name) ? { system: 'links' } : {};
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
      {
        path: '/app/accounts/:accountId/settings/inboxes/:inboxId/:tab?',
        name: 'settings_inbox_show',
        meta: { permissions: ADMIN },
        component: page,
      },
      {
        path: '/app/accounts/:accountId/inbox/:inbox_id',
        name: 'inbox_dashboard',
        meta: { permissions: EVERYONE },
        component: page,
      },
      ...Object.entries(ROUTES).map(([name, permissions]) => ({
        path: `/app/accounts/:accountId/${name}`,
        name,
        meta: { permissions, featureFlag: FLAGS[name], ...systemOf(name) },
        component: page,
      })),
    ],
  });

const buildStore = ({
  role,
  systems,
  inboxes,
  allUnread,
  activeCount,
  googleReviews,
  counts,
}) =>
  createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getCurrentUserID: () => 2,
      // The systems an administrator opened to the person in this account.
      getCurrentUser: () => ({ id: 2, accounts: [{ id: 1, systems }] }),
      getCurrentRole: () => role,
      'accounts/isFeatureEnabledonAccount': () => () => false,
      'accounts/isRTL': () => false,
      'globalConfig/isACustomBrandedInstance': () => false,
      'conversationUnreadCounts/getAllUnreadCount': () => allUnread,
      'conversationActiveCount/getCount': () => activeCount,
      'crmAlerts/getOpenCount': () => counts.alerts || 0,
      'notifications/getUnreadCount': () => counts.inbox || 0,
      'webmail/getTotalUnread': () => counts.webmail || 0,
      'googleBusinessReviews/isAvailable': () => googleReviews,
      'googleBusinessReviews/getAwaitingCount': () => counts.reviews || 0,
      'conversationUnreadCounts/getFolderUnreadCount': () => () => 0,
      'conversationUnreadCounts/getInboxUnreadCount': () => () => 0,
      'conversationUnreadCounts/getLabelUnreadCount': () => () => 0,
      'conversationUnreadCounts/getMentionsUnreadCount': () => 0,
      'conversationUnreadCounts/getParticipatingUnreadCount': () => 0,
      'conversationUnreadCounts/getTeamUnreadCount': () => () => 0,
      'conversationUnreadCounts/getUnattendedUnreadCount': () => 0,
      'customViews/getContactCustomViews': () => [],
      'customViews/getConversationCustomViews': () => [],
      'inboxes/getInboxes': () => inboxes,
      'labels/getConversationLabelsOnSidebar': () => [],
      'labels/getContactLabelsOnSidebar': () => [],
      'sidebarSortPreferences/getSectionSort': () => () => undefined,
      'teams/getMyTeams': () => [],
    },
  });

let updateUISettings;
const mountSidebar = async ({
  role = 'administrator',
  systems = ['chat', 'social'],
  folded = [],
  layout,
  offFlags = [],
  inboxes = [],
  auditShared = false,
  allUnread = 0,
  activeCount = 0,
  googleReviews = false,
  counts = {},
  path = '/',
  width,
  stubs = {},
} = {}) => {
  CrmAiAuditAPI.mySummary.mockReset();
  CrmAiAuditAPI.mySummary.mockResolvedValue({
    data: { shared: auditShared },
  });
  usePolicy.mockReturnValue({
    can: () => true,
    shouldShow: (flag, permissions) =>
      ![flag].flat().every(item => offFlags.includes(item)) &&
      (!permissions.length || permissions.includes(role)),
  });
  updateUISettings = vi.fn();
  useUISettings.mockReturnValue({
    uiSettings: ref({
      sidebar_folded_sections: folded,
      sidebar_layout: layout,
      sidebar_width: width,
    }),
    updateUISettings,
  });
  const router = buildRouter();
  await router.push(path);
  await router.isReady();
  const store = buildStore({
    role,
    systems,
    inboxes,
    allUnread,
    activeCount,
    googleReviews,
    counts,
  });
  vi.spyOn(store, 'dispatch').mockResolvedValue();
  const wrapper = shallowMount(Sidebar, {
    global: {
      plugins: [router, store],
      stubs,
    },
  });
  await flushPromises();
  return wrapper;
};

const railOf = wrapper => wrapper.getComponent(SidebarAreaRail);
const areasOf = wrapper => railOf(wrapper).props('areas');
const areaNames = wrapper => areasOf(wrapper).map(({ name }) => name);
const areaNamed = (wrapper, name) =>
  areasOf(wrapper).find(area => area.name === name);
const itemsOf = (wrapper, area) =>
  areaNamed(wrapper, area).items.map(({ name }) => name);
const entryNamed = (wrapper, name) =>
  areasOf(wrapper)
    .flatMap(({ items }) => items)
    .find(item => item.name === name);
const routesOf = entry => [
  entry.to?.name,
  ...(entry.activeOn || []),
  ...(entry.children || []).flatMap(routesOf),
];

// A system without areas (Social media) has its screens on the rail itself.
const SOCIAL_HOME = '/app/accounts/1/hub/social';
const entriesOf = wrapper => railOf(wrapper).props('entries');
const entryKeys = wrapper => entriesOf(wrapper).map(({ key }) => key);
const entryKeyed = (wrapper, key) =>
  entriesOf(wrapper).find(entry => entry.key === key);
const litKeys = wrapper =>
  entriesOf(wrapper)
    .filter(({ isActive }) => isActive)
    .map(({ key }) => key);
// Opens a screen by the name of its route. The ones the menu has no link to
// (forms, details) are added the way the real routes declare them.
const openScreen = async (wrapper, name) => {
  const router = wrapper.vm.$router;
  if (!router.hasRoute(name)) {
    router.addRoute({
      path: `/app/accounts/:accountId/${name}`,
      name,
      meta: systemOf(name),
      component: page,
    });
  }
  await router.push({ name, params: { accountId: 1 } });
};
// The entries of the rail lit on each screen, one after the other.
const litOnEach = (wrapper, screens) =>
  screens.reduce(async (previous, name) => {
    const found = await previous;
    await openScreen(wrapper, name);
    return [...found, [name, litKeys(wrapper)]];
  }, Promise.resolve([]));

beforeEach(() => {
  localStorage.clear();
  sessionStorage.clear();
});

describe('Sidebar areas', () => {
  it('splits the daily screens by area, in order', async () => {
    const wrapper = await mountSidebar();
    expect(areaNames(wrapper)).toEqual([
      'service',
      'crm',
      'marketing',
      'ai',
      'analysis',
    ]);
    expect(itemsOf(wrapper, 'service')).toEqual([
      'Conversation',
      'Call Log',
      'Webmail',
      'See all service',
    ]);
    expect(itemsOf(wrapper, 'crm')).toEqual([
      'CRM Funnels',
      'Contacts',
      'Leads',
      'CRM Reminders',
      'CRM Followups',
      'See all crm',
    ]);
    expect(itemsOf(wrapper, 'marketing')).toEqual([
      'CRM Ads',
      'Campaigns',
      'Portals',
      'See all marketing',
    ]);
    expect(itemsOf(wrapper, 'ai')).toEqual([
      'CRM AI Team',
      'CRM AI Agents',
      'CRM AI Knowledge',
      'See all ai',
    ]);
    expect(itemsOf(wrapper, 'analysis')).toEqual([
      'Overview Reports',
      'Ratings',
      'Activity Log',
      'See all analysis',
    ]);
  });

  it('never lists more than five screens and "See all" in an area', async () => {
    const wrapper = await mountSidebar({
      googleReviews: true,
      inboxes: [
        { id: 3, channel_type: 'Channel::TwilioVoice' },
        { id: 4, channel_type: 'Channel::Instagram', reads_comments: true },
      ],
    });
    const areas = areasOf(wrapper);
    expect(areas).toHaveLength(5);
    areas.forEach(({ items }) => {
      expect(items.length).toBeLessThanOrEqual(6);
      expect(items.at(-1).isSeeAll).toBe(true);
    });
  });

  it('gives each area its name and its own icon', async () => {
    const areas = areasOf(await mountSidebar({ googleReviews: true }));
    expect(areas.map(({ label }) => label)).toEqual([
      'NAV_HUB.SIDEBAR.SERVICE',
      'NAV_HUB.SIDEBAR.CRM',
      'NAV_HUB.SIDEBAR.MARKETING',
      'NAV_HUB.SIDEBAR.AI',
      'NAV_HUB.SIDEBAR.ANALYSIS',
    ]);
    expect(new Set(areas.map(({ icon }) => icon)).size).toBe(5);
  });

  // They are another system, with a menu of its own (see below).
  it('has no area nor item for the social networks and Google Business', async () => {
    const wrapper = await mountSidebar({
      googleReviews: true,
      inboxes: [
        { id: 4, channel_type: 'Channel::Instagram', reads_comments: true },
        { id: 5, channel_type: 'Channel::FacebookPage', reads_comments: true },
      ],
    });
    expect(areaNames(wrapper)).toEqual([
      'service',
      'crm',
      'marketing',
      'ai',
      'analysis',
    ]);
    expect(entriesOf(wrapper)).toEqual([]);
    ['Social Posts', 'Instagram Comments', 'Google Reviews'].forEach(name =>
      expect(entryNamed(wrapper, name)).toBeUndefined()
    );
    expect(
      areasOf(wrapper)
        .flatMap(({ items }) => items.flatMap(routesOf))
        .filter(name => name && isSocialScreen(name))
    ).toEqual([]);
  });

  it('has no Atendimento item: it is part of Precisa de você', async () => {
    const wrapper = await mountSidebar({ role: 'agent' });
    expect(entryNamed(wrapper, 'CRM Attendance')).toBeUndefined();
    expect(entryNamed(wrapper, 'CRM Alerts')).toBeUndefined();
  });

  it('lights up the right AI item on each AI screen', async () => {
    const wrapper = await mountSidebar();
    const ai = ['CRM AI Agents', 'CRM AI Knowledge'].map(name =>
      entryNamed(wrapper, name)
    );
    // The routers and the chatbots are tabs of the agents.
    expect(ai.map(item => item.activeOn)).toEqual([
      tabRouteNames('agents'),
      ['crm_ai_knowledge', 'crm_ai_memory'],
    ]);
    expect(ai[0].activeOn).toEqual(
      expect.arrayContaining([
        'crm_ai_agents_index',
        'crm_ai_agents_new',
        'crm_ai_agents_edit',
        'crm_ai_routers_index',
        'crm_ai_routers_new',
        'crm_ai_routers_edit',
        'crm_chatbots',
        'crm_chatbot',
      ])
    );
    expect(new Set(ai.map(item => item.icon)).size).toBe(2);
    const seeAll = entryNamed(wrapper, 'See all ai').activeOn;
    expect(seeAll).not.toContain('crm_ai_agents_index');
    expect(seeAll).not.toContain('crm_ai_routers_index');
    expect(seeAll).not.toContain('crm_ai_knowledge');
    expect(seeAll).not.toContain('crm_ai_memory');
  });

  it('opens the AI knowledge right after the agents, with its own icon', async () => {
    const wrapper = await mountSidebar();
    const knowledge = entryNamed(wrapper, 'CRM AI Knowledge');
    expect(knowledge.to).toMatchObject({ name: 'crm_ai_knowledge' });
    expect(knowledge.label).toBe('NAV_HUB.SIDEBAR.KNOWLEDGE');
    expect(knowledge.icon).not.toBe(entryNamed(wrapper, 'Portals').icon);
    // Its card stays on "Ver tudo em IA".
    expect(hubRouteNames('ai')).toContain('crm_ai_knowledge');
  });

  it('keeps tools, usage and AI settings only on "Ver tudo em IA"', async () => {
    const wrapper = await mountSidebar();
    [
      'CRM AI Tools',
      'CRM AI Activity',
      'CRM AI Settings',
      'CRM AI Memory',
      'CRM AI Runs',
      'CRM AI Usage',
      'CRM AI Audit',
    ].forEach(name => expect(itemsOf(wrapper, 'ai')).not.toContain(name));
    // Their screens (forms, old addresses and tabs too) light "See all".
    const seeAll = entryNamed(wrapper, 'See all ai').activeOn;
    expect(seeAll).toEqual(
      expect.arrayContaining([
        'crm_ai_tools_index',
        'crm_ai_tools_new',
        'crm_ai_tools_edit',
        'crm_ai_activity',
        'crm_ai_runs',
        'crm_ai_usage',
        'crm_ai_audit',
        'crm_ai_audit_conversations',
        'crm_ai_history',
        'settings_ai',
      ])
    );
  });

  it('leads the agents item to the first tab the resources allow', async () => {
    const all = await mountSidebar();
    expect(entryNamed(all, 'CRM AI Agents').to).toMatchObject({
      name: 'crm_ai_agents_index',
    });
    const wrapper = await mountSidebar({ offFlags: ['ai_agents'] });
    expect(itemsOf(wrapper, 'ai')).toEqual(['CRM AI Agents', 'See all ai']);
    expect(entryNamed(wrapper, 'CRM AI Agents').to).toMatchObject({
      name: 'crm_chatbots',
    });
    // The AI settings (keys of the AI without an agent too) are a card of
    // "Ver tudo": the link stays with every AI resource off.
    const none = await mountSidebar({ offFlags: ['ai_agents', 'chatbots'] });
    expect(itemsOf(none, 'ai')).toEqual(['See all ai']);
  });

  it('puts the Visão geral first, above every area', async () => {
    const wrapper = await mountSidebar({ role: 'agent', counts: { inbox: 4 } });
    expect(railOf(wrapper).props('overview')).toMatchObject({
      label: 'SIDEBAR.INBOX',
      to: { name: 'inbox_view' },
      count: 4,
      isActive: false,
    });
    expect(entryNamed(wrapper, 'Inbox')).toBeUndefined();
    const open = await mountSidebar({ path: '/app/accounts/1/inbox_view' });
    expect(railOf(open).props('overview').isActive).toBe(true);
    // Its page needs no list next to it.
    expect(open.findComponent(SidebarAreaPanel).exists()).toBe(false);
  });

  it('hides the Visão geral when the inbox hub resource is off', async () => {
    const wrapper = await mountSidebar({ offFlags: ['inbox_hub'] });
    expect(railOf(wrapper).props('overview')).toBeNull();
  });

  it('keeps the settings out of the areas, with connections, templates and flows', async () => {
    const wrapper = await mountSidebar({
      path: '/app/accounts/1/settings_inbox_list',
    });
    expect(railOf(wrapper).props('settings')).toMatchObject({
      to: { name: 'nav_hub', params: { hub: 'settings' } },
      isActive: true,
    });
    expect(railOf(wrapper).props('activeArea')).toBeFalsy();
    ['Connections', 'WhatsApp Templates', 'WhatsApp Flows'].forEach(name =>
      expect(entryNamed(wrapper, name)).toBeUndefined()
    );
  });

  it('hides an area with no screen the user may open', async () => {
    const wrapper = await mountSidebar({ role: 'agent' });
    // Follow-ups live in CRM now: an agent has no AI screen left.
    expect(areaNames(wrapper)).toEqual(['service', 'crm']);
  });

  it('puts the follow-ups in CRM, right after the reminders', async () => {
    const admin = await mountSidebar();
    const crm = itemsOf(admin, 'crm');
    expect(crm.indexOf('CRM Followups')).toBe(crm.indexOf('CRM Reminders') + 1);
    expect(itemsOf(admin, 'ai')).not.toContain('CRM Followups');
    const followups = entryNamed(admin, 'CRM Followups');
    expect(followups.to).toMatchObject({ name: 'crm_followups' });
    expect(followups.icon).toBe('i-lucide-workflow');
    expect(followups.activeOn).toEqual(
      expect.arrayContaining(['crm_followups', 'crm_followup_queue'])
    );
    // Its screens light the item itself, never "See all".
    const seeAll = entryNamed(admin, 'See all crm').activeOn;
    expect(seeAll).not.toContain('crm_followups');
    expect(seeAll).not.toContain('crm_followup_queue');

    // Agents go straight to the queue: the flows are for administrators.
    const agent = await mountSidebar({ role: 'agent' });
    expect(itemsOf(agent, 'crm')).toContain('CRM Followups');
    expect(entryNamed(agent, 'CRM Followups').to).toMatchObject({
      name: 'crm_followup_queue',
    });
  });

  it.each(['administrator', 'agent'])(
    'keeps the goals out of the menu and lights "See all" on their page (%s)',
    async role => {
      const wrapper = await mountSidebar({ role });
      expect(entryNamed(wrapper, 'CRM Goals')).toBeUndefined();
      expect(entryNamed(wrapper, 'See all crm').activeOn).toContain(
        'crm_goals'
      );
    }
  );

  it('gives an agent the daily screens and the settings hub, nothing of admin', async () => {
    const wrapper = await mountSidebar({ role: 'agent' });
    expect(itemsOf(wrapper, 'service')).toEqual([
      'Conversation',
      'Call Log',
      'Webmail',
      'See all service',
    ]);
    expect(itemsOf(wrapper, 'crm')).toEqual([
      'CRM Funnels',
      'Contacts',
      'Leads',
      'CRM Reminders',
      'CRM Followups',
      'See all crm',
    ]);
    const items = areaNames(wrapper).flatMap(area => itemsOf(wrapper, area));
    ['CRM AI Agents', 'Connections', 'Webhooks', 'Portals']
      .concat(['CRM AI Knowledge', 'CRM AI Activity', 'CRM AI Audit'])
      .concat(['CRM Ads', 'Campaigns', 'WhatsApp Templates'])
      .concat(['Overview Reports', 'Ratings'])
      .concat(['Activity Log', 'See all analysis'])
      .forEach(name => expect(items).not.toContain(name));
    // The settings hub opens for agents (profile and the cards they may use).
    expect(railOf(wrapper).props('settings').to).toMatchObject({
      name: 'nav_hub',
    });
  });

  it('gives an agent their audit summary only when the administrator shares it', async () => {
    const hidden = await mountSidebar({ role: 'agent' });
    expect(CrmAiAuditAPI.mySummary).toHaveBeenCalledWith({ check: true });
    expect(entryNamed(hidden, 'CRM AI Audit')).toBeUndefined();

    const shared = await mountSidebar({ role: 'agent', auditShared: true });
    expect(itemsOf(shared, 'ai')).toContain('CRM AI Audit');
    // It opens the report tab of Uso e auditoria da IA, their summary.
    const summary = entryNamed(shared, 'CRM AI Audit');
    expect(summary.to).toMatchObject({
      name: 'crm_ai_activity',
      query: { aba: 'resumo' },
    });
    expect(summary.activeOn).toEqual(['crm_ai_activity', 'crm_ai_audit']);
    expect(itemsOf(shared, 'ai')).not.toContain('CRM AI Activity');
  });

  it('never asks for the shared summary for an administrator', async () => {
    const wrapper = await mountSidebar();
    expect(CrmAiAuditAPI.mySummary).not.toHaveBeenCalled();
    expect(itemsOf(wrapper, 'ai')).not.toContain('CRM AI Audit');
    // Uso e auditoria is a card of "Ver tudo em IA" for them.
    expect(entryNamed(wrapper, 'See all ai').activeOn).toContain(
      'crm_ai_activity'
    );
  });

  it('has no item for the Discador: it is a button of the calls page', async () => {
    const wrapper = await mountSidebar({
      role: 'agent',
      inboxes: [{ id: 3, channel_type: 'Channel::TwilioVoice' }],
    });
    expect(itemsOf(wrapper, 'service')).toEqual([
      'Conversation',
      'Call Log',
      'Webmail',
      'See all service',
    ]);
  });

  it('always shows the calls page, also without a voice inbox', async () => {
    const wrapper = await mountSidebar({ role: 'agent' });
    expect(entryNamed(wrapper, 'Call Log')).toMatchObject({
      to: { name: 'call_log' },
      activeOn: ['call_log', 'call_conversation'],
    });
  });

  it('opens the Equipe de IA on the agents for who only manages them', async () => {
    const admin = await mountSidebar();
    expect(entryNamed(admin, 'CRM AI Team').to).toMatchObject({
      name: 'crm_ai_team',
    });

    const manager = await mountSidebar({ role: 'ai_agent_manage' });
    expect(entryNamed(manager, 'CRM AI Team').to).toMatchObject({
      name: 'crm_ai_team_settings',
    });
  });

  it('hides the Webmail when the webmail resource is off', async () => {
    const wrapper = await mountSidebar({ offFlags: ['webmail'] });
    expect(itemsOf(wrapper, 'service')).not.toContain('Webmail');
    expect(itemsOf(wrapper, 'service')).toContain('Conversation');
  });

  it('lights "See all" only on screens without their own entry', async () => {
    const wrapper = await mountSidebar();
    const crm = entryNamed(wrapper, 'See all crm').activeOn;
    expect(crm).toContain('settings_data_imports');
    ['crm_funnels', 'crm_funnels_manage', 'contacts_dashboard_index']
      .concat(['leads_dashboard_index', 'crm_lead_rules', 'crm_ads'])
      .concat(['companies_dashboard_show', 'campaigns_whatsapp_index'])
      .forEach(name => expect(crm).not.toContain(name));

    const marketing = entryNamed(wrapper, 'See all marketing').activeOn;
    expect(marketing).toContain('meta_capi_settings');
    expect(marketing).toContain('google_ads_settings');
    expect(crm).not.toContain('meta_capi_settings');
    ['crm_ads', 'crm_ad', 'campaigns_whatsapp_index', 'portals_index']
      .concat(['settings_whatsapp_flows', 'settings_templates'])
      .forEach(name => expect(marketing).not.toContain(name));
    // Labels belong to Atendimento: only one entry lights up.
    expect(crm).not.toContain('labels_list');
  });

  it('keeps the settings of the service only on "Ver tudo em Atendimento"', async () => {
    const wrapper = await mountSidebar({ role: 'agent' });
    expect(entryNamed(wrapper, 'Canned Responses')).toBeUndefined();
    const seeAll = entryNamed(wrapper, 'See all service');
    expect(seeAll.to).toMatchObject({
      name: 'nav_hub',
      params: { hub: 'service' },
    });
    expect(seeAll.activeOn).toEqual(
      expect.arrayContaining([
        'canned_list',
        'macros_wrapper',
        'macros_new',
        'macros_edit',
        'labels_list',
        'automation_list',
        'conversation_workflow_index',
        'assignment_policy_index',
        'agent_capacity_policy_edit',
      ])
    );
    // The daily screens and the templates light their own entry.
    ['home', 'call_log', 'webmail_dashboard']
      .concat(['settings_templates'])
      .forEach(name => expect(seeAll.activeOn).not.toContain(name));
  });

  // Opens every screen of the hubs, one after the other: it needs more time
  // than the default on a slow machine.
  it('lights exactly one place on every screen of the hubs', async () => {
    const wrapper = await mountSidebar({
      googleReviews: true,
      inboxes: [
        { id: 3, channel_type: 'Channel::TwilioVoice' },
        { id: 4, channel_type: 'Channel::Instagram', reads_comments: true },
      ],
    });
    const router = wrapper.vm.$router;
    const routes = NAV_HUBS.flatMap(hubRouteNames);
    routes
      .filter(name => !router.hasRoute(name))
      .forEach(name =>
        router.addRoute({
          path: `/app/accounts/:accountId/open/${name}`,
          name,
          meta: systemOf(name),
          component: page,
        })
      );
    const areas = areasOf(wrapper);
    const lit = await routes.reduce(async (previous, name) => {
      const found = await previous;
      const { path } = router.getRoutes().find(route => route.name === name);
      await router.push(path.replace(/:\w+\??/g, '1'));
      const rail = railOf(wrapper).props();
      const places = areas.flatMap(({ name: area, items }) =>
        items
          .filter(item => routesOf(item).includes(name))
          .map(item => [area, item.name])
      );
      // In a system without areas the screens light on the rail itself.
      litKeys(wrapper).forEach(key => places.push([undefined, key]));
      if (rail.settings.isActive) places.push([undefined, 'Settings']);
      return [
        ...found,
        { name, places, activeArea: rail.activeArea || undefined },
      ];
    }, Promise.resolve([]));
    expect(lit.filter(({ places }) => places.length !== 1)).toEqual([]);
    // The area on the rail is the one that holds the lit entry.
    expect(
      lit.filter(({ places, activeArea }) => places[0][0] !== activeArea)
    ).toEqual([]);
    // The screens of the social networks light the menu of their system.
    const social = lit.filter(({ name }) => isSocialScreen(name));
    expect(social.length).toBeGreaterThan(0);
    expect(social.filter(({ places }) => places[0][0] !== undefined)).toEqual(
      []
    );
  }, 20000);

  it('splits funnels and leads', async () => {
    const wrapper = await mountSidebar();
    const funnels = entryNamed(wrapper, 'CRM Funnels').activeOn;
    expect(funnels).toContain('crm_funnel');
    expect(funnels).not.toContain('crm_lead_rules');
    const leads = entryNamed(wrapper, 'Leads').children;
    expect(leads.map(child => child.name)).toEqual([
      'All Leads',
      'Company Search',
      'Lead Sources',
      'Lead Rules',
    ]);
    expect(leads[1].to.name).toBe('leads_company_search');
    expect(leads[3].activeOn).toContain('crm_lead_rule');
    expect(entryNamed(wrapper, 'CRM Ads').activeOn).toEqual([
      'crm_ads',
      'crm_ad',
    ]);
  });

  it('keeps the reports by subject only on "Ver tudo em Análise"', async () => {
    const wrapper = await mountSidebar();
    const seeAll = entryNamed(wrapper, 'See all analysis').activeOn;
    expect(seeAll).toEqual(
      expect.arrayContaining([
        'conversation_reports',
        'agent_reports_index',
        'agent_reports_show',
        'team_reports_show',
        'inbox_reports_show',
        'label_reports_show',
        'csat_reports',
        'email_reports',
        'sales_reports',
        'ai_reports',
        'call_reports',
      ])
    );
    [
      'account_overview_reports',
      'activity_log_ratings',
      'activity_log',
    ].forEach(route => expect(seeAll).not.toContain(route));
  });

  // Someone who arranged the menu before still has the old names saved.
  it('ignores the reports that left the menu in a saved layout', async () => {
    const wrapper = await mountSidebar({
      layout: {
        items: { analysis: ['Activity Log', 'Sales Reports', 'Ratings'] },
        hidden_items: ['Call Reports'],
      },
    });
    expect(itemsOf(wrapper, 'analysis')).toEqual([
      'Overview Reports',
      'Activity Log',
      'Ratings',
      'See all analysis',
    ]);
  });

  // The areas do not fold: who had folded the AI group keeps the choice saved,
  // and nothing on the menu reads or erases it.
  it('shows every area to who had folded one in the old menu', async () => {
    const wrapper = await mountSidebar({
      folded: ['ai'],
      layout: { sections: ['channels', 'crm', 'google_business'] },
      path: '/app/accounts/1/crm_ai_agents_index',
    });
    expect(areaNames(wrapper)).toContain('ai');
    expect(itemsOf(wrapper, 'ai')).toContain('CRM AI Agents');
    expect(wrapper.getComponent(SidebarAreaPanel).props('items')).toEqual(
      areaNamed(wrapper, 'ai').items
    );
    expect(updateUISettings).not.toHaveBeenCalled();
  });
});

// The social networks and Google Business are another system (helper/systems):
// no areas, its few screens on the rail, with the hub of the group as home.
describe('Sidebar of the Social media system', () => {
  const INSTAGRAM = {
    id: 4,
    channel_type: 'Channel::Instagram',
    reads_comments: true,
  };
  const FACEBOOK = {
    id: 5,
    channel_type: 'Channel::FacebookPage',
    reads_comments: true,
  };
  const mountSocial = options =>
    mountSidebar({ path: SOCIAL_HOME, ...options });

  it('shows no area nor anything of the Chat, only its home, with nothing connected', async () => {
    const wrapper = await mountSocial();
    const rail = railOf(wrapper).props();

    expect(rail.areas).toEqual([]);
    expect(rail.overview).toBeNull();
    expect(rail.needsYou).toBeNull();
    expect(rail.entries).toEqual([
      {
        key: 'social-home',
        label: 'ACCOUNT_SYSTEMS.SOCIAL_HOME.LABEL',
        icon: 'i-lucide-house',
        to: expect.objectContaining({
          name: 'nav_hub',
          params: { accountId: 1, hub: 'social' },
        }),
        count: 0,
        isActive: true,
      },
    ]);
    expect(wrapper.findComponent(SidebarAreaPanel).exists()).toBe(false);
  });

  it.each([
    ['only Instagram', [INSTAGRAM]],
    ['only Facebook', [FACEBOOK]],
    ['both', [INSTAGRAM, FACEBOOK]],
  ])('puts posts and comments below the home with %s', async (_, inboxes) => {
    const wrapper = await mountSocial({ inboxes });
    expect(entryKeys(wrapper)).toEqual([
      'social-home',
      'social-posts',
      'instagram-comments',
    ]);
    expect(entryKeyed(wrapper, 'social-posts')).toMatchObject({
      label: 'SOCIAL_MEDIA.POSTS.TITLE',
      to: { name: 'social_posts' },
    });
    expect(entryKeyed(wrapper, 'instagram-comments')).toMatchObject({
      label: 'INSTAGRAM_COMMENTS.SIDEBAR',
      to: { name: 'instagram_comments' },
    });
  });

  it('gives an agent only the comments', async () => {
    const wrapper = await mountSocial({ role: 'agent', inboxes: [INSTAGRAM] });
    expect(entryKeys(wrapper)).toEqual(['social-home', 'instagram-comments']);
  });

  it('has Google Business only when the account uses a profile, with the ones to answer', async () => {
    const wrapper = await mountSocial({
      role: 'agent',
      googleReviews: true,
      counts: { reviews: 4 },
    });
    expect(entryKeys(wrapper)).toEqual(['social-home', 'google-reviews']);
    expect(entryKeyed(wrapper, 'google-reviews')).toMatchObject({
      label: 'NAV_HUB.SIDEBAR.GOOGLE_BUSINESS',
      to: { name: 'google_business_reviews' },
      count: 4,
    });

    expect(entryKeys(await mountSocial({ role: 'agent' }))).toEqual([
      'social-home',
    ]);
  });

  it.each([
    ['social-posts', ['social_posts', 'social_stories', 'social_library']],
    [
      'instagram-comments',
      [
        'instagram_comments',
        'instagram_comment_automations',
        'instagram_comment_automations_new',
        'instagram_comment_automations_edit',
        'instagram_comment_automations_history',
      ],
    ],
    [
      'google-reviews',
      [
        'google_business_reviews',
        'google_business_posts',
        'google_business_posts_new',
        'google_business_numbers',
        'google_business_details',
        'google_business_photos',
      ],
    ],
  ])('lights %s on every tab and page of it', async (key, screens) => {
    const wrapper = await mountSocial({
      inboxes: [INSTAGRAM],
      googleReviews: true,
    });
    expect(await litOnEach(wrapper, screens)).toEqual(
      screens.map(name => [name, [key]])
    );
  });

  it('lights the home on itself and on no other screen of the menu', async () => {
    const wrapper = await mountSocial({
      inboxes: [INSTAGRAM],
      googleReviews: true,
    });
    expect(litKeys(wrapper)).toEqual(['social-home']);
    await openScreen(wrapper, 'instagram_comments');
    expect(litKeys(wrapper)).toEqual(['instagram-comments']);
  });

  it.each([
    [
      'an inbox that does not read comments',
      { inboxes: [{ ...INSTAGRAM, reads_comments: false }] },
    ],
    [
      'the Instagram resource off',
      { inboxes: [INSTAGRAM], offFlags: ['channel_instagram'] },
    ],
    [
      'the Facebook resource off',
      { inboxes: [FACEBOOK], offFlags: ['channel_facebook'] },
    ],
    ['no permission', { inboxes: [INSTAGRAM], role: 'custom_role' }],
  ])('leaves only the home with %s', async (_, options) => {
    const wrapper = await mountSocial(options);
    expect(entryKeys(wrapper)).toEqual(['social-home']);
  });

  it('keeps Facebook while only the Instagram resource is off', async () => {
    const wrapper = await mountSocial({
      inboxes: [FACEBOOK],
      offFlags: ['channel_instagram'],
    });
    expect(entryKeys(wrapper)).toContain('instagram-comments');
  });

  it('keeps the settings at the foot for who also has the Chat', async () => {
    const wrapper = await mountSocial();
    expect(railOf(wrapper).props('settings')).toMatchObject({
      to: { name: 'nav_hub', params: { hub: 'settings' } },
      isActive: false,
    });
  });

  describe('for who has only this system', () => {
    const mountOnlySocial = options =>
      mountSidebar({ systems: ['social'], ...options });

    it('is the menu on every screen, without the settings', async () => {
      const wrapper = await mountOnlySocial({ inboxes: [INSTAGRAM] });
      expect(areasOf(wrapper)).toEqual([]);
      expect(entryKeys(wrapper)).toEqual([
        'social-home',
        'social-posts',
        'instagram-comments',
      ]);
      expect(railOf(wrapper).props('settings')).toBeNull();
    });

    it('asks the server for nothing of the Chat', async () => {
      const wrapper = await mountOnlySocial({
        role: 'agent',
        path: SOCIAL_HOME,
        googleReviews: true,
        inboxes: [{ id: 6, channel_type: 'Channel::Email' }],
      });
      const asked = wrapper.vm.$store.dispatch.mock.calls.map(([name]) => name);

      expect(asked).toContain('inboxes/get');
      expect(
        asked.filter(
          name =>
            !['inboxes/get', 'sidebarSortPreferences/initialize'].includes(name)
        )
      ).toEqual([]);
      expect(CrmAiAuditAPI.mySummary).not.toHaveBeenCalled();
      expect(wrapper.findComponent(CrmAlertsWatcher).exists()).toBe(false);
      expect(wrapper.findComponent(GoogleReviewsWatcher).exists()).toBe(true);
    });
  });

  it('reads the lists of the Chat and leaves the reviews alone for who has only the Chat', async () => {
    const wrapper = await mountSidebar({
      systems: ['chat'],
      googleReviews: true,
    });
    const asked = wrapper.vm.$store.dispatch.mock.calls.map(([name]) => name);

    expect(asked).toEqual(
      expect.arrayContaining(['inboxes/get', 'labels/get', 'teams/get'])
    );
    expect(wrapper.findComponent(CrmAlertsWatcher).exists()).toBe(true);
    expect(wrapper.findComponent(GoogleReviewsWatcher).exists()).toBe(false);
    expect(entriesOf(wrapper)).toEqual([]);
    expect(areaNames(wrapper)).toHaveLength(5);
  });

  describe('on the settings, which every system reaches', () => {
    const SETTINGS = '/app/accounts/1/hub/settings';

    it('keeps the menu of the system the person came from', async () => {
      sessionStorage.setItem('cw_system:1:2', 'social');
      const wrapper = await mountSidebar({
        path: SETTINGS,
        inboxes: [INSTAGRAM],
      });
      expect(areasOf(wrapper)).toEqual([]);
      expect(entryKeys(wrapper)).toEqual([
        'social-home',
        'social-posts',
        'instagram-comments',
      ]);
      expect(litKeys(wrapper)).toEqual([]);
      expect(railOf(wrapper).props('settings').isActive).toBe(true);
    });

    it('shows the menu of the Chat to who came from it or opened the address', async () => {
      const opened = await mountSidebar({ path: SETTINGS });
      expect(entriesOf(opened)).toEqual([]);
      expect(areaNames(opened)).toHaveLength(5);

      sessionStorage.setItem('cw_system:1:2', 'chat');
      const cameFromChat = await mountSidebar({ path: SETTINGS });
      expect(entriesOf(cameFromChat)).toEqual([]);
      expect(areaNames(cameFromChat)).toHaveLength(5);
    });

    it('ignores a system the person no longer has', async () => {
      sessionStorage.setItem('cw_system:1:2', 'social');
      const wrapper = await mountSidebar({
        path: SETTINGS,
        systems: ['chat'],
      });
      expect(entriesOf(wrapper)).toEqual([]);
      expect(areaNames(wrapper)).toHaveLength(5);
    });
  });

  describe('around the screens', () => {
    const rail = {
      template:
        '<div><slot name="system" /><slot name="tools" /><slot name="profile" /></div>',
    };
    const mountWithSlots = options =>
      mountSidebar({ stubs: { SidebarAreaRail: rail }, ...options });
    const offersSystems = wrapper =>
      wrapper.findComponent(SidebarSystemSwitcher).exists();

    it('offers the other systems in the menu of each one', async () => {
      expect(offersSystems(await mountWithSlots())).toBe(true);
      expect(offersSystems(await mountWithSlots({ path: SOCIAL_HOME }))).toBe(
        true
      );
    });

    it.each(['chat', 'social', 'links'])(
      'offers no other system to who has only %s',
      async system => {
        const wrapper = await mountWithSlots({ systems: [system] });
        expect(offersSystems(wrapper)).toBe(false);
      }
    );

    it('keeps the search and the organizer of the menu in the Chat only', async () => {
      const chat = await mountWithSlots();
      expect(chat.findComponent(SidebarSearchRow).exists()).toBe(true);
      expect(chat.getComponent(SidebarProfileMenu).props('canOrganize')).toBe(
        true
      );

      const social = await mountWithSlots({ path: SOCIAL_HOME });
      expect(social.findComponent(SidebarSearchRow).exists()).toBe(false);
      expect(social.getComponent(SidebarProfileMenu).props('canOrganize')).toBe(
        false
      );
    });
  });
});

// The short links are a third system, present only where the installation has
// an address for them: no areas, its three screens on the rail.
describe('Sidebar of the Short links system', () => {
  const LINKS_HOME = '/app/accounts/1/short_links';
  const EVERY_SYSTEM = ['chat', 'social', 'links'];
  const SCREENS = [
    'short-links',
    'short-links-report',
    'short-links-campaigns',
  ];
  const mountLinks = options =>
    mountSidebar({ path: LINKS_HOME, systems: EVERY_SYSTEM, ...options });
  const linkTo = name =>
    expect.objectContaining({ name, params: { accountId: 1 } });

  it('shows its three screens and nothing of the other systems', async () => {
    const wrapper = await mountLinks({
      googleReviews: true,
      inboxes: [
        { id: 4, channel_type: 'Channel::Instagram', reads_comments: true },
      ],
    });
    const rail = railOf(wrapper).props();

    expect(rail.areas).toEqual([]);
    expect(rail.overview).toBeNull();
    expect(rail.needsYou).toBeNull();
    expect(rail.entries).toEqual([
      {
        key: 'short-links',
        label: 'SHORT_LINKS.MENU.LINKS',
        icon: 'i-lucide-link',
        to: linkTo('short_links'),
        count: 0,
        isActive: true,
      },
      {
        key: 'short-links-report',
        label: 'SHORT_LINKS.MENU.REPORT',
        icon: 'i-lucide-chart-column',
        to: linkTo('short_links_report'),
        count: 0,
        isActive: false,
      },
      {
        key: 'short-links-campaigns',
        label: 'SHORT_LINKS.MENU.CAMPAIGNS',
        icon: 'i-lucide-megaphone',
        to: linkTo('short_links_campaigns'),
        count: 0,
        isActive: false,
      },
    ]);
    expect(wrapper.findComponent(SidebarAreaPanel).exists()).toBe(false);
  });

  it('lights the entry of the screen the person is on', async () => {
    const wrapper = await mountLinks();
    expect(
      await litOnEach(wrapper, [
        'short_links',
        'short_links_report',
        'short_links_campaigns',
      ])
    ).toEqual([
      ['short_links', ['short-links']],
      ['short_links_report', ['short-links-report']],
      ['short_links_campaigns', ['short-links-campaigns']],
    ]);
  });

  it('keeps the settings at the foot for who also has the Chat', async () => {
    const wrapper = await mountLinks();
    expect(railOf(wrapper).props('settings')).toMatchObject({
      to: { name: 'nav_hub', params: { hub: 'settings' } },
      isActive: false,
    });
  });

  it('stays out of the menus of the other systems', async () => {
    const chat = await mountSidebar({ systems: EVERY_SYSTEM });
    expect(entriesOf(chat)).toEqual([]);
    expect(areaNames(chat)).toHaveLength(5);

    const social = await mountSidebar({
      systems: EVERY_SYSTEM,
      path: SOCIAL_HOME,
    });
    expect(entryKeys(social)).toEqual(['social-home']);
  });

  describe('for who has only this system', () => {
    const mountOnlyLinks = options =>
      mountSidebar({ systems: ['links'], ...options });

    it('is the menu on every screen, without the settings', async () => {
      const wrapper = await mountOnlyLinks();
      expect(areasOf(wrapper)).toEqual([]);
      expect(entryKeys(wrapper)).toEqual(SCREENS);
      expect(railOf(wrapper).props('settings')).toBeNull();
    });

    it('asks the server for nothing of the other systems', async () => {
      const wrapper = await mountOnlyLinks({
        role: 'agent',
        path: LINKS_HOME,
        googleReviews: true,
      });
      const asked = wrapper.vm.$store.dispatch.mock.calls.map(([name]) => name);

      expect(
        asked.filter(
          name =>
            !['inboxes/get', 'sidebarSortPreferences/initialize'].includes(name)
        )
      ).toEqual([]);
      expect(CrmAiAuditAPI.mySummary).not.toHaveBeenCalled();
      expect(wrapper.findComponent(CrmAlertsWatcher).exists()).toBe(false);
      expect(wrapper.findComponent(GoogleReviewsWatcher).exists()).toBe(false);
    });
  });

  it('keeps its menu on the settings for who came from it', async () => {
    sessionStorage.setItem('cw_system:1:2', 'links');
    const wrapper = await mountSidebar({
      path: '/app/accounts/1/hub/settings',
      systems: EVERY_SYSTEM,
    });
    expect(areasOf(wrapper)).toEqual([]);
    expect(entryKeys(wrapper)).toEqual(SCREENS);
    expect(litKeys(wrapper)).toEqual([]);
    expect(railOf(wrapper).props('settings').isActive).toBe(true);
  });

  it('shows the menu of the Chat on the settings once the system is gone', async () => {
    sessionStorage.setItem('cw_system:1:2', 'links');
    const wrapper = await mountSidebar({
      path: '/app/accounts/1/hub/settings',
    });
    expect(entriesOf(wrapper)).toEqual([]);
    expect(areaNames(wrapper)).toHaveLength(5);
  });

  it('has neither the search nor the organizer of the menu', async () => {
    const wrapper = await mountLinks({
      stubs: {
        SidebarAreaRail: {
          template:
            '<div><slot name="system" /><slot name="tools" /><slot name="profile" /></div>',
        },
      },
    });
    expect(wrapper.findComponent(SidebarSystemSwitcher).exists()).toBe(true);
    expect(wrapper.findComponent(SidebarSearchRow).exists()).toBe(false);
    expect(wrapper.getComponent(SidebarProfileMenu).props('canOrganize')).toBe(
      false
    );
  });

  it('gives the list of a phone its three screens', async () => {
    const { innerWidth } = window;
    window.innerWidth = 375;
    try {
      const wrapper = await mountLinks({
        path: '/app/accounts/1/short_links_report',
      });
      const menu = wrapper.getComponent(SidebarMobileAreas);
      expect(menu.props('areas')).toEqual([]);
      expect(menu.props('overview')).toBeNull();
      expect(menu.props('needsYou')).toBeNull();
      expect(
        menu.props('entries').map(({ key, isActive }) => [key, isActive])
      ).toEqual([
        ['short-links', false],
        ['short-links-report', true],
        ['short-links-campaigns', false],
      ]);
    } finally {
      window.innerWidth = innerWidth;
    }
  });
});

describe('Sidebar arranged by the person', () => {
  const layout = {
    sections: ['crm', 'service'],
    items: { crm: ['Contacts', 'CRM Funnels'] },
    hidden_sections: ['analysis'],
    hidden_items: ['CRM AI Agents', 'Leads'],
  };

  it('follows the saved order and leaves out what is hidden', async () => {
    const wrapper = await mountSidebar({ layout });
    expect(areaNames(wrapper)).toEqual(['crm', 'marketing', 'ai', 'service']);
    expect(itemsOf(wrapper, 'crm')).toEqual([
      'Contacts',
      'CRM Reminders',
      'CRM Followups',
      'CRM Funnels',
      'See all crm',
    ]);
    expect(itemsOf(wrapper, 'ai')).not.toContain('CRM AI Agents');
  });

  it('lights "See all" on a hidden screen', async () => {
    const wrapper = await mountSidebar({ layout });
    expect(entryNamed(wrapper, 'See all ai').activeOn).toContain(
      'crm_ai_agents_index'
    );
  });

  // The hub cards know only the lists; the details come from the hidden entry.
  it('lights "See all" on every screen of a hidden entry', async () => {
    const all = await mountSidebar();
    const groups = ['service', 'crm', 'marketing', 'ai', 'analysis'].map(
      section => [
        section,
        itemsOf(all, section)
          .filter(name => !name.startsWith('See all'))
          .map(name => entryNamed(all, name)),
      ]
    );
    const names = groups.flatMap(([, entries]) => entries.map(e => e.name));
    const wrapper = await mountSidebar({ layout: { hidden_items: names } });
    expect(names).toEqual(
      expect.arrayContaining(['Conversation', 'CRM Funnels', 'Contacts'])
    );
    groups.forEach(([section, entries]) => {
      expect(itemsOf(wrapper, section)).toEqual([`See all ${section}`]);
      expect(entryNamed(wrapper, `See all ${section}`).activeOn).toEqual(
        expect.arrayContaining(entries.flatMap(routesOf).filter(Boolean))
      );
    });
  });

  it('keeps a screen with the entry that is still on the menu', async () => {
    const wrapper = await mountSidebar({
      layout: { hidden_items: ['CRM Funnels'] },
    });
    const seeAll = entryNamed(wrapper, 'See all crm').activeOn;
    entryNamed(wrapper, 'CRM Followups').activeOn.forEach(route =>
      expect(seeAll).not.toContain(route)
    );
  });

  it('ignores the groups and screens of the old menu in a saved layout', async () => {
    const wrapper = await mountSidebar({
      layout: {
        sections: ['channels', 'analysis', 'google_business', 'service'],
        items: {
          channels: ['WhatsApp Flows', 'Connections'],
          ai: ['CRM Chatbots', 'CRM AI Routers', 'CRM AI Knowledge'],
          social: ['Social Library', 'Social Stories'],
        },
        hidden_sections: ['google_business'],
        hidden_items: ['Connections', 'Twilio Dialer', 'CRM Chatbots'],
      },
    });
    expect(areaNames(wrapper)).toEqual(
      expect.arrayContaining(['service', 'crm', 'marketing', 'ai', 'analysis'])
    );
    expect(areaNames(wrapper)).toHaveLength(5);
    expect(itemsOf(wrapper, 'ai')).toEqual(
      expect.arrayContaining(['CRM AI Team', 'CRM AI Agents'])
    );
    expect(itemsOf(wrapper, 'service')).toContain('Call Log');
  });

  it('never shows a screen the person may not open', async () => {
    const wrapper = await mountSidebar({
      role: 'agent',
      layout: { items: { marketing: ['CRM Ads'] } },
    });
    expect(entryNamed(wrapper, 'CRM Ads')).toBeUndefined();
  });

  it('opens the organizer from the menu of the person', async () => {
    const open = vi.fn();
    const wrapper = await mountSidebar({
      stubs: {
        SidebarOrganizer: { methods: { open }, template: '<i />' },
        SidebarAreaRail: { template: '<div><slot name="profile" /></div>' },
      },
    });
    expect(wrapper.text()).not.toContain('NAV_HUB.ORGANIZE.OPEN');
    wrapper.getComponent(SidebarProfileMenu).vm.$emit('organizeMenu');
    expect(open).toHaveBeenCalledTimes(1);
  });

  it('saves the arrangement, and clears it when it is the default', async () => {
    const wrapper = await mountSidebar({ layout });
    const organizer = wrapper.getComponent(SidebarOrganizer);
    const sections = organizer.props('sections');
    expect(sections.find(s => s.name === 'analysis').isShown).toBe(false);
    organizer.vm.$emit('save', { sections, isDefault: false });
    const saved = updateUISettings.mock.calls[0][0].sidebar_layout;
    expect(saved.sections.slice(0, 2)).toEqual(['crm', 'marketing']);
    expect(saved.hidden_sections).toEqual(['analysis']);
    expect(saved.hidden_items.sort()).toEqual(['CRM AI Agents', 'Leads']);
    organizer.vm.$emit('save', { sections, isDefault: true });
    expect(updateUISettings).toHaveBeenLastCalledWith({ sidebar_layout: null });
  });

  // The Social media system has no organizer: its few screens always show.
  it('leaves the social networks out of the organizer and ignores what was hidden of them', async () => {
    const options = {
      googleReviews: true,
      inboxes: [
        { id: 4, channel_type: 'Channel::Instagram', reads_comments: true },
      ],
      layout: {
        hidden_sections: ['google_business'],
        hidden_items: ['Instagram Comments'],
      },
    };
    const chat = await mountSidebar(options);
    expect(
      chat
        .getComponent(SidebarOrganizer)
        .props('sections')
        .map(({ name }) => name)
    ).toEqual(['service', 'crm', 'marketing', 'ai', 'analysis']);

    const social = await mountSidebar({ ...options, path: SOCIAL_HOME });
    expect(entryKeys(social)).toEqual([
      'social-home',
      'social-posts',
      'instagram-comments',
      'google-reviews',
    ]);
  });

  // One account has Instagram, the other does not: the same person uses both.
  it('keeps the order of screens this account does not have', async () => {
    const other = { items: { social: ['Stories', 'Publications'] } };
    const wrapper = await mountSidebar({ layout: other });
    const organizer = wrapper.getComponent(SidebarOrganizer);
    const sections = organizer.props('sections');
    expect(sections.map(({ name }) => name)).not.toContain('social');
    expect(organizer.props('hasSavedLayout')).toBe(true);
    organizer.vm.$emit('save', { sections, isDefault: true });
    expect(
      updateUISettings.mock.calls[0][0].sidebar_layout.items.social
    ).toEqual(['Stories', 'Publications']);
    organizer.vm.$emit('save', {
      sections,
      isDefault: true,
      isRestored: true,
    });
    expect(updateUISettings).toHaveBeenLastCalledWith({ sidebar_layout: null });
  });
});

describe('Sidebar conversations', () => {
  const PHONE = {
    id: 12,
    name: 'Telefone',
    channel_type: 'Channel::TwilioVoice',
  };
  const EMAIL = { id: 4, name: 'E-mail', channel_type: 'Channel::Email' };
  const WHATSAPP = { id: 3, name: 'Vendas', channel_type: 'Channel::Whatsapp' };
  const conversationItem = (wrapper, name) =>
    entryNamed(wrapper, 'Conversation').children.find(
      child => child.name === name
    );

  it('lists only the inboxes with conversations in "Canais"', async () => {
    const wrapper = await mountSidebar({ inboxes: [PHONE, EMAIL, WHATSAPP] });
    const channels = conversationItem(wrapper, 'Channels').children;
    expect(channels.map(({ label }) => label)).toEqual(['Vendas']);
    expect(itemsOf(wrapper, 'service')).toEqual(
      expect.arrayContaining(['Call Log', 'Webmail'])
    );
  });

  // SidebarSubGroup hides a group without children.
  it('leaves "Canais" without children when there are only phone and email inboxes', async () => {
    const wrapper = await mountSidebar({ inboxes: [PHONE, EMAIL] });
    expect(conversationItem(wrapper, 'Channels').children).toEqual([]);
  });

  it('shows the open and pending conversations, not the unread ones', async () => {
    const wrapper = await mountSidebar({
      inboxes: [PHONE, EMAIL, WHATSAPP],
      allUnread: 5,
      activeCount: 7,
    });
    expect(conversationItem(wrapper, 'All').badgeCount).toBe(7);
    // Also on the name of the group, for when it is closed.
    expect(entryNamed(wrapper, 'Conversation').unreadCount).toBe(7);
    expect(areaNamed(wrapper, 'service').count).toBe(7);
  });

  it('lights "Ligações" while a phone call is open', async () => {
    const wrapper = await mountSidebar({ inboxes: [PHONE] });
    expect(entryNamed(wrapper, 'Call Log').activeOn).toEqual([
      'call_log',
      'call_conversation',
    ]);
  });
});

describe('Sidebar counts', () => {
  it('adds up on the icon of the area what waits in its screens', async () => {
    const wrapper = await mountSidebar({
      activeCount: 5,
      googleReviews: true,
      counts: { alerts: 2, webmail: 3, reviews: 4 },
    });
    expect(areasOf(wrapper).map(({ name, count }) => [name, count])).toEqual([
      ['service', 8],
      ['crm', 0],
      ['marketing', 0],
      ['ai', 0],
      ['analysis', 0],
    ]);
  });

  it('shows on a screen of a system without areas what waits in it', async () => {
    const wrapper = await mountSidebar({
      path: SOCIAL_HOME,
      activeCount: 5,
      googleReviews: true,
      inboxes: [
        { id: 4, channel_type: 'Channel::Instagram', reads_comments: true },
      ],
      counts: { alerts: 2, webmail: 3, reviews: 4 },
    });
    expect(entriesOf(wrapper).map(({ key, count }) => [key, count])).toEqual([
      ['social-home', 0],
      ['social-posts', 0],
      ['instagram-comments', 0],
      ['google-reviews', 4],
    ]);
  });

  it('leaves out what the person hid or may not open', async () => {
    const wrapper = await mountSidebar({
      activeCount: 5,
      counts: { alerts: 2, webmail: 3 },
      layout: { hidden_items: ['Webmail'] },
    });
    expect(areaNamed(wrapper, 'service').count).toBe(5);
  });
});

describe('Sidebar open area', () => {
  const at = name => `/app/accounts/1/${name}`;
  const panelOf = wrapper => wrapper.findComponent(SidebarAreaPanel);

  it('shows only the screens of the open area next to the rail', async () => {
    const wrapper = await mountSidebar({ path: at('crm_reminders') });
    expect(railOf(wrapper).props('activeArea')).toBe('crm');
    expect(panelOf(wrapper).props('items')).toEqual(
      areaNamed(wrapper, 'crm').items
    );
    await wrapper.vm.$router.push(at('activity_log'));
    expect(railOf(wrapper).props('activeArea')).toBe('analysis');
    expect(panelOf(wrapper).props('label')).toBe('NAV_HUB.SIDEBAR.ANALYSIS');
  });

  it('reopens each area on the last screen used, also after a reload', async () => {
    const wrapper = await mountSidebar({ path: at('crm_reminders') });
    expect(areaNamed(wrapper, 'crm').to).toMatchObject({
      name: 'crm_reminders',
    });
    expect(areaNamed(wrapper, 'analysis').to).toMatchObject({
      name: 'account_overview_reports',
    });
    await wrapper.vm.$router.push(at('activity_log'));
    const reloaded = await mountSidebar({ path: at('inbox_view') });
    expect(areaNamed(reloaded, 'crm').to).toMatchObject({
      name: 'crm_reminders',
    });
    expect(areaNamed(reloaded, 'analysis').to).toMatchObject({
      name: 'activity_log',
    });
  });

  it('shows the screens of a hidden area when its address is opened', async () => {
    const wrapper = await mountSidebar({
      path: at('activity_log'),
      layout: { hidden_sections: ['analysis'] },
    });
    expect(areaNames(wrapper)).not.toContain('analysis');
    expect(panelOf(wrapper).props('label')).toBe('NAV_HUB.SIDEBAR.ANALYSIS');
  });

  it('offers what waits on its own, outside the areas, with its count', async () => {
    const wrapper = await mountSidebar({
      path: at('needs_you'),
      counts: { alerts: 2 },
    });

    expect(railOf(wrapper).props('needsYou')).toMatchObject({
      label: 'NEEDS_YOU.SIDEBAR',
      to: { name: 'needs_you' },
      count: 2,
      isActive: true,
    });
  });

  it('keeps only the rail with the menu folded and floats the area under the mouse', async () => {
    const wrapper = await mountSidebar({
      path: at('crm_reminders'),
      width: 56,
    });
    expect(panelOf(wrapper).exists()).toBe(false);
    railOf(wrapper).vm.$emit('hover', 'marketing');
    await flushPromises();
    expect(wrapper.get('[data-area-panel]').attributes('data-area-panel')).toBe(
      'floating'
    );
    expect(panelOf(wrapper).props('label')).toBe('NAV_HUB.SIDEBAR.MARKETING');
    railOf(wrapper).vm.$emit('hover', null);
    await flushPromises();
    expect(panelOf(wrapper).exists()).toBe(false);
  });
});

describe('Sidebar on a phone', () => {
  const { innerWidth } = window;
  beforeEach(() => {
    window.innerWidth = 375;
  });
  afterEach(() => {
    window.innerWidth = innerWidth;
  });

  it('gives the list of areas the same areas, counts and settings', async () => {
    const wrapper = await mountSidebar({
      path: '/app/accounts/1/crm_reminders',
      activeCount: 5,
    });
    expect(wrapper.findComponent(SidebarAreaRail).exists()).toBe(false);
    const menu = wrapper.getComponent(SidebarMobileAreas);
    expect(menu.props('areas').map(({ name }) => name)).toEqual([
      'service',
      'crm',
      'marketing',
      'ai',
      'analysis',
    ]);
    expect(menu.props('areas')[0].count).toBe(5);
    expect(menu.props('activeArea')).toBe('crm');
    expect(menu.props('settings').to).toMatchObject({ name: 'nav_hub' });
    expect(menu.props('entries')).toEqual([]);
  });

  it('gives the list the screens of a system without areas', async () => {
    const wrapper = await mountSidebar({
      path: SOCIAL_HOME,
      googleReviews: true,
      counts: { reviews: 4 },
    });
    const menu = wrapper.getComponent(SidebarMobileAreas);
    expect(menu.props('areas')).toEqual([]);
    expect(menu.props('overview')).toBeNull();
    expect(menu.props('needsYou')).toBeNull();
    expect(
      menu
        .props('entries')
        .map(({ key, count, isActive }) => [key, count, isActive])
    ).toEqual([
      ['social-home', 0, true],
      ['google-reviews', 4, false],
    ]);
    expect(menu.props('settings').to).toMatchObject({
      name: 'nav_hub',
      params: { hub: 'settings' },
    });
  });

  it('leaves the settings out of the list for who has no Chat', async () => {
    const wrapper = await mountSidebar({
      path: SOCIAL_HOME,
      systems: ['social'],
    });
    expect(wrapper.getComponent(SidebarMobileAreas).props('settings')).toBe(
      null
    );
  });
});
