// Screens that share one item of the side menu and show up as tabs of the same
// page. A new screen can join a group here instead of taking a place in the
// menu. Every tab keeps its own address; who sees it is decided by its route
// (meta.permissions and meta.featureFlag), like the rest of the menu.
//
// `activeOn` holds the detail pages of a tab, which keep the menu item lit.
export const SCREEN_TABS = {
  posts: [
    {
      route: 'social_posts',
      label: 'SOCIAL_MEDIA.POSTS.TITLE',
      activeOn: ['social_posts_new', 'social_posts_edit'],
    },
    {
      route: 'social_stories',
      label: 'SOCIAL_STORIES.TITLE',
      activeOn: [
        'social_stories_new',
        'social_stories_edit',
        'social_story_rules_new',
        'social_story_rules_edit',
      ],
    },
    { route: 'social_library', label: 'SOCIAL_MEDIA.LIBRARY.TITLE' },
  ],
  comments: [
    { route: 'instagram_comments', label: 'INSTAGRAM_COMMENTS.SIDEBAR' },
    {
      route: 'instagram_comment_automations',
      label: 'INSTAGRAM_COMMENTS.AUTOMATIONS.OPEN',
      activeOn: [
        'instagram_comment_automations_new',
        'instagram_comment_automations_edit',
        'instagram_comment_automations_history',
      ],
    },
  ],
  google: [
    {
      route: 'google_business_reviews',
      label: 'GOOGLE_BUSINESS.REVIEWS.SIDEBAR',
    },
    {
      route: 'google_business_posts',
      label: 'GOOGLE_BUSINESS.POSTS.SIDEBAR',
      activeOn: ['google_business_posts_new', 'google_business_posts_edit'],
    },
    {
      route: 'google_business_numbers',
      label: 'GOOGLE_BUSINESS.NUMBERS.SIDEBAR',
    },
    {
      route: 'google_business_details',
      label: 'GOOGLE_BUSINESS.DETAILS.SIDEBAR',
    },
    {
      route: 'google_business_photos',
      label: 'GOOGLE_BUSINESS.PHOTOS.SIDEBAR',
    },
  ],
  agents: [
    {
      route: 'crm_ai_agents_index',
      label: 'NAV_HUB.SIDEBAR.AGENTS',
      activeOn: ['crm_ai_agents_new', 'crm_ai_agents_edit'],
    },
    { route: 'crm_ai_org', label: 'CRM_AI_ORG.SIDEBAR' },
    { route: 'crm_ai_agents_store', label: 'CRM_AI_STORE.SIDEBAR' },
    { route: 'crm_ai_deliveries', label: 'CRM_AI_DELIVERIES.SIDEBAR' },
    { route: 'crm_ai_routines', label: 'CRM_AI_ROUTINES.SIDEBAR' },
    {
      route: 'crm_ai_routers_index',
      label: 'CRM_AI_ROUTERS.SIDEBAR',
      activeOn: ['crm_ai_routers_new', 'crm_ai_routers_edit'],
    },
    {
      route: 'crm_chatbots',
      label: 'CRM_CHATBOTS.SIDEBAR',
      activeOn: ['crm_chatbot'],
    },
  ],
};

// Every route a group answers for: its tabs and their detail pages.
export const tabRouteNames = group =>
  SCREEN_TABS[group].flatMap(({ route, activeOn = [] }) => [
    route,
    ...activeOn,
  ]);
