<script setup>
import { h, ref, computed, onMounted, watch } from 'vue';
import {
  RAIL_WIDTH,
  provideSidebarContext,
  useRouteAccess,
  useSidebarResize,
} from './provider';
import { useActiveConversationCount } from './useActiveConversationCount';
import { useAreaNavigation } from './useAreaNavigation';
import { useAreaFlyout } from './useAreaFlyout';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useCurrentSystem, useSystems } from 'dashboard/composables/useSystems';
import { useMapGetter } from 'dashboard/composables/store';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useSidebarKeyboardShortcuts } from './useSidebarKeyboardShortcuts';
import { vOnClickOutside } from '@vueuse/components';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { useWindowSize, useEventListener } from '@vueuse/core';
import { debounce } from '@chatwoot/utils';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { useSocialAccess } from 'dashboard/composables/useSocialAccess';
import { useScreenTabs } from 'dashboard/composables/useScreenTabs';
import {
  WEBMAIL_ROUTES,
  WEBMAIL_ROUTE_NAMES,
} from 'dashboard/routes/dashboard/webmail/helpers/folders';

import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import SidebarAreaRail from './SidebarAreaRail.vue';
import SidebarAreaPanel from './SidebarAreaPanel.vue';
import SidebarMobileAreas from './SidebarMobileAreas.vue';
import SidebarSearchRow from './SidebarSearchRow.vue';
import SidebarProfileMenu from './SidebarProfileMenu.vue';
import SidebarOrganizer from './SidebarOrganizer.vue';
import SidebarChangelogCard from './SidebarChangelogCard.vue';
import SidebarChangelogButton from './SidebarChangelogButton.vue';
import ChannelLeaf from './ChannelLeaf.vue';
import ChannelIcon from 'next/icon/ChannelIcon.vue';
import EmojiIcon from 'next/emoji-icon-picker/EmojiIcon.vue';
import SidebarAccountSwitcher from './SidebarAccountSwitcher.vue';
import SidebarSystemSwitcher from './SidebarSystemSwitcher.vue';
import Logo from 'next/icon/Logo.vue';
import {
  SIDEBAR_SORT_SECTIONS,
  getSidebarSortOptions,
  resolveSidebarSort,
  sortSidebarItems,
} from 'dashboard/helper/sidebarSort';
import {
  FUNNEL_ROUTE_NAMES,
  ROUTES as FUNNEL_ROUTES,
} from 'dashboard/routes/dashboard/crm/funnels/helpers/constants';
import {
  KNOWLEDGE_ROUTE_NAMES as AI_KNOWLEDGE_ROUTE_NAMES,
  ROUTES as AI_ROUTES,
  ACTIVITY_TABS as AI_ACTIVITY_TABS,
} from 'dashboard/routes/dashboard/crm/aiAgents/helpers';
import {
  AI_TEAM_ROUTE_NAMES,
  ROUTES as AI_TEAM_ROUTES,
} from 'dashboard/routes/dashboard/crm/aiTeam/helpers';
import {
  FOLLOWUP_ROUTE_NAMES,
  ROUTES as FOLLOWUP_ROUTES,
} from 'dashboard/routes/dashboard/crm/followups/helpers/constants';
import { CASE_ROUTE } from 'dashboard/routes/dashboard/crm/supportCaseRoutes';
import {
  CALL_CONVERSATION_ROUTE,
  livesInConversations,
} from 'dashboard/routes/dashboard/conversation/helpers/channelHome';
import { CALL_LOG_ROUTE } from 'dashboard/routes/dashboard/callLog/callLog.routes';
import { SHORT_LINK_ROUTES } from 'dashboard/routes/dashboard/shortLinks/shortLinks.routes';
import GoogleReviewsWatcher from 'dashboard/routes/dashboard/googleBusiness/GoogleReviewsWatcher.vue';
import { ATTENDANCE_PERMISSIONS } from 'dashboard/constants/permissions';
import CrmAlertsWatcher from 'dashboard/routes/dashboard/crm/alerts/CrmAlertsWatcher.vue';
import {
  arrangeSections,
  buildLayout,
  hasOtherScreens,
  upgradeLayout,
} from 'dashboard/helper/sidebarLayout';
import {
  NAV_HUB_ITEMS,
  NAV_HUB_ROUTE,
  hubRouteNames,
} from 'dashboard/helper/navigationHubs';
import { NAVIGATION_AREAS } from 'dashboard/helper/navigationAreas';
import { tabRouteNames } from 'dashboard/helper/screenTabs';

