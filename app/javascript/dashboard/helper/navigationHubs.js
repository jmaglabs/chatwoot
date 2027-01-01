// Navigation grouped by goal, in the order people use it: what is opened all
// day first (service, CRM, AI agents), what is tuned once a month last
// (analysis, settings).
//
// The sidebar shows only the daily screens of each area. Every other screen
// of the area lives in its hub page ("See all"), which lists the whole
// area as cards, split by sections. The hub is an inventory, not leftovers:
// it repeats the sidebar items so a person can discover everything a group
// offers in one place.
//
// One list feeds every hub. Reordering a hub is reordering this array; the
// section order is the order of first appearance.
//
// Who sees a card is decided by the target route (meta.permissions and
// meta.featureFlag), the same rule the sidebar uses. This file is
// presentation only: the route still refuses what the user cannot open.

export const NAV_HUB_ROUTE = 'nav_hub';

export const NAV_HUBS = [
  'service',
  'social',
  'crm',
  'marketing',
  'ai',
  'analysis',
  'settings',
];

export const NAV_HUB_ITEMS = [
  // Service
  {
    hub: 'service',
    section: 'SERVICE_DAY',
    key: 'CONVERSATIONS',
    icon: 'i-lucide-message-circle',
    route: 'home',
  },
  {
    hub: 'service',
    section: 'SERVICE_DAY',
    key: 'ATTENDANCE',
    icon: 'i-lucide-headset',
    route: 'crm_attendance',
  },
  {
    hub: 'service',
    section: 'SERVICE_DAY',
    key: 'CALL_LOG',
    icon: 'i-lucide-phone-call',
    route: 'call_log',
  },
  {
    hub: 'service',
    section: 'SERVICE_DAY',
    key: 'WEBMAIL',
    icon: 'i-lucide-mail',
    route: 'webmail_dashboard',
  },
  {
    // Like the sidebar: only for people with a "Ligação (Twilio)" inbox, and it
    // opens a window over the page. The route only tells who may see it.
    hub: 'service',
    section: 'SERVICE_DAY',
    key: 'DIALER',
    icon: 'i-lucide-phone',
    route: 'twilio_dialer',
    opensDialer: true,
  },
  {
    // Out of the sidebar (21/12): "Ver tudo" lights up on the screens of this
    // section.
    hub: 'service',
    section: 'SERVICE_SETUP',
    key: 'CANNED_RESPONSES',
    icon: 'i-lucide-message-square-quote',
    route: 'canned_list',
  },
  {
    hub: 'service',
    section: 'SERVICE_SETUP',
    key: 'MACROS',
    icon: 'i-lucide-toy-brick',
    route: 'macros_wrapper',
    activeOn: ['macros_new', 'macros_edit'],
  },
  {
    hub: 'service',
    section: 'SERVICE_SETUP',
    key: 'LABELS',
    icon: 'i-lucide-tags',
    route: 'labels_list',
  },
  {
    hub: 'service',
    section: 'SERVICE_SETUP',
    key: 'AUTOMATION',
    icon: 'i-lucide-repeat',
    route: 'automation_list',
  },
  {
    hub: 'service',
    section: 'SERVICE_SETUP',
    key: 'CONVERSATION_WORKFLOW',
    icon: 'i-lucide-workflow',
    route: 'conversation_workflow_index',
  },
  {
    hub: 'service',
    section: 'SERVICE_SETUP',
    key: 'AGENT_ASSIGNMENT',
    icon: 'i-lucide-user-cog',
    route: 'assignment_policy_index',
    activeOn: [
      'agent_assignment_policy_index',
      'agent_assignment_policy_create',
      'agent_assignment_policy_edit',
      'agent_capacity_policy_index',
      'agent_capacity_policy_create',
      'agent_capacity_policy_edit',
    ],
  },
  {
    // Phone menus by keys (URA) of the Twilio call inboxes: set up once, used
    // on every call, so it lives with the service setup, not in the sidebar.
    hub: 'service',
    section: 'SERVICE_SETUP',
    key: 'CALL_MENUS',
    icon: 'i-lucide-list-tree',
    route: 'settings_call_menus',
    activeOn: ['settings_call_menus_new', 'settings_call_menus_edit'],
  },

  // Social networks: only for people with an inbox that reads comments, like
  // the sidebar. Direct and Messenger stay in Conversations and in the inbox.
  {
    hub: 'social',
    section: 'SOCIAL_DAY',
    key: 'SOCIAL_POSTS',
    icon: 'i-lucide-calendar-days',
    route: 'social_posts',
    activeOn: ['social_posts_new', 'social_posts_edit'],
    needsSocialInbox: true,
  },
  {
    hub: 'social',
    section: 'SOCIAL_DAY',
    key: 'SOCIAL_STORIES',
    icon: 'i-lucide-circle-dashed',
    route: 'social_stories',
    activeOn: [
      'social_stories_new',
      'social_stories_edit',
      'social_story_rules_new',
      'social_story_rules_edit',
    ],
    needsSocialInbox: true,
  },
  {
    hub: 'social',
    section: 'SOCIAL_DAY',
    key: 'INSTAGRAM_COMMENTS',
    icon: 'i-lucide-message-circle-heart',
    route: 'instagram_comments',
    needsSocialInbox: true,
  },
  {
    hub: 'social',
    section: 'SOCIAL_SETUP',
    key: 'COMMENT_AUTOMATIONS',
    icon: 'i-lucide-zap',
    route: 'instagram_comment_automations',
    activeOn: [
      'instagram_comment_automations_new',
      'instagram_comment_automations_edit',
      'instagram_comment_automations_history',
    ],
    needsSocialInbox: true,
  },
  {
    hub: 'social',
    section: 'SOCIAL_SETUP',
    key: 'SOCIAL_LIBRARY',
    icon: 'i-lucide-images',
    route: 'social_library',
    needsSocialInbox: true,
  },
  // Google Business: only for an account with a connected profile. The routes
  // leave only the reviews to who is not an administrator.
  {
    hub: 'social',
    section: 'GOOGLE_BUSINESS',
    key: 'GOOGLE_REVIEWS',
    icon: 'i-lucide-message-square-quote',
    route: 'google_business_reviews',
    needsGoogleProfile: true,
  },
  {
    hub: 'social',
    section: 'GOOGLE_BUSINESS',
    key: 'GOOGLE_POSTS',
    icon: 'i-lucide-calendar-days',
    route: 'google_business_posts',
    activeOn: ['google_business_posts_new', 'google_business_posts_edit'],
    needsGoogleProfile: true,
  },
  {
    hub: 'social',
    section: 'GOOGLE_BUSINESS',
    key: 'GOOGLE_NUMBERS',
    icon: 'i-lucide-chart-column',
    route: 'google_business_numbers',
    needsGoogleProfile: true,
  },
  {
    hub: 'social',
    section: 'GOOGLE_BUSINESS',
    key: 'GOOGLE_PROFILE',
    icon: 'i-lucide-store',
    route: 'google_business_details',
    needsGoogleProfile: true,
  },
  {
    hub: 'social',
    section: 'GOOGLE_BUSINESS',
    key: 'GOOGLE_PHOTOS',
    icon: 'i-lucide-camera',
    route: 'google_business_photos',
    needsGoogleProfile: true,
  },

  // CRM
  {
    hub: 'crm',
    section: 'SALES_DAY',
    key: 'FUNNELS',
    icon: 'i-lucide-square-kanban',
    route: 'crm_funnels',
  },
  {
    hub: 'crm',
    section: 'SALES_DAY',
    key: 'CONTACTS',
    icon: 'i-lucide-contact',
    route: 'contacts_dashboard_index',
    query: { page: 1 },
  },
  {
    hub: 'crm',
    section: 'SALES_DAY',
    key: 'REMINDERS',
    icon: 'i-lucide-alarm-clock',
    route: 'crm_reminders',
  },
  {
    // Agents open it too: only the conversations of their inboxes.
    hub: 'crm',
    section: 'SALES_DAY',
    key: 'FOLLOWUP_QUEUE',
    icon: 'i-lucide-list-ordered',
    route: 'crm_followup_queue',
  },
  {
    // Monthly sales goals: agents see their own row and the team total.
    hub: 'crm',
    section: 'SALES_DAY',
    key: 'GOALS',
    icon: 'i-lucide-target',
    route: 'crm_goals',
  },
  {
    hub: 'crm',
    section: 'SALES_DAY',
    key: 'LEADS',
    icon: 'i-lucide-user-star',
    route: 'leads_dashboard_index',
    query: { page: 1 },
    activeOn: ['leads_company_search'],
  },
  {
    hub: 'crm',
    section: 'SALES_DAY',
    key: 'COMPANIES',
    icon: 'i-lucide-building-2',
    route: 'companies_dashboard_index',
    query: { page: 1 },
    activeOn: ['companies_dashboard_show'],
  },
  {
    // The people the account sends nothing to.
    hub: 'crm',
    section: 'SALES_DAY',
    key: 'BLACKLIST',
    icon: 'i-lucide-shield-ban',
    route: 'contacts_blacklist_index',
  },
  {
    hub: 'crm',
    section: 'SALES_PREP',
    key: 'FUNNELS_MANAGE',
    icon: 'i-lucide-settings-2',
    route: 'crm_funnels_manage',
  },
  {
    // Administrators only (the route says so): the flows behind the queue.
    hub: 'crm',
    section: 'SALES_PREP',
    key: 'FOLLOWUPS',
    icon: 'i-lucide-workflow',
    route: 'crm_followups',
  },
  {
    hub: 'crm',
    section: 'SALES_PREP',
    key: 'LEAD_SOURCES',
    icon: 'i-lucide-radio-tower',
    route: 'crm_lead_sources',
  },
  {
    hub: 'crm',
    section: 'SALES_PREP',
    key: 'LEAD_RULES',
    icon: 'i-lucide-list-filter',
    route: 'crm_lead_rules',
  },
  {
    hub: 'crm',
    section: 'SALES_PREP',
    key: 'IMPORTS',
    icon: 'i-lucide-file-up',
    route: 'settings_data_imports',
    activeOn: ['settings_data_import_show', 'settings_data_export_show'],
  },
  {
    hub: 'crm',
    section: 'SALES_PREP',
    key: 'LABELS',
    icon: 'i-lucide-tags',
    route: 'labels_list',
  },
  {
    hub: 'crm',
    section: 'SALES_PREP',
    key: 'CUSTOM_ATTRIBUTES',
    icon: 'i-lucide-code',
    route: 'attributes_list',
  },

  // Marketing: everything that brings people in, gathered in one page. Each
  // card opens the screen that already exists; nothing is configured twice.
  {
    hub: 'marketing',
    section: 'MARKETING_ADS',
    key: 'ADS',
    icon: 'i-lucide-badge-dollar-sign',
    route: 'crm_ads',
    activeOn: ['crm_ad'],
  },
  {
    // Token, ad costs and conversion events: what Anúncios and Campanhas read.
    hub: 'marketing',
    section: 'MARKETING_ADS',
    key: 'META_CAPI',
    icon: 'i-lucide-target',
    route: 'meta_capi_settings',
  },
  {
    hub: 'marketing',
    section: 'MARKETING_ADS',
    key: 'GOOGLE_ADS',
    icon: 'i-lucide-badge-dollar-sign',
    route: 'google_ads_settings',
  },
  {
    // Each campaign has its own report (analytics), lit by this card.
    hub: 'marketing',
    section: 'MARKETING_CAMPAIGNS',
    key: 'CAMPAIGNS',
    icon: 'i-lucide-megaphone',
    route: 'campaigns_whatsapp_index',
    activeOn: [
      'campaigns_whatsapp_new',
      'campaigns_whatsapp_edit',
      'campaigns_whatsapp_analytics',
    ],
  },
  {
    hub: 'marketing',
    section: 'MARKETING_CAMPAIGNS',
    key: 'CAMPAIGNS_LIVE_CHAT',
    icon: 'i-lucide-message-square-dot',
    route: 'campaigns_livechat_index',
  },
  {
    hub: 'marketing',
    section: 'MARKETING_CAMPAIGNS',
    key: 'CAMPAIGNS_SMS',
    icon: 'i-lucide-smartphone',
    route: 'campaigns_sms_index',
  },
  {
    // Administrators only (the route says so): one message or a follow-up
    // for the cards of a funnel, started by hand.
    hub: 'marketing',
    section: 'MARKETING_CAMPAIGNS',
    key: 'CRM_CAMPAIGNS',
    icon: 'i-lucide-send',
    route: 'crm_campaigns',
    activeOn: ['crm_campaign_new', 'crm_campaign', 'crm_campaign_edit'],
  },
  {
    // Also in the CRM hub (next to the lead rules), which lights its screen.
    hub: 'marketing',
    section: 'MARKETING_CAPTURE',
    key: 'LEAD_SOURCES',
    icon: 'i-lucide-radio-tower',
    route: 'crm_lead_sources',
  },
  {
    hub: 'marketing',
    section: 'MARKETING_CAPTURE',
    key: 'HELP_CENTER',
    icon: 'i-lucide-library-big',
    route: 'portals_index',
    params: { navigationPath: 'portals_articles_index' },
  },

  // Equipe de IA: the Central de IA (also on the floating button of every
  // screen), its agents (administrators) and the activity log.
  {
    hub: 'ai',
    section: 'AI_TEAM',
    key: 'AI_TEAM',
    icon: 'i-lucide-sparkles',
    route: 'crm_ai_team',
  },
  {
    hub: 'ai',
    section: 'AI_TEAM',
    key: 'AI_TEAM_SETTINGS',
    icon: 'i-lucide-users-round',
    route: 'crm_ai_team_settings',
  },
  // AI agents
  {
    hub: 'ai',
    section: 'AI_BUILD',
    key: 'AI_AGENTS',
    icon: 'i-lucide-bot',
    route: 'crm_ai_agents_index',
  },
  {
    hub: 'ai',
    section: 'AI_BUILD',
    key: 'AI_ROUTERS',
    icon: 'i-lucide-split',
    route: 'crm_ai_routers_index',
  },
  {
    hub: 'ai',
    section: 'AI_BUILD',
    key: 'AI_TOOLS',
    icon: 'i-lucide-plug',
    route: 'crm_ai_tools_index',
    // Out of the sidebar (21/12): "Ver tudo" lights up on the forms too.
    activeOn: ['crm_ai_tools_new', 'crm_ai_tools_edit'],
  },
  {
    hub: 'ai',
    section: 'AI_BUILD',
    key: 'CHATBOTS',
    icon: 'i-lucide-bot-message-square',
    route: 'crm_chatbots',
  },
  {
    hub: 'ai',
    section: 'AI_BUILD',
    key: 'AI_KNOWLEDGE',
    icon: 'i-lucide-brain',
    route: 'crm_ai_knowledge',
    activeOn: ['crm_ai_memory'],
  },
  {
    // Administrators only (the route says so).
    hub: 'ai',
    section: 'AI_BUILD',
    key: 'AI_SETTINGS',
    icon: 'i-lucide-sliders-horizontal',
    route: 'settings_ai',
  },
  {
    hub: 'ai',
    section: 'AI_BUILD',
    key: 'BOTS',
    icon: 'i-lucide-plug-zap',
    route: 'agent_bots',
  },
  {
    hub: 'ai',
    section: 'AI_BUILD',
    key: 'COPILOT',
    icon: 'i-lucide-sparkles',
    route: 'copilot_settings_index',
  },
  {
    hub: 'ai',
    section: 'AI_WATCH',
    key: 'AUTOMATED_SENDS',
    icon: 'i-lucide-octagon-pause',
    route: 'crm_send_stop_settings',
  },
  {
    // Uso e auditoria da IA: runs, background work, costs and the daily
    // audit, as tabs of one page. The route lets attendants in for their own
    // audit summary; like the sidebar, an attendant sees the card (as "Meu
    // resumo da auditoria", on its tab) only when the administrator shares it.
    hub: 'ai',
    section: 'AI_WATCH',
    key: 'AI_ACTIVITY',
    icon: 'i-lucide-gauge',
    route: 'crm_ai_activity',
    activeOn: [
      'crm_ai_runs',
      'crm_ai_usage',
      'crm_ai_audit',
      'crm_ai_audit_conversations',
      'crm_ai_history',
    ],
    agentsWhenShared: true,
    agent: {
      key: 'AI_AUDIT_MINE',
      icon: 'i-lucide-clipboard-check',
      query: { aba: 'resumo' },
    },
  },
  {
    // Administrators only (the route says so): where the agents failed.
    hub: 'ai',
    section: 'AI_WATCH',
    key: 'AI_EVOLUTION',
    icon: 'i-lucide-trending-up',
    route: 'crm_ai_evolution',
  },
  {
    hub: 'ai',
    section: 'AI_WATCH',
    key: 'BOT_REPORTS',
    icon: 'i-lucide-chart-column',
    route: 'bot_reports',
  },

  // Analysis
  {
    hub: 'analysis',
    section: 'PERIOD_NUMBERS',
    key: 'PERFORMANCE',
    icon: 'i-lucide-chart-spline',
    route: 'account_overview_reports',
  },
  {
    hub: 'analysis',
    section: 'PERIOD_NUMBERS',
    key: 'EMAIL_REPORTS',
    icon: 'i-lucide-mail',
    route: 'email_reports',
  },
  {
    hub: 'analysis',
    section: 'PERIOD_NUMBERS',
    key: 'SALES_REPORTS',
    icon: 'i-lucide-handshake',
    route: 'sales_reports',
  },
  {
    hub: 'analysis',
    section: 'PERIOD_NUMBERS',
    key: 'AI_REPORTS',
    icon: 'i-lucide-bot',
    route: 'ai_reports',
  },
  {
    hub: 'analysis',
    section: 'PERIOD_NUMBERS',
    key: 'CALL_REPORTS',
    icon: 'i-lucide-phone',
    route: 'call_reports',
  },
  {
    hub: 'analysis',
    section: 'PERIOD_NUMBERS',
    key: 'CONVERSATION_REPORTS',
    icon: 'i-lucide-messages-square',
    route: 'conversation_reports',
  },
  {
    hub: 'analysis',
    section: 'PERIOD_NUMBERS',
    key: 'AGENT_REPORTS',
    icon: 'i-lucide-square-user',
    route: 'agent_reports_index',
    activeOn: ['agent_reports_show'],
  },
  {
    hub: 'analysis',
    section: 'PERIOD_NUMBERS',
    key: 'TEAM_REPORTS',
    icon: 'i-lucide-users',
    route: 'team_reports_index',
    activeOn: ['team_reports_show'],
  },
  {
    hub: 'analysis',
    section: 'PERIOD_NUMBERS',
    key: 'INBOX_REPORTS',
    icon: 'i-lucide-inbox',
    route: 'inbox_reports_index',
    activeOn: ['inbox_reports_show'],
  },
  {
    hub: 'analysis',
    section: 'PERIOD_NUMBERS',
    key: 'LABEL_REPORTS',
    icon: 'i-lucide-tag',
    route: 'label_reports_index',
    activeOn: ['label_reports_show'],
  },
  {
    hub: 'analysis',
    section: 'PERIOD_NUMBERS',
    key: 'CSAT',
    icon: 'i-lucide-smile',
    route: 'csat_reports',
  },
  {
    hub: 'analysis',
    section: 'HISTORY',
    key: 'RATINGS',
    icon: 'i-lucide-star',
    route: 'activity_log_ratings',
    activeOn: ['activity_log_rating'],
  },
  {
    hub: 'analysis',
    section: 'HISTORY',
    key: 'ACTIVITY_LOG',
    icon: 'i-lucide-scroll-text',
    route: 'activity_log',
  },
  {
    // For who may not open the whole log: what they asked the Equipe de IA.
    hub: 'analysis',
    section: 'HISTORY',
    key: 'ACTIVITY_LOG_MINE',
    icon: 'i-lucide-scroll-text',
    route: 'activity_log_ai_team',
    insteadOf: 'activity_log',
  },

  // Settings (footer of the sidebar): only what has no other menu. A screen
  // listed in a group above, or in the sidebar, stays out of here (user's
  // request, 21/12).
  {
    hub: 'settings',
    section: 'YOUR_ACCOUNT',
    key: 'PROFILE',
    icon: 'i-lucide-circle-user',
    route: 'profile_settings_index',
  },
  {
    hub: 'settings',
    section: 'YOUR_COMPANY',
    key: 'ACCOUNT',
    icon: 'i-lucide-briefcase',
    route: 'general_settings_index',
  },
  {
    hub: 'settings',
    section: 'YOUR_COMPANY',
    key: 'AGENTS',
    icon: 'i-lucide-square-user',
    route: 'agent_list',
  },
  {
    hub: 'settings',
    section: 'YOUR_COMPANY',
    key: 'ROLES',
    icon: 'i-lucide-shield-check',
    route: 'custom_roles_list',
  },
  {
    hub: 'settings',
    section: 'YOUR_COMPANY',
    key: 'TEAMS',
    icon: 'i-lucide-users',
    route: 'settings_teams_list',
    activeOn: [
      'settings_teams_new',
      'settings_teams_finish',
      'settings_teams_add_agents',
      'settings_teams_show',
      'settings_teams_edit',
      'settings_teams_edit_members',
      'settings_teams_edit_finish',
    ],
  },
  {
    hub: 'settings',
    section: 'YOUR_COMPANY',
    key: 'PAYMENT_REQUESTS',
    icon: 'i-lucide-receipt',
    route: 'settings_payment_requests',
  },
  // Where the messages come in: set up once, so it left the daily menu.
  {
    hub: 'settings',
    section: 'CHANNELS',
    key: 'INBOXES',
    icon: 'i-lucide-plug',
    route: 'settings_inbox_list',
    activeOn: [
      'settings_inbox_show',
      'settings_inbox_new',
      'settings_inbox_finish',
      'settings_inboxes_page_channel',
      'settings_inboxes_add_agents',
      'google_business_settings',
      'google_business_profile',
    ],
  },
  {
    hub: 'settings',
    section: 'CHANNELS',
    key: 'WHATSAPP_TEMPLATES',
    icon: 'i-lucide-layout-template',
    route: 'settings_templates',
    activeOn: ['settings_templates_new', 'settings_templates_edit'],
  },
  {
    hub: 'settings',
    section: 'CHANNELS',
    key: 'WHATSAPP_FLOWS',
    icon: 'i-lucide-workflow',
    route: 'settings_whatsapp_flows',
  },
  {
    hub: 'settings',
    section: 'INTEGRATIONS',
    key: 'WEBHOOKS',
    icon: 'i-lucide-webhook',
    route: 'settings_integrations_webhook',
  },
  {
    hub: 'settings',
    section: 'INTEGRATIONS',
    key: 'INTEGRATIONS',
    icon: 'i-lucide-blocks',
    route: 'settings_applications',
    activeOn: [
      'settings_applications_integration',
      'settings_integrations_dashboard_apps',
      'settings_integrations_api_mcp',
      'settings_integrations_slack',
      'settings_integrations_linear',
      'settings_integrations_notion',
      'settings_integrations_shopify',
      'settings_integrations_stripe',
      'settings_integrations_google_translate',
      'settings_integrations_serper',
      'settings_integrations_credential',
      'settings_integrations_external_contact_lookup',
      'settings_integrations_weather_forecast',
    ],
  },
  {
    // Public page of this installation, outside the dashboard: new tab.
    hub: 'settings',
    section: 'INTEGRATIONS',
    key: 'API_REFERENCE',
    icon: 'i-lucide-braces',
    href: '/api-reference',
  },
  {
    hub: 'settings',
    section: 'PRIVACY',
    key: 'PRIVACY',
    icon: 'i-lucide-shield-check',
    route: 'settings_privacy',
  },
];

