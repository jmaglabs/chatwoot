import { flushPromises, shallowMount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import { ref } from 'vue';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useUISettings } from 'dashboard/composables/useUISettings';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import { dialerRequest } from 'dashboard/composables/useTwilioDialer';
import { NAV_HUBS, hubRouteNames } from 'dashboard/helper/navigationHubs';
import Sidebar from '../Sidebar.vue';
import SidebarOrganizer from '../SidebarOrganizer.vue';
import SidebarProfileMenu from '../SidebarProfileMenu.vue';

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
  crm_ai_team_settings: ADMIN,
  crm_ai_team_activity: AI_TEAM,
  crm_ai_agents_index: ADMIN,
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
  crm_ai_team_activity: 'ai_agents',
  crm_ai_agents_index: 'ai_agents',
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
        meta: { permissions, featureFlag: FLAGS[name] },
        component: page,
      })),
    ],
  });

const buildStore = (role, inboxes = [], allUnread = 0, googleReviews = false) =>
  createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getCurrentUserID: () => 2,
      getCurrentRole: () => role,
      'accounts/isFeatureEnabledonAccount': () => () => false,
      'accounts/isRTL': () => false,
      'globalConfig/isACustomBrandedInstance': () => false,
      'conversationUnreadCounts/getAllUnreadCount': () => allUnread,
      'crmAlerts/getOpenCount': () => 0,
      'googleBusinessReviews/isAvailable': () => googleReviews,
      'googleBusinessReviews/getAwaitingCount': () => 0,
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

const SidebarSectionStub = {
  name: 'SidebarSection',
  props: ['name', 'label', 'isFolded'],
  emits: ['toggle'],
  template: '<li :data-section="name"><slot /></li>',
};
const SidebarGroupStub = {
  name: 'SidebarGroup',
  props: [
    'name',
    'label',
    'icon',
    'to',
    'activeOn',
    'action',
    'children',
    'getterKeys',
  ],
  template: '<i :data-item="name" />',
};