const props = defineProps({
  isMobileSidebarOpen: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits([
  'closeKeyShortcutModal',
  'openKeyShortcutModal',
  'showCreateAccountModal',
  'closeMobileSidebar',
]);

// Lead sources and rules live under Leads, not under Funnels.
const LEAD_ROUTE_NAMES = [
  FUNNEL_ROUTES.LEAD_SOURCES,
  FUNNEL_ROUTES.LEAD_SOURCE_NEW,
  FUNNEL_ROUTES.LEAD_SOURCE,
  FUNNEL_ROUTES.LEAD_RULES,
  FUNNEL_ROUTES.LEAD_RULE_NEW,
  FUNNEL_ROUTES.LEAD_RULE,
];

const { accountScopedRoute, isOnChatwootCloud, isModuleOn } = useAccount();
const { can } = usePolicy();
const { hasChat, hasSocial } = useSystems();
// Each system has its own menu; on the settings and on the profile the menu
// of the system the person came from stays.
const { isChatSystem, isSocialSystem, isLinksSystem, canSwitch } =
  useCurrentSystem();
const store = useStore();

const { t } = useI18n();

const isACustomBrandedInstance = useMapGetter(
  'globalConfig/isACustomBrandedInstance'
);
const isRTL = useMapGetter('accounts/isRTL');

const { width: windowWidth } = useWindowSize();
const isMobile = computed(() => windowWidth.value < 768);

const accountId = useMapGetter('getCurrentAccountId');
const currentUserId = useMapGetter('getCurrentUserID');
const currentRole = useMapGetter('getCurrentRole');
// The lists and the numbers of the Chat are read only by who has that
// system: the server refuses them to everyone else.
const chatAccountId = computed(() => (hasChat.value ? accountId.value : null));
const isFeatureEnabledonAccount = useMapGetter(
  'accounts/isFeatureEnabledonAccount'
);

const hasConversationUnreadCounts = computed(() => {
  return isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.CONVERSATION_UNREAD_COUNTS
  );
});

const hasFilteredUnreadCounts = computed(() => {
  return (
    hasConversationUnreadCounts.value &&
    isFeatureEnabledonAccount.value(
      accountId.value,
      FEATURE_FLAGS.UNREAD_COUNT_FOR_FILTERS
    )
  );
});

const fetchConversationUnreadCounts = ([currentAccountId, isEnabled]) => {
  if (!currentAccountId) return;

  if (!isEnabled) {
    store.dispatch('conversationUnreadCounts/clear');
    return;
  }

  store.dispatch('conversationUnreadCounts/get');
};

const fetchSidebarSortPreferences = ([currentAccountId, userId]) => {
  if (!currentAccountId || !userId) return;
  store.dispatch('sidebarSortPreferences/initialize');
};

const toggleShortcutModalFn = show => {
  if (show) {
    emit('openKeyShortcutModal');
  } else {
    emit('closeKeyShortcutModal');
  }
};

useSidebarKeyboardShortcuts(toggleShortcutModalFn);

const expandedItem = ref(null);

const setExpandedItem = name => {
  expandedItem.value = expandedItem.value === name ? null : name;
};

const {
  sidebarWidth,
  isCollapsed,
  setSidebarWidth,
  saveWidth,
  snapToCollapsed,
  snapToExpanded,
  COLLAPSED_THRESHOLD,
} = useSidebarResize();

// Resize handle logic
const isResizing = ref(false);
const startX = ref(0);
const startWidth = ref(0);

provideSidebarContext({ expandedItem, setExpandedItem, isMobile });

// Get clientX from mouse or touch event
const getClientX = event =>
  event.touches ? event.touches[0].clientX : event.clientX;

const onResizeStart = event => {
  isResizing.value = true;
  startX.value = getClientX(event);
  startWidth.value = sidebarWidth.value;
  Object.assign(document.body.style, {
    cursor: 'col-resize',
    userSelect: 'none',
  });
  // Prevent default to avoid scrolling on touch
  event.preventDefault();
};

const onResizeMove = event => {
  if (!isResizing.value) return;

  const delta = isRTL.value
    ? startX.value - getClientX(event)
    : getClientX(event) - startX.value;
  setSidebarWidth(startWidth.value + delta);
};

const onResizeEnd = () => {
  if (!isResizing.value) return;

  isResizing.value = false;
  Object.assign(document.body.style, { cursor: '', userSelect: '' });

  // Snap to collapsed state if below threshold
  if (sidebarWidth.value < COLLAPSED_THRESHOLD) {
    snapToCollapsed();
  } else {
    saveWidth();
  }
};

const onResizeHandleDoubleClick = () => {
  if (isCollapsed.value) snapToExpanded();
  else snapToCollapsed();
};

// Support both mouse and touch events
useEventListener(document, 'mousemove', onResizeMove);
useEventListener(document, 'mouseup', onResizeEnd);
useEventListener(document, 'touchmove', onResizeMove, { passive: false });
useEventListener(document, 'touchend', onResizeEnd);

const inboxes = useMapGetter('inboxes/getInboxes');
const labels = useMapGetter('labels/getConversationLabelsOnSidebar');
const contactLabels = useMapGetter('labels/getContactLabelsOnSidebar');
// Open and pending conversations together, on "Todas as conversas".
const activeConversationCount = useActiveConversationCount(chatAccountId);
const getInboxUnreadCount = useMapGetter(
  'conversationUnreadCounts/getInboxUnreadCount'
);
const getLabelUnreadCount = useMapGetter(
  'conversationUnreadCounts/getLabelUnreadCount'
);
const getTeamUnreadCount = useMapGetter(
  'conversationUnreadCounts/getTeamUnreadCount'
);
const mentionsUnreadCount = useMapGetter(
  'conversationUnreadCounts/getMentionsUnreadCount'
);
const participatingUnreadCount = useMapGetter(
  'conversationUnreadCounts/getParticipatingUnreadCount'
);
const unattendedUnreadCount = useMapGetter(
  'conversationUnreadCounts/getUnattendedUnreadCount'
);
const groupsUnreadCount = useMapGetter(
  'conversationUnreadCounts/getGroupsUnreadCount'
);
const getFolderUnreadCount = useMapGetter(
  'conversationUnreadCounts/getFolderUnreadCount'
);
const teams = useMapGetter('teams/getMyTeams');
const contactCustomViews = useMapGetter('customViews/getContactCustomViews');
const conversationCustomViews = useMapGetter(
  'customViews/getConversationCustomViews'
);
const getSidebarSectionSort = useMapGetter(
  'sidebarSortPreferences/getSectionSort'
);

onMounted(() => {
  // The inboxes are read in every system; the rest belongs to the Chat.
  if (!hasChat.value) {
    store.dispatch('inboxes/get');
    return;
  }
  store.dispatch('labels/get');
  store.dispatch('inboxes/get');
  store.dispatch('notifications/unReadCount');
  store.dispatch('teams/get');
  store.dispatch('attributes/get');
  store.dispatch('customViews/get', 'conversation');
  store.dispatch('customViews/get', 'contact');
});

watch(
  [chatAccountId, hasConversationUnreadCounts],
  fetchConversationUnreadCounts,
  { immediate: true }
);

watch([accountId, currentUserId], fetchSidebarSortPreferences, {
  immediate: true,
});

const hasUnreadCountsForSection = section => {
  if (section === SIDEBAR_SORT_SECTIONS.FOLDERS) {
    return hasFilteredUnreadCounts.value;
  }

  return hasConversationUnreadCounts.value;
};

const getSortOptionsForSection = section =>
  getSidebarSortOptions(section, {
    hasUnreadCounts: hasUnreadCountsForSection(section),
  });

const getSortForSection = section =>
  resolveSidebarSort(section, getSidebarSectionSort.value(section), {
    hasUnreadCounts: hasUnreadCountsForSection(section),
  });

const updateSortPreference = (section, sortBy) => {
  store.dispatch('sidebarSortPreferences/setSectionSort', {
    section,
    sortBy,
  });
};

const buildSortConfig = section => ({
  sortOptions: getSortOptionsForSection(section),
  activeSort: getSortForSection(section),
  onSortChange: sortBy => updateSortPreference(section, sortBy),
});

const sortedFolders = computed(() =>
  sortSidebarItems(conversationCustomViews.value, {
    sortBy: getSortForSection(SIDEBAR_SORT_SECTIONS.FOLDERS),
    labelKey: view => view.name,
    unreadCountKey: view => getFolderUnreadCount.value(view.id),
  })
);

const sortedTeams = computed(() =>
  sortSidebarItems(teams.value, {
    sortBy: getSortForSection(SIDEBAR_SORT_SECTIONS.TEAMS),
    labelKey: team => team.name,
    unreadCountKey: team => getTeamUnreadCount.value(team.id),
  })
);

const sortedInboxes = computed(() =>
  sortSidebarItems(inboxes.value, {
    sortBy: getSortForSection(SIDEBAR_SORT_SECTIONS.CHANNELS),
    labelKey: inbox => inbox.name,
    unreadCountKey: inbox => getInboxUnreadCount.value(inbox.id),
  })
);

const emailInboxes = computed(() =>
  sortedInboxes.value.filter(inbox => inbox.channel_type === INBOX_TYPES.EMAIL)
);

const hasEmailInboxes = computed(() => emailInboxes.value.length > 0);

const { hasSocialInbox } = useSocialAccess();
const hasGoogleReviews = useMapGetter('googleBusinessReviews/isAvailable');

// The Webmail badge counts unread emails of the accounts the user can open.
const fetchWebmailAccounts = ([currentAccountId, hasEmail]) => {
  if (
    currentAccountId &&
    hasEmail &&
    can('webmail_view') &&
    isModuleOn(FEATURE_FLAGS.WEBMAIL)
  )
    store.dispatch('webmail/fetchAccounts');
};

watch([chatAccountId, hasEmailInboxes], fetchWebmailAccounts, {
  immediate: true,
});

// Realtime events arrive in bursts (message + conversation update); the
// badge refreshes once after they settle.
const WEBMAIL_BADGE_REFRESH_MS = 1000;
const refreshWebmailBadge = debounce(
  () => fetchWebmailAccounts([chatAccountId.value, hasEmailInboxes.value]),
  WEBMAIL_BADGE_REFRESH_MS
);

useEmitter(BUS_EVENTS.WEBMAIL_UPDATED, refreshWebmailBadge);

const inboxMenuItem = inbox => ({
  name: `${inbox.name}-${inbox.id}`,
  label: inbox.name,
  badgeCount: getInboxUnreadCount.value(inbox.id),
  icon: h(ChannelIcon, { inbox, class: 'size-[16px]' }),
  to: accountScopedRoute('inbox_dashboard', { inbox_id: inbox.id }),
  component: leafProps =>
    h(ChannelLeaf, {
      label: leafProps.label,
      active: leafProps.active,
      inbox,
      badgeCount: leafProps.badgeCount,
    }),
});

const sortedLabels = computed(() =>
  sortSidebarItems(labels.value, {
    sortBy: getSortForSection(SIDEBAR_SORT_SECTIONS.LABELS),
    labelKey: label => label.title,
    unreadCountKey: label => getLabelUnreadCount.value(label.id),
  })
);

const closeMobileSidebar = () => {
  if (!props.isMobileSidebarOpen) return;
  emit('closeMobileSidebar');
};

const { isAllowed } = useRouteAccess();
const { tabsOf } = useScreenTabs();
const { uiSettings, updateUISettings } = useUISettings();

const isAdmin = computed(() => currentRole.value === 'administrator');
const isAdminOrAgent = computed(() =>
  ['administrator', 'agent'].includes(currentRole.value)
);
const onlyIf = (condition, entries) => (condition ? entries : []);

// "Meu resumo da auditoria" for attendants: only when the administrator
// shares it. Asked once per account; a failure just hides the item.
const auditShared = ref(false);
watch(
  [chatAccountId, currentRole],
  async ([currentAccountId, role]) => {
    auditShared.value = false;
    if (!currentAccountId || role !== 'agent') return;
    if (!isModuleOn(FEATURE_FLAGS.AI_AGENTS)) return;
    try {
      const { data } = await CrmAiAuditAPI.mySummary({ check: true });
      auditShared.value = Boolean(data?.shared);
    } catch (error) {
      auditShared.value = false;
    }
  },
  { immediate: true }
);

const routeNamesOf = entries =>
  entries.flatMap(entry => [
    entry.to?.name,
    ...(entry.activeOn || []),
    ...(entry.children ? routeNamesOf(entry.children) : []),
  ]);

// One item of the menu for screens that are tabs of the same page: it opens
// the first tab the person may see and lights up on every one of them.
const tabbedEntry = (group, entry) => ({
  ...entry,
  to: tabsOf(group)[0]?.to,
  activeOn: tabRouteNames(group),
  tabs: group,
});

// Last entry of an area: opens the hub page that lists every screen of
// the group. It lights up on the hub-only screens of the group (Leads,
// Companies, all reports...) and on every screen of the entries the person
// hid, details included; `claimed` holds the screens that already have their
// own entry in the sidebar.
const seeAllEntry = (hub, claimed, hidden) => ({
  name: `See all ${hub}`,
  isSeeAll: true,
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  label: t(`NAV_HUB.${hub.toUpperCase()}.SEE_ALL`),
  icon: 'i-lucide-layout-grid',
  to: accountScopedRoute(NAV_HUB_ROUTE, { hub }),
  activeOn: [
    ...new Set([...hubRouteNames(hub), ...routeNamesOf(hidden)]),
  ].filter(name => name && !claimed.has(name)),
});

const hasGroupsList = computed(
  () =>
    groupsUnreadCount.value > 0 ||
    inboxes.value.some(
      inbox =>
        inbox.channel_type === INBOX_TYPES.WHATSAPP && inbox.provider === 'waha'
    )
);

// Daily screens of each area, five at most. Everything else of an area lives in
// its hub page ("See all") or as a tab of one of these screens; settings,
// connections and WhatsApp templates and flows live in the footer.
const sectionEntries = computed(() => ({
  // Quick replies, macros and the other settings of the service live only on
  // "Ver tudo em Atendimento" (user's request, 21/12).
  service: [
    {
      name: 'Conversation',
      label: t('SIDEBAR.CONVERSATIONS'),
      icon: 'i-lucide-message-circle',
      unreadCount: Number(activeConversationCount.value) || 0,
      // The area is known before the folders, teams and labels load.
      activeOn: [
        'inbox_dashboard',
        'folder_conversations',
        'team_conversations',
        'label_conversations',
      ],
      children: [
        {
          name: 'All',
          label: t('SIDEBAR.ALL_CONVERSATIONS'),
          icon: 'i-lucide-inbox',
          // The server leaves groups, emails and phone calls out of this number.
          badgeCount: activeConversationCount.value,
          // The same number is on the name of the closed group.
          isGroupCount: true,
          // The lists of the WhatsApp window and "Aguardando resposta" have no
          // item of their own: the overview opens them.
          activeOn: [
            'inbox_conversation',
            'conversation_whatsapp_window',
            'conversation_through_whatsapp_window',
            'conversation_waiting',
            'conversation_through_waiting',
          ],
          to: accountScopedRoute('home'),
        },
        {
          name: 'Mentions',
          label: t('SIDEBAR.MENTIONED_CONVERSATIONS'),
          icon: 'i-lucide-at-sign',
          badgeCount: hasFilteredUnreadCounts.value
            ? mentionsUnreadCount.value
            : 0,
          activeOn: ['conversation_through_mentions'],
          to: accountScopedRoute('conversation_mentions'),
        },
        {
          name: 'Participating',
          label: t('SIDEBAR.PARTICIPATING_CONVERSATIONS'),
          icon: 'i-lucide-user-round-check',
          badgeCount: hasFilteredUnreadCounts.value
            ? participatingUnreadCount.value
            : 0,
          activeOn: ['conversation_through_participating'],
          to: accountScopedRoute('conversation_participating'),
        },
        {
          name: 'Unattended',
          activeOn: ['conversation_through_unattended'],
          label: t('SIDEBAR.UNATTENDED_CONVERSATIONS'),
          icon: 'i-lucide-clock-alert',
          badgeCount: hasFilteredUnreadCounts.value
            ? unattendedUnreadCount.value
            : 0,
          to: accountScopedRoute('conversation_unattended'),
        },
        // WhatsApp groups come only through WAHA, so the item waits for a WAHA inbox.
        ...(hasGroupsList.value
          ? [
              {
                name: 'Groups',
                label: t('SIDEBAR.GROUP_CONVERSATIONS'),
                icon: 'i-lucide-users-round',
                badgeCount: groupsUnreadCount.value,
                activeOn: ['conversation_through_groups'],
                to: accountScopedRoute('conversation_groups'),
              },
            ]
          : []),
        {
          name: 'Folders',
          label: t('SIDEBAR.CUSTOM_VIEWS_FOLDER'),
          icon: 'i-lucide-folder',
          activeOn: ['conversations_through_folders'],
          ...buildSortConfig(SIDEBAR_SORT_SECTIONS.FOLDERS),
          collapsible: true,
          showTreeLine: true,
          children: sortedFolders.value.map(view => ({
            name: `${view.name}-${view.id}`,
            label: view.name,
            badgeCount: hasFilteredUnreadCounts.value
              ? getFolderUnreadCount.value(view.id)
              : 0,
            to: accountScopedRoute('folder_conversations', { id: view.id }),
          })),
        },
        {
          name: 'Teams',
          label: t('SIDEBAR.TEAMS'),
          icon: 'i-lucide-users',
          activeOn: ['conversations_through_team'],
          ...buildSortConfig(SIDEBAR_SORT_SECTIONS.TEAMS),
          collapsible: true,
          showTreeLine: true,
          children: sortedTeams.value.map(team => ({
            name: `${team.name}-${team.id}`,
            label: team.name,
            badgeCount: getTeamUnreadCount.value(team.id),
            icon: team.icon
              ? h(EmojiIcon, {
                  value: team.icon,
                  color: team.icon_color,
                  class: 'size-3.5',
                })
              : undefined,
            to: accountScopedRoute('team_conversations', { teamId: team.id }),
          })),
        },
        {
          name: 'Channels',
          label: t('SIDEBAR.CHANNELS'),
          icon: 'i-lucide-mailbox',
          activeOn: ['conversation_through_inbox'],
          ...buildSortConfig(SIDEBAR_SORT_SECTIONS.CHANNELS),
          collapsible: true,
          showTreeLine: true,
          // Emails are in the Webmail and phone calls in "Ligações".
          children: sortedInboxes.value
            .filter(livesInConversations)
            .map(inboxMenuItem),
        },
        {
          name: 'Labels',
          label: t('SIDEBAR.LABELS'),
          icon: 'i-lucide-tag',
          activeOn: ['conversations_through_label'],
          ...buildSortConfig(SIDEBAR_SORT_SECTIONS.LABELS),
          collapsible: true,
          showTreeLine: true,
          children: sortedLabels.value.map(label => ({
            name: `${label.title}-${label.id}`,
            label: label.title,
            badgeCount: getLabelUnreadCount.value(label.id),
            icon: h('span', {
              class: `size-[8px] rounded-sm`,
              style: { backgroundColor: label.color },
            }),
            to: accountScopedRoute('label_conversations', {
              label: label.title,
            }),
          })),
        },
      ],
    },
    ...onlyIf(isAdminOrAgent.value, [
      {
        // The dialer is a button of this page.
        name: 'Call Log',
        label: t('CALL_LOG.SIDEBAR'),
        icon: 'i-lucide-phone-call',
        to: accountScopedRoute(CALL_LOG_ROUTE),
        activeOn: [CALL_LOG_ROUTE, CALL_CONVERSATION_ROUTE],
      },
    ]),
    {
      // One entry: the mailbox switches between email accounts itself.
      name: 'Webmail',
      label: t('SIDEBAR.WEBMAIL'),
      icon: 'i-lucide-mail',
      to: accountScopedRoute(WEBMAIL_ROUTES.DASHBOARD),
      activeOn: WEBMAIL_ROUTE_NAMES,
      getterKeys: {
        count: 'webmail/getTotalUnread',
      },
    },
  ],
  // Social networks and the Google Business profile: the menu of the Social
  // media system, not an area of this one. Direct and Messenger chats are
  // conversations and stay in the service.
  social: [
    ...onlyIf(hasSocialInbox.value, [
      tabbedEntry('posts', {
        name: 'Social Posts',
        label: t('SOCIAL_MEDIA.POSTS.TITLE'),
        icon: 'i-lucide-images',
      }),
      tabbedEntry('comments', {
        name: 'Instagram Comments',
        label: t('INSTAGRAM_COMMENTS.SIDEBAR'),
        icon: 'i-lucide-message-square-text',
      }),
    ]),
    // Only for an account that uses a Google Business profile. Who is not an
    // administrator has only the reviews.
    ...onlyIf(hasGoogleReviews.value, [
      tabbedEntry('google', {
        name: 'Google Reviews',
        label: t('NAV_HUB.SIDEBAR.GOOGLE_BUSINESS'),
        icon: 'i-lucide-store',
        getterKeys: { count: 'googleBusinessReviews/getAwaitingCount' },
      }),
    ]),
  ],
  crm: [
    ...onlyIf(isAdminOrAgent.value, [
      {
        // Opens the last funnel used, or the first one available.
        name: 'CRM Funnels',
        label: t('CRM_FUNNELS.SIDEBAR'),
        icon: 'i-lucide-square-kanban',
        to: accountScopedRoute('crm_funnels'),
        activeOn: FUNNEL_ROUTE_NAMES.filter(
          name => !LEAD_ROUTE_NAMES.includes(name)
        ),
      },
    ]),
    {
      name: 'Contacts',
      label: t('SIDEBAR.CONTACTS'),
      icon: 'i-lucide-contact',
      activeOn: [
        'contacts_dashboard_segments_index',
        'contacts_dashboard_labels_index',
        'contacts_edit_segment',
        'contacts_edit_label',
      ],
      children: [
        {
          name: 'All Contacts',
          label: t('SIDEBAR.ALL_CONTACTS'),
          to: accountScopedRoute(
            'contacts_dashboard_index',
            {},
            { page: 1, search: undefined }
          ),
          activeOn: ['contacts_dashboard_index', 'contacts_edit'],
        },
        {
          // People and the companies they work for, side by side.
          name: 'Companies',
          label: t('NAV_HUB.ITEMS.COMPANIES.TITLE'),
          to: accountScopedRoute('companies_dashboard_index', {}, { page: 1 }),
          activeOn: ['companies_dashboard_index', 'companies_dashboard_show'],
        },
        {
          // The people the account sends nothing to.
          name: 'Blacklist',
          label: t('CONTACT_BLACKLIST.SIDEBAR'),
          to: accountScopedRoute('contacts_blacklist_index'),
          activeOn: ['contacts_blacklist_index'],
        },
        {
          // The contacts the AI never answers ("Bloquear IA").
          name: 'AI Blocked',
          label: t('CONTACT_AI_BLOCK.SIDEBAR'),
          to: accountScopedRoute(
            'contacts_dashboard_ai_blocked',
            {},
            { page: 1, search: undefined }
          ),
          activeOn: ['contacts_dashboard_ai_blocked'],
        },
        {
          name: 'Segments',
          icon: 'i-lucide-group',
          label: t('SIDEBAR.CUSTOM_VIEWS_SEGMENTS'),
          collapsible: true,
          showTreeLine: true,
          children: contactCustomViews.value.map(view => ({
            name: `${view.name}-${view.id}`,
            label: view.name,
            to: accountScopedRoute(
              'contacts_dashboard_segments_index',
              { segmentId: view.id },
              { page: 1 }
            ),
            activeOn: [
              'contacts_dashboard_segments_index',
              'contacts_edit_segment',
            ],
          })),
        },
        {
          name: 'Tagged With',
          icon: 'i-lucide-tag',
          label: t('SIDEBAR.TAGGED_WITH'),
          collapsible: true,
          showTreeLine: true,
          children: contactLabels.value.map(label => ({
            name: `${label.title}-${label.id}`,
            label: label.title,
            icon: h('span', {
              class: `size-[8px] rounded-sm`,
              style: { backgroundColor: label.color },
            }),
            to: accountScopedRoute(
              'contacts_dashboard_labels_index',
              { label: label.title },
              { page: 1, search: undefined }
            ),
            activeOn: [
              'contacts_dashboard_labels_index',
              'contacts_edit_label',
            ],
          })),
        },
      ],
    },
    {
      // Who arrived, and the sources and rules that bring them in.
      name: 'Leads',
      label: t('NAV_HUB.SIDEBAR.LEADS'),
      icon: 'i-lucide-user-star',
      children: [
        {
          name: 'All Leads',
          label: t('NAV_HUB.SIDEBAR.ALL_LEADS'),
          to: accountScopedRoute('leads_dashboard_index', {}, { page: 1 }),
          activeOn: ['leads_dashboard_index'],
        },
        {
          // Its own item too: the button on the leads page went unnoticed.
          name: 'Company Search',
          label: t('NAV_HUB.SIDEBAR.COMPANY_SEARCH'),
          to: accountScopedRoute('leads_company_search'),
          activeOn: ['leads_company_search'],
        },
        {
          name: 'Lead Sources',
          label: t('NAV_HUB.ITEMS.LEAD_SOURCES.TITLE'),
          to: accountScopedRoute('crm_lead_sources'),
          activeOn: [
            'crm_lead_sources',
            'crm_lead_source_new',
            'crm_lead_source',
          ],
        },
        {
          name: 'Lead Rules',
          label: t('NAV_HUB.ITEMS.LEAD_RULES.TITLE'),
          to: accountScopedRoute('crm_lead_rules'),
          activeOn: ['crm_lead_rules', 'crm_lead_rule_new', 'crm_lead_rule'],
        },
      ],
    },
    ...onlyIf(isAdminOrAgent.value, [
      {
        // Keeps its name: in a funnel, a "task" is a kanban card.
        name: 'CRM Reminders',
        label: t('CRM_REMINDERS.TITLE'),
        icon: 'i-lucide-alarm-clock',
        to: accountScopedRoute('crm_reminders'),
        activeOn: ['crm_reminders'],
      },
      {
        // Next to the reminders: both chase the customer who went quiet.
        // Administrators set up the flows; agents only follow the queue.
        name: 'CRM Followups',
        label: t('CRM_FOLLOWUPS.SIDEBAR'),
        icon: 'i-lucide-workflow',
        to: accountScopedRoute(
          isAdmin.value ? FOLLOWUP_ROUTES.INDEX : FOLLOWUP_ROUTES.QUEUE
        ),
        activeOn: FOLLOWUP_ROUTE_NAMES,
      },
    ]),
  ],
  // What brings people in: ads, campaigns and the help center.
  marketing: [
    {
      // Grows by itself: one row per ad id that brought a conversation.
      name: 'CRM Ads',
      label: t('NAV_HUB.ITEMS.ADS.TITLE'),
      icon: 'i-lucide-badge-dollar-sign',
      to: accountScopedRoute('crm_ads'),
      activeOn: ['crm_ads', 'crm_ad'],
    },
    {
      name: 'Campaigns',
      label: t('NAV_HUB.SIDEBAR.CAMPAIGNS'),
      icon: 'i-lucide-megaphone',
      children: [
        {
          name: 'WhatsApp Campaigns',
          label: t('NAV_HUB.ITEMS.CAMPAIGNS.TITLE'),
          to: accountScopedRoute('campaigns_whatsapp_index'),
          activeOn: [
            'campaigns_whatsapp_index',
            'campaigns_whatsapp_new',
            'campaigns_whatsapp_edit',
            'campaigns_whatsapp_analytics',
          ],
        },
        {
          name: 'Live Chat Campaigns',
          label: t('NAV_HUB.ITEMS.CAMPAIGNS_LIVE_CHAT.TITLE'),
          to: accountScopedRoute('campaigns_livechat_index'),
          activeOn: ['campaigns_livechat_index'],
        },
        {
          name: 'SMS Campaigns',
          label: t('NAV_HUB.ITEMS.CAMPAIGNS_SMS.TITLE'),
          to: accountScopedRoute('campaigns_sms_index'),
          activeOn: ['campaigns_sms_index'],
        },
      ],
    },
    {
      name: 'Portals',
      label: t('SIDEBAR.HELP_CENTER.TITLE'),
      icon: 'i-lucide-library-big',
      children: [
        {
          name: 'Articles',
          label: t('SIDEBAR.HELP_CENTER.ARTICLES'),
          activeOn: [
            'portals_articles_index',
            'portals_articles_new',
            'portals_articles_edit',
          ],
          to: accountScopedRoute('portals_index', {
            navigationPath: 'portals_articles_index',
          }),
        },
        {
          name: 'Categories',
          label: t('SIDEBAR.HELP_CENTER.CATEGORIES'),
          activeOn: [
            'portals_categories_index',
            'portals_categories_articles_index',
            'portals_categories_articles_edit',
          ],
          to: accountScopedRoute('portals_index', {
            navigationPath: 'portals_categories_index',
          }),
        },
        {
          name: 'Locales',
          label: t('SIDEBAR.HELP_CENTER.LOCALES'),
          activeOn: ['portals_locales_index'],
          to: accountScopedRoute('portals_index', {
            navigationPath: 'portals_locales_index',
          }),
        },
        {
          name: 'Settings',
          label: t('SIDEBAR.HELP_CENTER.SETTINGS'),
          activeOn: ['portals_settings_index'],
          to: accountScopedRoute('portals_index', {
            navigationPath: 'portals_settings_index',
          }),
        },
      ],
    },
  ],
  // Short on purpose (user's request, 21/12): the tools, Uso e auditoria and
  // Configurações da IA live only on "Ver tudo", which lights up on their
  // screens. The knowledge came back to the menu (user's request, 26/12).
  ai: [
    // Equipe de IA: who may open the Central sees it (its route decides).
    {
      name: 'CRM AI Team',
      label: t('CRM_AI_TEAM.SIDEBAR'),
      icon: 'i-lucide-sparkles',
      // A role that only manages the agents has no Central: it opens on them.
      to: isAllowed(accountScopedRoute(AI_TEAM_ROUTES.CENTRAL))
        ? accountScopedRoute(AI_TEAM_ROUTES.CENTRAL)
        : accountScopedRoute(AI_TEAM_ROUTES.SETTINGS),
      activeOn: AI_TEAM_ROUTE_NAMES,
    },
    // Administrators and the roles with ai_agent_manage.
    ...onlyIf(can('ai_agent_manage'), [
      tabbedEntry('agents', {
        name: 'CRM AI Agents',
        label: t('NAV_HUB.SIDEBAR.AGENTS'),
        icon: 'i-lucide-bot',
      }),
      {
        name: 'CRM AI Knowledge',
        label: t('NAV_HUB.SIDEBAR.KNOWLEDGE'),
        icon: 'i-lucide-brain',
        to: accountScopedRoute(AI_ROUTES.KNOWLEDGE),
        activeOn: AI_KNOWLEDGE_ROUTE_NAMES,
      },
    ]),
    // An attendant sees their own audit summary when the administrator
    // shares it: the only tab of Uso e auditoria da IA open to them. It stays
    // here: it is their only AI screen, and without it the group (and its
    // "Ver tudo" link) would be gone.
    ...onlyIf(!isAdmin.value && isAdminOrAgent.value && auditShared.value, [
      {
        name: 'CRM AI Audit',
        label: t('CRM_AI_AUDIT.MINE.SIDEBAR'),
        icon: 'i-lucide-clipboard-check',
        to: accountScopedRoute(
          AI_ROUTES.ACTIVITY,
          {},
          { aba: AI_ACTIVITY_TABS.SUMMARY }
        ),
        activeOn: [AI_ROUTES.ACTIVITY, AI_ROUTES.AUDIT],
      },
    ]),
  ],
  // Only three on purpose (user's request, 29/12): the reports by subject
  // (service, email, sales, AI, calls) live only on "Ver tudo".
  analysis: [
    {
      name: 'Overview Reports',
      label: t('NAV_HUB.ITEMS.PERFORMANCE.TITLE'),
      icon: 'i-lucide-chart-spline',
      to: accountScopedRoute('account_overview_reports'),
      activeOn: ['account_overview_reports'],
    },
    {
      // The scores the AI gave to conversations and calls.
      name: 'Ratings',
      label: t('NAV_HUB.ITEMS.RATINGS.TITLE'),
      icon: 'i-lucide-star',
      to: accountScopedRoute('activity_log_ratings'),
      activeOn: [
        'activity_log_ratings',
        'activity_log_rating',
        'activity_log_my_ratings',
      ],
    },
    {
      // Everything people and the AI did, in one place. Who may not see it all
      // opens what they asked the Equipe de IA.
      name: 'Activity Log',
      label: t('NAV_HUB.ITEMS.ACTIVITY_LOG.TITLE'),
      icon: 'i-lucide-scroll-text',
      to: isAllowed(accountScopedRoute('activity_log'))
        ? accountScopedRoute('activity_log')
        : accountScopedRoute('activity_log_ai_team'),
      activeOn: ['activity_log', 'activity_log_ai_team'],
    },
  ],
}));

// The Caixa de Entrada sits above every area: it gathers what needs the
// agent now (conversations and emails) with its unread count.
const inboxEntry = computed(() => ({
  name: 'Inbox',
  label: t('SIDEBAR.INBOX'),
  icon: 'i-lucide-inbox',
  to: accountScopedRoute('inbox_view'),
  activeOn: ['inbox_view', 'inbox_view_conversation'],
  getterKeys: {
    count: 'notifications/getUnreadCount',
  },
}));

// Right below it: what waits for the team, decisions and conversations (the
// Atendimento page is part of it; its case pages light it up too). The count is
// what waits for this person, a conversation counted once.
const needsYouEntry = computed(() => ({
  name: 'Needs You',
  label: t('NEEDS_YOU.SIDEBAR'),
  icon: 'i-lucide-list-checks',
  to: accountScopedRoute('needs_you'),
  activeOn: ['needs_you', CASE_ROUTE],
  getterKeys: { count: 'crmAlerts/getOpenCount' },
}));

const savedLayout = computed(() =>
  upgradeLayout(uiSettings.value.sidebar_layout)
);

// A screen the person hid has no entry: "See all" lights up on it.
const hiddenItems = computed(() => savedLayout.value?.hidden_items || []);

const claimedRouteNames = computed(
  () =>
    new Set(
      routeNamesOf([
        inboxEntry.value,
        needsYouEntry.value,
        ...Object.values(sectionEntries.value)
          .flat()
          .filter(({ name }) => !hiddenItems.value.includes(name)),
      ])
    )
);

const isEntryVisible = entry => {
  if (entry.children) return entry.children.some(isEntryVisible);
  return Boolean(entry.to) && isAllowed(entry.to);
};

// Some screens are only cards of a hub (AI settings, bots, audit log). With
// the modules of a group off, its "See all" link is the only way to them.
const router = useRouter();
const isOpenCard = item =>
  Boolean(item.route) &&
  !item.opensDialer &&
  !item.agentsWhenShared &&
  (!item.needsSocialInbox || hasSocialInbox.value) &&
  (!item.needsGoogleProfile || hasGoogleReviews.value) &&
  router.hasRoute(item.route) &&
  isAllowed(accountScopedRoute(item.route, item.params));

const openCards = computed(() => {
  const cards = NAV_HUB_ITEMS.filter(isOpenCard);
  return Object.fromEntries(
    NAVIGATION_AREAS.map(({ name }) => [
      name,
      cards
        .filter(({ hub }) => hub === name)
        .map(({ route, params, query, activeOn }) => ({
          to: accountScopedRoute(route, params || {}, query),
          activeOn: [route, ...(activeOn || [])],
        })),
    ])
  );
});

// An area lists only the entries this person and account may open. It shows
// while it has one, or while its hub still has a card to open.
const defaultSections = computed(() =>
  NAVIGATION_AREAS.filter(
    ({ name }) =>
      sectionEntries.value[name].some(isEntryVisible) ||
      openCards.value[name].length
  ).map(({ name }) => ({
    name,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`NAV_HUB.SIDEBAR.${name.toUpperCase()}`),
    items: sectionEntries.value[name].filter(isEntryVisible),
  }))
);