export const isNavHub = hub => NAV_HUBS.includes(hub);

// [{ section, items }] for one hub, sections in order of first appearance.
// `canOpen(item)` hides the cards the current user cannot open; a section
// with no card left is dropped.
export const hubSections = (hub, canOpen = () => true) => {
  const bySection = new Map();
  NAV_HUB_ITEMS.forEach(item => {
    if (item.hub !== hub || !canOpen(item)) return;
    // A card that stands in for another is left out for who opens that one.
    if (item.insteadOf && canOpen({ ...item, route: item.insteadOf })) return;
    if (!bySection.has(item.section)) bySection.set(item.section, []);
    bySection.get(item.section).push(item);
  });
  return [...bySection.entries()].map(([section, items]) => ({
    section,
    items,
  }));
};

// Route names a hub answers for in the sidebar: its cards' routes and their
// detail pages. A screen listed in more than one hub belongs to the first
// one in NAV_HUBS order (Labels: Service, not CRM), so only one sidebar entry
// lights up.
export const hubRouteNames = hub => {
  const owner = new Map();
  NAV_HUBS.forEach(name => {
    NAV_HUB_ITEMS.filter(item => item.hub === name && item.route).forEach(
      item => {
        [item.route, ...(item.activeOn || [])].forEach(route => {
          if (!owner.has(route)) owner.set(route, name);
        });
      }
    );
  });
  return [...owner.entries()]
    .filter(([, name]) => name === hub)
    .map(([route]) => route);
};