let updateUISettings;
const mountSidebar = async ({
  role = 'administrator',
  folded = [],
  layout,
  offFlags = [],
  inboxes = [],
  auditShared = false,
  allUnread = 0,
  googleReviews = false,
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
    }),
    updateUISettings,
  });
  const router = buildRouter();
  await router.push('/');
  await router.isReady();
  const store = buildStore(role, inboxes, allUnread, googleReviews);
  vi.spyOn(store, 'dispatch').mockResolvedValue();
  const wrapper = shallowMount(Sidebar, {
    global: {
      plugins: [router, store],
      stubs: {
        SidebarSection: SidebarSectionStub,
        SidebarGroup: SidebarGroupStub,
        ...stubs,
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
      'marketing',
      'ai',
      'channels',
      'analysis',
    ]);
    expect(itemsOf(wrapper, 'service')).toEqual([
      'Conversation',
      'CRM Attendance',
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
      'CRM AI Routers',
      'CRM Chatbots',
      'See all ai',
    ]);
    expect(itemsOf(wrapper, 'channels')).toEqual([
      'Connections',
      'WhatsApp Templates',
      'WhatsApp Flows',
    ]);
    expect(itemsOf(wrapper, 'analysis')).toEqual([
      'Overview Reports',
      'Ratings',
      'Activity Log',
      'See all analysis',
    ]);
  });

  it('has Google Business only when the account uses a profile, with the ones to answer', async () => {
    const wrapper = await mountSidebar({ role: 'agent', googleReviews: true });
    expect(sectionNames(wrapper).slice(0, 2)).toEqual([
      'service',
      'google_business',
    ]);
    expect(itemsOf(wrapper, 'google_business')).toEqual(['Google Reviews']);
    expect(groupNamed(wrapper, 'Google Reviews').props('getterKeys')).toEqual({
      count: 'googleBusinessReviews/getAwaitingCount',
    });
  });

  it('has the rest of Google Business only for an administrator', async () => {
    const wrapper = await mountSidebar({
      role: 'administrator',
      googleReviews: true,
    });
    expect(itemsOf(wrapper, 'google_business')).toEqual([
      'Google Reviews',
      'Google Posts',
      'Google Numbers',
      'Google Profile',
      'Google Photos',
    ]);
  });

  it('shows the AI alerts nobody took on Atendimento, the one page for them', async () => {
    const wrapper = await mountSidebar({ role: 'agent' });
    const attendance = groupNamed(wrapper, 'CRM Attendance');
    expect(attendance.props('getterKeys')).toEqual({
      count: 'crmAlerts/getOpenCount',
    });
    expect(attendance.props('activeOn')).toEqual([
      'crm_attendance',
      'crm_attendance_case',
    ]);
    expect(groupNamed(wrapper, 'CRM Alerts')).toBeUndefined();
  });

  it('lights up the right AI item on each AI screen', async () => {
    const wrapper = await mountSidebar();
    const ai = ['CRM AI Agents', 'CRM AI Knowledge', 'CRM AI Routers'].map(
      name => groupNamed(wrapper, name)
    );
    expect(ai.map(item => item.props('activeOn'))).toEqual([
      ['crm_ai_agents_index', 'crm_ai_agents_new', 'crm_ai_agents_edit'],
      ['crm_ai_knowledge', 'crm_ai_memory'],
      ['crm_ai_routers_index', 'crm_ai_routers_new', 'crm_ai_routers_edit'],
    ]);
    expect(new Set(ai.map(item => item.props('icon'))).size).toBe(3);
    const seeAll = groupNamed(wrapper, 'See all ai').props('activeOn');
    expect(seeAll).not.toContain('crm_ai_agents_index');
    expect(seeAll).not.toContain('crm_ai_routers_index');
    expect(seeAll).not.toContain('crm_ai_knowledge');
    expect(seeAll).not.toContain('crm_ai_memory');
  });

  it('opens the AI knowledge right after the agents, with its own icon', async () => {
    const wrapper = await mountSidebar();
    const knowledge = groupNamed(wrapper, 'CRM AI Knowledge');
    expect(knowledge.props('to')).toMatchObject({ name: 'crm_ai_knowledge' });
    expect(knowledge.props('label')).toBe('CRM_AI_KNOWLEDGE.PAGE_TITLE');
    expect(knowledge.props('icon')).not.toBe(
      groupNamed(wrapper, 'Portals').props('icon')
    );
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
    const seeAll = groupNamed(wrapper, 'See all ai').props('activeOn');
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
    // The AI settings belong to the AI group, not to the settings footer.
    expect(groupNamed(wrapper, 'Settings').props('activeOn')).not.toContain(
      'settings_ai'
    );
  });

  it('hides the AI items when the AI agents resource is off', async () => {
    const wrapper = await mountSidebar({ offFlags: ['ai_agents'] });
    expect(itemsOf(wrapper, 'ai')).toEqual(['CRM Chatbots', 'See all ai']);
    // The AI settings (keys of the AI without an agent too) are a card of
    // "Ver tudo em IA": the link stays with every AI resource off.
    const none = await mountSidebar({ offFlags: ['ai_agents', 'chatbots'] });
    expect(itemsOf(none, 'ai')).toEqual(['See all ai']);
  });

  it('shows the chatbots only with their resource on', async () => {
    const wrapper = await mountSidebar({ offFlags: ['chatbots'] });
    expect(itemsOf(wrapper, 'ai')).not.toContain('CRM Chatbots');
    const on = await mountSidebar();
    expect(groupNamed(on, 'CRM Chatbots').props('activeOn')).toEqual([
      'crm_chatbots',
      'crm_chatbot',
    ]);
  });

  it('puts the Caixa de Entrada first, above every section', async () => {
    const wrapper = await mountSidebar({ role: 'agent' });
    const first = wrapper.get('nav ul').element.firstElementChild;
    expect(first.getAttribute('data-item')).toBe('Inbox');
    expect(wrapper.find('[data-section] [data-item="Inbox"]').exists()).toBe(
      false
    );
    const inbox = groupNamed(wrapper, 'Inbox');
    expect(inbox.props('to')).toMatchObject({ name: 'inbox_view' });
    expect(inbox.props('getterKeys')).toEqual({
      count: 'notifications/getUnreadCount',
    });
    expect(inbox.props('activeOn')).toEqual([
      'inbox_view',
      'inbox_view_conversation',
    ]);
  });

  it('hides the Caixa de Entrada when the inbox hub resource is off', async () => {
    const wrapper = await mountSidebar({ offFlags: ['inbox_hub'] });
    expect(groupNamed(wrapper, 'Inbox')).toBeUndefined();
    expect(groupNamed(wrapper, 'Settings')).toBeDefined();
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
    // Follow-ups live in CRM now: an agent has no AI screen left.
    expect(sectionNames(wrapper)).toEqual(['service', 'crm']);
  });

  it('puts the follow-ups in CRM, right after the reminders', async () => {
    const admin = await mountSidebar();
    const crm = itemsOf(admin, 'crm');
    expect(crm.indexOf('CRM Followups')).toBe(crm.indexOf('CRM Reminders') + 1);
    expect(itemsOf(admin, 'ai')).not.toContain('CRM Followups');
    const followups = groupNamed(admin, 'CRM Followups');
    expect(followups.props('to')).toMatchObject({ name: 'crm_followups' });
    expect(followups.props('icon')).toBe('i-lucide-workflow');
    expect(followups.props('activeOn')).toEqual(
      expect.arrayContaining(['crm_followups', 'crm_followup_queue'])
    );
    // Its screens light the item itself, never "See all".
    const seeAll = groupNamed(admin, 'See all crm').props('activeOn');
    expect(seeAll).not.toContain('crm_followups');
    expect(seeAll).not.toContain('crm_followup_queue');

    // Agents go straight to the queue: the flows are for administrators.
    const agent = await mountSidebar({ role: 'agent' });
    expect(itemsOf(agent, 'crm')).toContain('CRM Followups');
    expect(groupNamed(agent, 'CRM Followups').props('to')).toMatchObject({
      name: 'crm_followup_queue',
    });
  });

  it.each(['administrator', 'agent'])(
    'keeps the goals out of the menu and lights "See all" on their page (%s)',
    async role => {
      const wrapper = await mountSidebar({ role });
      expect(groupNamed(wrapper, 'CRM Goals')).toBeUndefined();
      expect(groupNamed(wrapper, 'See all crm').props('activeOn')).toContain(
        'crm_goals'
      );
    }
  );

  it('gives an agent the daily screens and the settings hub, nothing of admin', async () => {
    const wrapper = await mountSidebar({ role: 'agent' });
    expect(itemsOf(wrapper, 'service')).toEqual([
      'Conversation',
      'CRM Attendance',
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
    const items = wrapper
      .findAll('[data-section] [data-item]')
      .map(i => i.attributes('data-item'));
    ['CRM AI Agents', 'Connections', 'Webhooks', 'Portals']
      .concat(['CRM AI Knowledge', 'CRM AI Activity', 'CRM AI Audit'])
      .concat(['CRM Ads', 'Campaigns', 'WhatsApp Templates'])
      .concat(['Overview Reports', 'Ratings'])
      .concat(['Activity Log', 'See all analysis'])
      .forEach(name => expect(items).not.toContain(name));
    // The settings hub opens for agents (profile and the cards they may use).
    expect(groupNamed(wrapper, 'Settings')).toBeTruthy();
  });

  it('gives an agent their audit summary only when the administrator shares it', async () => {
    const hidden = await mountSidebar({ role: 'agent' });
    expect(CrmAiAuditAPI.mySummary).toHaveBeenCalledWith({ check: true });
    expect(groupNamed(hidden, 'CRM AI Audit')).toBeUndefined();

    const shared = await mountSidebar({ role: 'agent', auditShared: true });
    expect(itemsOf(shared, 'ai')).toContain('CRM AI Audit');
    // It opens the report tab of Uso e auditoria da IA, their summary.
    const summary = groupNamed(shared, 'CRM AI Audit');
    expect(summary.props('to')).toMatchObject({
      name: 'crm_ai_activity',
      query: { aba: 'resumo' },
    });
    expect(summary.props('activeOn')).toEqual([
      'crm_ai_activity',
      'crm_ai_audit',
    ]);
    expect(itemsOf(shared, 'ai')).not.toContain('CRM AI Activity');
  });

  it('never asks for the shared summary for an administrator', async () => {
    const wrapper = await mountSidebar();
    expect(CrmAiAuditAPI.mySummary).not.toHaveBeenCalled();
    expect(itemsOf(wrapper, 'ai')).not.toContain('CRM AI Audit');
    // Uso e auditoria is a card of "Ver tudo em IA" for them.
    expect(groupNamed(wrapper, 'See all ai').props('activeOn')).toContain(
      'crm_ai_activity'
    );
  });

  it('shows the Discador only when the account has a Twilio voice inbox', async () => {
    const voiceInbox = {
      id: 3,
      name: 'Comercial',
      channel_type: 'Channel::TwilioVoice',
    };
    const agent = await mountSidebar({ role: 'agent', inboxes: [voiceInbox] });
    expect(itemsOf(agent, 'service')).toEqual([
      'Conversation',
      'CRM Attendance',
      'Twilio Dialer',
      'Call Log',
      'Webmail',
      'See all service',
    ]);
    // It opens the window over the screen and lights up nowhere.
    const dialer = groupNamed(agent, 'Twilio Dialer').props();
    expect(dialer.activeOn).toBeUndefined();
    dialer.action();
    expect(dialerRequest.value).toEqual({
      inboxId: null,
      number: '',
    });
    const withoutVoice = await mountSidebar({ role: 'agent' });
    expect(itemsOf(withoutVoice, 'service')).not.toContain('Twilio Dialer');
  });

  it('always shows the calls page, also without a voice inbox', async () => {
    const wrapper = await mountSidebar({ role: 'agent' });
    expect(groupNamed(wrapper, 'Call Log').props()).toMatchObject({
      to: { name: 'call_log' },
      activeOn: ['call_log', 'call_conversation'],
    });
  });

  describe('social networks', () => {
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

    it.each([
      ['only Instagram', [INSTAGRAM]],
      ['only Facebook', [FACEBOOK]],
      ['both', [INSTAGRAM, FACEBOOK]],
    ])('has its own section below the service with %s', async (_, inboxes) => {
      const wrapper = await mountSidebar({ inboxes });
      expect(sectionNames(wrapper).slice(0, 3)).toEqual([
        'service',
        'social',
        'crm',
      ]);
      expect(itemsOf(wrapper, 'social')).toEqual([
        'Social Posts',
        'Social Stories',
        'Instagram Comments',
        'Comment Automations',
        'Social Library',
        'See all social',
      ]);
      expect(itemsOf(wrapper, 'service')).not.toContain('Instagram Comments');
      expect(groupNamed(wrapper, 'See all social').props('to')).toMatchObject({
        name: 'nav_hub',
        params: { hub: 'social' },
      });
    });

    it('gives an agent only the comments', async () => {
      const wrapper = await mountSidebar({
        role: 'agent',
        inboxes: [INSTAGRAM],
      });
      expect(itemsOf(wrapper, 'social')).toEqual([
        'Instagram Comments',
        'See all social',
      ]);
    });

    it('lights the automations item, not the comments, on its screens', async () => {
      const wrapper = await mountSidebar({ inboxes: [INSTAGRAM] });
      expect(groupNamed(wrapper, 'Instagram Comments').props()).toMatchObject({
        to: { name: 'instagram_comments' },
        activeOn: ['instagram_comments'],
      });
      expect(groupNamed(wrapper, 'Comment Automations').props()).toMatchObject({
        to: { name: 'instagram_comment_automations' },
        activeOn: [
          'instagram_comment_automations',
          'instagram_comment_automations_new',
          'instagram_comment_automations_edit',
          'instagram_comment_automations_history',
        ],
      });
      // The Messenger tab is a screen of the connections.
      expect(groupNamed(wrapper, 'See all social').props('activeOn')).toEqual(
        []
      );
    });

    it.each([
      ['no inbox', {}],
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
    ])('hides the whole section with %s', async (_, options) => {
      const wrapper = await mountSidebar(options);
      expect(sectionNames(wrapper)).not.toContain('social');
      expect(groupNamed(wrapper, 'Instagram Comments')).toBeUndefined();
    });

    it('keeps Facebook while only the Instagram resource is off', async () => {
      const wrapper = await mountSidebar({
        inboxes: [FACEBOOK],
        offFlags: ['channel_instagram'],
      });
      expect(itemsOf(wrapper, 'social')).toContain('Instagram Comments');
    });
  });

  it('hides the Webmail when the webmail resource is off', async () => {
    const wrapper = await mountSidebar({ offFlags: ['webmail'] });
    expect(itemsOf(wrapper, 'service')).not.toContain('Webmail');
    expect(itemsOf(wrapper, 'service')).toContain('Conversation');
  });

  it('hides the Discador when the Twilio resource is off', async () => {
    const wrapper = await mountSidebar({
      role: 'agent',
      inboxes: [{ id: 3, channel_type: 'Channel::TwilioVoice' }],
      offFlags: ['channel_twilio'],
    });
    expect(itemsOf(wrapper, 'service')).not.toContain('Twilio Dialer');
    expect(itemsOf(wrapper, 'service')).toContain('Conversation');
  });

  it('lights "See all" only on screens without their own entry', async () => {
    const wrapper = await mountSidebar();
    const crm = groupNamed(wrapper, 'See all crm').props('activeOn');
    expect(crm).toContain('settings_data_imports');
    ['crm_funnels', 'crm_funnels_manage', 'contacts_dashboard_index']
      .concat(['leads_dashboard_index', 'crm_lead_rules', 'crm_ads'])
      .concat(['companies_dashboard_show', 'campaigns_whatsapp_index'])
      .forEach(name => expect(crm).not.toContain(name));

    const settings = groupNamed(wrapper, 'Settings').props('activeOn');
    expect(settings).toContain('agent_list');
    expect(settings).toContain('settings_teams_edit');
    // Webhooks left the menu (21/12): a card of the settings hub.
    expect(settings).toContain('settings_integrations_webhook');
    const marketing = groupNamed(wrapper, 'See all marketing').props(
      'activeOn'
    );
    expect(marketing).toContain('meta_capi_settings');
    expect(marketing).toContain('google_ads_settings');
    expect(crm).not.toContain('meta_capi_settings');
    ['crm_ads', 'crm_ad', 'campaigns_whatsapp_index', 'portals_index']
      .concat(['settings_whatsapp_flows', 'settings_templates'])
      .forEach(name => expect(marketing).not.toContain(name));
    expect(settings).not.toContain('settings_inbox_list');
    expect(settings).not.toContain('canned_list');
    // Labels belong to Atendimento: only one entry lights up.
    expect(settings).not.toContain('labels_list');
    expect(crm).not.toContain('labels_list');
  });

  it('keeps the settings of the service only on "Ver tudo em Atendimento"', async () => {
    const wrapper = await mountSidebar({ role: 'agent' });
    expect(groupNamed(wrapper, 'Canned Responses')).toBeUndefined();
    const seeAll = groupNamed(wrapper, 'See all service');
    expect(seeAll.props('to')).toMatchObject({
      name: 'nav_hub',
      params: { hub: 'service' },
    });
    expect(seeAll.props('activeOn')).toEqual(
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
    ['home', 'crm_attendance', 'call_log', 'webmail_dashboard']
      .concat(['settings_templates'])
      .forEach(name => expect(seeAll.props('activeOn')).not.toContain(name));
  });

  it('lights exactly one entry on every screen of the hubs', async () => {
    const wrapper = await mountSidebar({
      inboxes: [
        { id: 3, channel_type: 'Channel::TwilioVoice' },
        { id: 4, channel_type: 'Channel::Instagram', reads_comments: true },
      ],
    });
    const namesOf = entry => [
      entry.to?.name,
      ...(entry.activeOn || []),
      ...(entry.children || []).flatMap(namesOf),
    ];
    const groups = wrapper
      .findAllComponents(SidebarGroupStub)
      .map(group => [group.props('name'), namesOf(group.props())]);
    const wrong = NAV_HUBS.flatMap(hubRouteNames)
      .map(route => [
        route,
        groups.filter(([, names]) => names.includes(route)).map(([n]) => n),
      ])
      .filter(([, lit]) => lit.length !== 1);
    expect(wrong).toEqual([]);
  });

  it('splits funnels and leads', async () => {
    const wrapper = await mountSidebar();
    const funnels = groupNamed(wrapper, 'CRM Funnels').props('activeOn');
    expect(funnels).toContain('crm_funnel');
    expect(funnels).not.toContain('crm_lead_rules');
    const leads = groupNamed(wrapper, 'Leads').props('children');
    expect(leads.map(child => child.name)).toEqual([
      'All Leads',
      'Company Search',
      'Lead Sources',
      'Lead Rules',
    ]);
    expect(leads[1].to.name).toBe('leads_company_search');
    expect(leads[3].activeOn).toContain('crm_lead_rule');
    expect(groupNamed(wrapper, 'CRM Ads').props('activeOn')).toEqual([
      'crm_ads',
      'crm_ad',
    ]);
  });

  it('keeps the reports by subject only on "Ver tudo em Análise"', async () => {
    const wrapper = await mountSidebar();
    const seeAll = groupNamed(wrapper, 'See all analysis').props('activeOn');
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

describe('Sidebar arranged by the person', () => {
  const layout = {
    sections: ['crm', 'service'],
    items: { crm: ['Contacts', 'CRM Funnels'] },
    hidden_sections: ['analysis'],
    hidden_items: ['CRM AI Agents', 'Leads'],
  };

  it('follows the saved order and leaves out what is hidden', async () => {
    const wrapper = await mountSidebar({ layout });
    expect(sectionNames(wrapper)).toEqual([
      'crm',
      'marketing',
      'ai',
      'channels',
      'service',
    ]);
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
    expect(groupNamed(wrapper, 'See all ai').props('activeOn')).toContain(
      'crm_ai_agents_index'
    );
  });

  // The hub cards know only the lists; the details come from the hidden entry.
  it('lights "See all" on every screen of a hidden entry', async () => {
    const all = await mountSidebar();
    const routesOf = entry => [
      ...(entry.activeOn || []),
      ...(entry.children || []).flatMap(routesOf),
    ];
    const groups = ['service', 'crm', 'marketing', 'ai', 'analysis'].map(
      section => [
        section,
        itemsOf(all, section)
          .filter(name => !name.startsWith('See all'))
          .map(name => groupNamed(all, name).props()),
      ]
    );
    const names = groups.flatMap(([, entries]) => entries.map(e => e.name));
    const wrapper = await mountSidebar({ layout: { hidden_items: names } });
    expect(names).toEqual(
      expect.arrayContaining(['Conversation', 'CRM Funnels', 'Contacts'])
    );
    groups.forEach(([section, entries]) => {
      expect(itemsOf(wrapper, section)).toEqual([`See all ${section}`]);
      expect(
        groupNamed(wrapper, `See all ${section}`).props('activeOn')
      ).toEqual(expect.arrayContaining(entries.flatMap(routesOf)));
    });
  });

  it('keeps a screen with the entry that is still on the menu', async () => {
    const wrapper = await mountSidebar({
      layout: { hidden_items: ['CRM Funnels'] },
    });
    const seeAll = groupNamed(wrapper, 'See all crm').props('activeOn');
    groupNamed(wrapper, 'CRM Followups')
      .props('activeOn')
      .forEach(route => expect(seeAll).not.toContain(route));
  });

  it('drops a group without "See all" when all its screens are hidden', async () => {
    const wrapper = await mountSidebar({
      layout: {
        hidden_items: ['Connections', 'WhatsApp Templates', 'WhatsApp Flows'],
      },
    });
    expect(sectionNames(wrapper)).not.toContain('channels');
  });

  it('never shows a screen the person may not open', async () => {
    const wrapper = await mountSidebar({
      role: 'agent',
      layout: { items: { marketing: ['CRM Ads'] } },
    });
    expect(groupNamed(wrapper, 'CRM Ads')).toBeUndefined();
  });

  it('opens the organizer from the menu of the person', async () => {
    const open = vi.fn();
    const wrapper = await mountSidebar({
      stubs: {
        SidebarOrganizer: { methods: { open }, template: '<i />' },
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
    groupNamed(wrapper, 'Conversation')
      .props('children')
      .find(child => child.name === name);

  it('lists only the inboxes with conversations in "Canais"', async () => {
    const wrapper = await mountSidebar({ inboxes: [PHONE, EMAIL, WHATSAPP] });
    const channels = conversationItem(wrapper, 'Channels').children;
    expect(channels.map(({ label }) => label)).toEqual(['Vendas']);
    expect(itemsOf(wrapper, 'service')).toEqual(
      expect.arrayContaining(['Twilio Dialer', 'Call Log', 'Webmail'])
    );
  });

  // SidebarSubGroup hides a group without children.
  it('leaves "Canais" without children when there are only phone and email inboxes', async () => {
    const wrapper = await mountSidebar({ inboxes: [PHONE, EMAIL] });
    expect(conversationItem(wrapper, 'Channels').children).toEqual([]);
  });

  // The server already leaves emails and phone calls out of the total.
  it('shows the total of the server on "Todas as conversas"', async () => {
    const wrapper = await mountSidebar({
      inboxes: [PHONE, EMAIL, WHATSAPP],
      allUnread: 5,
    });
    expect(conversationItem(wrapper, 'All').badgeCount).toBe(5);
  });

  it('lights "Ligações" while a phone call is open', async () => {
    const wrapper = await mountSidebar({ inboxes: [PHONE] });
    expect(groupNamed(wrapper, 'Call Log').props('activeOn')).toEqual([
      'call_log',
      'call_conversation',
    ]);
  });
});