// The same areas, the way the person arranged them.
const arrangedSections = computed(() =>
  arrangeSections(defaultSections.value, savedLayout.value)
);

// What waits in an entry: the same number the entry shows.
const countOf = ({ getterKeys, unreadCount }) =>
  Number(getterKeys ? store.getters[getterKeys.count] : unreadCount) || 0;

const AREA_ICONS = Object.fromEntries(
  NAVIGATION_AREAS.map(({ name, icon }) => [name, icon])
);

// A hidden area stays in this list, out of the rail: someone who opens one of
// its addresses still finds the screens of the area next to it.
const chatAreas = computed(() =>
  arrangedSections.value.map(({ name, label, isShown, items }) => {
    const shown = items
      .filter(item => item.isShown)
      .map(({ isShown: _, ...entry }) => entry);
    const hidden = items.filter(item => !item.isShown);
    return {
      name,
      label,
      isShown,
      icon: AREA_ICONS[name],
      count: shown.reduce((total, entry) => total + countOf(entry), 0),
      items: [...shown, seeAllEntry(name, claimedRouteNames.value, hidden)],
      tabs: shown.flatMap(({ tabs }) => (tabs ? tabsOf(tabs) : [])),
      cards: openCards.value[name],
    };
  })
);

// Only the Chat has areas: the few screens of the other systems sit on the
// rail.
const areas = computed(() => (isChatSystem.value ? chatAreas.value : []));

// Its menu: the home (the hub page with every screen of the system, lit on
// the ones without a place here) and the daily screens.
const socialMenu = computed(() => {
  const screens = sectionEntries.value.social.filter(isEntryVisible);
  const { to, activeOn } = seeAllEntry(
    'social',
    new Set(routeNamesOf(screens)),
    []
  );
  return [
    {
      name: 'Social Home',
      label: t('ACCOUNT_SYSTEMS.SOCIAL_HOME.LABEL'),
      icon: 'i-lucide-house',
      to,
      activeOn,
    },
    ...screens,
  ];
});

// The Short links system: its three screens.
const linksMenu = computed(() =>
  [
    {
      name: 'Short Links',
      label: t('SHORT_LINKS.MENU.LINKS'),
      icon: 'i-lucide-link',
      route: SHORT_LINK_ROUTES.LIST,
    },
    {
      name: 'Short Links Report',
      label: t('SHORT_LINKS.MENU.REPORT'),
      icon: 'i-lucide-chart-column',
      route: SHORT_LINK_ROUTES.REPORT,
    },
    {
      name: 'Short Links Campaigns',
      label: t('SHORT_LINKS.MENU.CAMPAIGNS'),
      icon: 'i-lucide-megaphone',
      route: SHORT_LINK_ROUTES.CAMPAIGNS,
    },
  ]
    .map(({ route, ...entry }) => ({
      ...entry,
      to: accountScopedRoute(route),
      activeOn: [route],
    }))
    .filter(isEntryVisible)
);

// The menu of the system on the screen, when it is not the Chat.
const systemMenu = computed(() => {
  if (isSocialSystem.value) return socialMenu.value;
  return isLinksSystem.value ? linksMenu.value : [];
});

const organizer = ref(null);
const openOrganizer = () => organizer.value?.open();
useEmitter(BUS_EVENTS.ORGANIZE_SIDEBAR, openOrganizer);

// The settings follow the person into every account. The default order here
// clears them only after "Restore default", or when they say nothing about
// screens that are not on this menu (another account, inboxes still loading).
const saveLayout = ({ sections, isDefault, isRestored }) => {
  const saved = isRestored ? null : savedLayout.value;
  updateUISettings({
    sidebar_layout:
      isDefault && !hasOtherScreens(sections, saved)
        ? null
        : buildLayout(sections, saved),
  });
};

// Footer: one entry to the settings hub, lit on every settings screen that
// has no entry of its own above.
const settingsEntry = computed(() => ({
  name: 'Settings',
  label: t('NAV_HUB.SETTINGS.TITLE'),
  icon: 'i-lucide-settings',
  to: accountScopedRoute(NAV_HUB_ROUTE, { hub: 'settings' }),
  activeOn: [
    'settings_home',
    'profile_settings_index',
    ...hubRouteNames('settings'),
  ].filter(name => !claimedRouteNames.value.has(name)),
}));

const { fixedEntry, openArea, linkOf } = useAreaNavigation({
  areas,
  fixedEntries: computed(() =>
    isChatSystem.value
      ? [inboxEntry.value, needsYouEntry.value, settingsEntry.value]
      : [...systemMenu.value, settingsEntry.value]
  ),
  storageKey: computed(() => `${accountId.value}:${currentUserId.value}`),
});

const railEntry = entry => ({
  label: entry.label,
  icon: entry.icon,
  to: entry.to,
  count: countOf(entry),
  isActive: fixedEntry.value?.name === entry.name,
});
const isChatEntryOn = entry => isChatSystem.value && isEntryVisible(entry);
const overview = computed(() =>
  isChatEntryOn(inboxEntry.value) ? railEntry(inboxEntry.value) : null
);
const needsYou = computed(() =>
  isChatEntryOn(needsYouEntry.value) ? railEntry(needsYouEntry.value) : null
);
// The screens of a system without areas, in the place of the two above.
const systemEntries = computed(() =>
  systemMenu.value.map(entry => ({
    key: entry.name.toLowerCase().replace(/\s+/g, '-'),
    ...railEntry(entry),
  }))
);
// The settings hub is a page of the Chat: someone without that system still
// reaches their own profile from the menu of the person.
const settings = computed(() =>
  hasChat.value ? railEntry(settingsEntry.value) : null
);

const shownAreas = computed(() =>
  areas.value
    .filter(({ isShown }) => isShown)
    .map(area => ({ ...area, to: linkOf(area.name) }))
);

// The panel stays next to the rail while an area is open. With the menu folded
// it only floats over the page, while the mouse is on the rail.
const isPinned = computed(() => Boolean(openArea.value) && !isCollapsed.value);
const {
  flyoutName,
  openFlyout,
  closeFlyout,
  hoverArea,
  keepFlyout,
  leaveFlyout,
} = useAreaFlyout(
  computed(() => isCollapsed.value && !isMobile.value && !isResizing.value)
);
const panelArea = computed(() =>
  isPinned.value
    ? openArea.value
    : areas.value.find(({ name }) => name === flyoutName.value)
);

const onHoverArea = name => {
  if (name) hoverArea(name);
  else closeFlyout();
};

const onClickOutside = () => {
  closeFlyout();
  closeMobileSidebar();
};

const hasChangelog = computed(
  () => isOnChatwootCloud.value && !isACustomBrandedInstance.value
);
const menuWidth = computed(
  () => RAIL_WIDTH + (isPinned.value ? sidebarWidth.value : 0)
);
</script>

<template>
  <aside
    v-on-click-outside="[
      onClickOutside,
      {
        ignore: [
          '#mobile-sidebar-launcher',
          '[data-popover-content]',
          '[data-popover-backdrop]',
        ],
      },
    ]"
    class="bg-n-background flex text-sm fixed top-0 ltr:left-0 rtl:right-0 h-full z-40 w-full max-w-md md:max-w-none md:w-auto md:relative md:flex-shrink-0 md:ltr:translate-x-0 md:rtl:translate-x-0"
    :class="[
      {
        'shadow-lg md:shadow-none': isMobileSidebarOpen,
        'ltr:-translate-x-full rtl:translate-x-full': !isMobileSidebarOpen,
        'transition-transform duration-200 ease-out md:transition-[width]':
          !isResizing,
      },
    ]"
    :style="isMobile ? undefined : { width: `${menuWidth}px` }"
    @mouseenter="keepFlyout"
    @mouseleave="leaveFlyout"
  >
    <SidebarMobileAreas
      v-if="isMobile"
      class="w-full"
      :is-open="isMobileSidebarOpen"
      :overview="overview"
      :needs-you="needsYou"
      :entries="systemEntries"
      :settings="settings"
      :areas="shownAreas"
      :active-area="openArea?.name"
      @close="closeMobileSidebar"
    >
      <template #account>
        <SidebarAccountSwitcher
          class="flex-1 min-w-0 -mx-2"
          @show-create-account-modal="emit('showCreateAccountModal')"
        />
      </template>
      <template v-if="canSwitch" #system>
        <SidebarSystemSwitcher is-row />
      </template>
      <!-- Search and new conversation belong to the Chat. -->
      <template v-if="isChatSystem" #search>
        <SidebarSearchRow />
      </template>
      <template v-if="hasChangelog" #extra>
        <SidebarChangelogCard />
      </template>
      <template #profile>
        <SidebarProfileMenu
          class="flex-1"
          :can-organize="isChatSystem"
          @open-key-shortcut-modal="emit('openKeyShortcutModal')"
          @organize-menu="openOrganizer"
        />
      </template>
    </SidebarMobileAreas>
    <template v-else>
      <SidebarAreaRail
        class="z-20"
        :overview="overview"
        :needs-you="needsYou"
        :entries="systemEntries"
        :settings="settings"
        :areas="shownAreas"
        :active-area="openArea?.name"
        :label="t('NAV_HUB.AREAS.LABEL')"
        @hover="onHoverArea"
        @select="openFlyout"
      >
        <!-- The account name is on the panel; without it, the logo switches. -->
        <template #top>
          <Logo v-if="isPinned" class="my-1.5 size-8" />
          <SidebarAccountSwitcher
            v-else
            is-collapsed
            @show-create-account-modal="emit('showCreateAccountModal')"
          />
        </template>
        <template v-if="canSwitch" #system>
          <SidebarSystemSwitcher />
        </template>
        <template v-if="!isPinned" #tools>
          <SidebarChangelogButton v-if="hasChangelog" />
          <SidebarSearchRow v-if="isChatSystem" is-icon-only />
        </template>
        <template #profile>
          <SidebarProfileMenu
            is-collapsed
            :can-organize="isChatSystem"
            @open-key-shortcut-modal="emit('openKeyShortcutModal')"
            @organize-menu="openOrganizer"
          />
        </template>
      </SidebarAreaRail>
      <div
        v-if="panelArea"
        class="flex flex-col h-full min-w-0 border-e border-n-weak bg-n-background"
        :class="
          isPinned
            ? 'flex-1'
            : 'absolute inset-y-0 z-10 start-full w-[216px] shadow-lg'
        "
        :data-area-panel="isPinned ? 'pinned' : 'floating'"
      >
        <div v-if="isPinned" class="grid flex-shrink-0 gap-3 px-2 pt-3 pb-3">
          <SidebarAccountSwitcher
            class="min-w-0"
            @show-create-account-modal="emit('showCreateAccountModal')"
          />
          <SidebarSearchRow />
        </div>
        <SidebarAreaPanel
          :key="panelArea.name"
          class="flex-1 min-h-0 px-2 pb-5 overflow-y-auto no-scrollbar"
          :class="{ 'pt-4': !isPinned }"
          :label="panelArea.label"
          :items="panelArea.items"
          @choose="closeFlyout"
        />
        <SidebarChangelogCard v-if="isPinned && hasChangelog" />
      </div>
      <!-- The panel has a width to drag; the rail alone has none. -->
      <div
        v-if="openArea"
        class="absolute top-0 h-full w-1 cursor-col-resize z-40 ltr:right-0 rtl:left-0 group"
        data-resize-handle
        @mousedown="onResizeStart"
        @touchstart="onResizeStart"
        @dblclick="onResizeHandleDoubleClick"
      >
        <div
          class="absolute top-0 h-full w-px ltr:right-0 rtl:left-0 bg-transparent group-hover:bg-n-brand transition-colors"
          :class="{ 'bg-n-brand': isResizing }"
        />
      </div>
    </template>
    <SidebarOrganizer
      ref="organizer"
      :sections="arrangedSections"
      :default-sections="arrangeSections(defaultSections)"
      :has-saved-layout="Boolean(uiSettings.sidebar_layout)"
      @save="saveLayout"
    />
    <GoogleReviewsWatcher v-if="hasSocial && can(ATTENDANCE_PERMISSIONS)" />
    <!-- The number of "Precisa de você" is read for everyone with the Chat; the
         warnings of the AI only show with the module. -->
    <CrmAlertsWatcher
      v-if="hasChat"
      :toasts="isAdminOrAgent && isModuleOn(FEATURE_FLAGS.AI_AGENTS)"
    />
  </aside>
</template>
