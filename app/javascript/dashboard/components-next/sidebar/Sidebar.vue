<script setup>
import { h, ref, computed, onMounted, watch } from 'vue';
import {
  provideSidebarContext,
  useRouteAccess,
  useSidebarResize,
} from './provider';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useKbd } from 'dashboard/composables/utils/useKbd';
import { useCommandBar } from '@chatwoot/jumpbar';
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
import { useTwilioDialer } from 'dashboard/composables/useTwilioDialer';
import { useSocialAccess } from 'dashboard/composables/useSocialAccess';
import {
  WEBMAIL_ROUTES,
  WEBMAIL_ROUTE_NAMES,
} from 'dashboard/routes/dashboard/webmail/helpers/folders';

import Button from 'dashboard/components-next/button/Button.vue';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import SidebarGroup from './SidebarGroup.vue';
import SidebarSection from './SidebarSection.vue';
import SidebarProfileMenu from './SidebarProfileMenu.vue';
import SidebarOrganizer from './SidebarOrganizer.vue';
import SidebarChangelogCard from './SidebarChangelogCard.vue';
import SidebarChangelogButton from './SidebarChangelogButton.vue';
import ChannelLeaf from './ChannelLeaf.vue';
import ChannelIcon from 'next/icon/ChannelIcon.vue';
import EmojiIcon from 'next/emoji-icon-picker/EmojiIcon.vue';
import SidebarAccountSwitcher from './SidebarAccountSwitcher.vue';
import Logo from 'next/icon/Logo.vue';
import ComposeConversation from 'dashboard/components-next/NewConversation/ComposeConversation.vue';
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
  AGENT_ROUTE_NAMES as AI_AGENT_ROUTE_NAMES,
  KNOWLEDGE_ROUTE_NAMES as AI_KNOWLEDGE_ROUTE_NAMES,
  ROUTER_ROUTE_NAMES as AI_ROUTER_ROUTE_NAMES,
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
import {
  CHATBOT_ROUTE_NAMES,
  ROUTES as CHATBOT_ROUTES,
} from 'dashboard/routes/dashboard/crm/chatbots/helpers/constants';
import { CASE_ROUTE } from 'dashboard/routes/dashboard/crm/supportCaseRoutes';
import { ATTENDANCE_ROUTE } from 'dashboard/routes/dashboard/crm/attendance/attendance.routes';
import { TWILIO_DIALER_ROUTE } from 'dashboard/routes/dashboard/dialer/dialer.routes';
import {
  CALL_CONVERSATION_ROUTE,
  livesInConversations,
} from 'dashboard/routes/dashboard/conversation/helpers/channelHome';
import { CALL_LOG_ROUTE } from 'dashboard/routes/dashboard/callLog/callLog.routes';
import {
  AUTOMATION_ROUTES,
  INSTAGRAM_COMMENTS_ROUTE,
} from 'dashboard/routes/dashboard/instagramComments/instagramComments.routes';
import { SOCIAL_ROUTES } from 'dashboard/routes/dashboard/social/social.routes';
import CrmAlertsWatcher from 'dashboard/routes/dashboard/crm/alerts/CrmAlertsWatcher.vue';
import {
  arrangeSections,
  buildLayout,
  hasOtherScreens,
} from 'dashboard/helper/sidebarLayout';
import {
  NAV_HUB_ITEMS,
  NAV_HUB_ROUTE,
  hubRouteNames,
} from 'dashboard/helper/navigationHubs';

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
const store = useStore();

const searchShortcut = useKbd([`$mod`, 'k']);
const commandBar = useCommandBar();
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

// On mobile, sidebar is always expanded (flyout mode)
const isEffectivelyCollapsed = computed(
  () => !isMobile.value && isCollapsed.value
);

// Resize handle logic
const isResizing = ref(false);
const startX = ref(0);
const startWidth = ref(0);

provideSidebarContext({
  expandedItem,
  setExpandedItem,
  isCollapsed: isEffectivelyCollapsed,
  sidebarWidth,
  isResizing,
});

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
const allUnreadCount = useMapGetter(
  'conversationUnreadCounts/getAllUnreadCount'
);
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
  store.dispatch('labels/get');
  store.dispatch('inboxes/get');
  store.dispatch('notifications/unReadCount');
  store.dispatch('teams/get');
  store.dispatch('attributes/get');
  store.dispatch('customViews/get', 'conversation');
  store.dispatch('customViews/get', 'contact');
});

watch([accountId, hasConversationUnreadCounts], fetchConversationUnreadCounts, {
  immediate: true,
});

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

const { canOpenDialer, openDialer } = useTwilioDialer();
const { hasSocialInbox } = useSocialAccess();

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

watch([accountId, hasEmailInboxes], fetchWebmailAccounts, {
  immediate: true,
});

// Realtime events arrive in bursts (message + conversation update); the
// badge refreshes once after they settle.
const WEBMAIL_BADGE_REFRESH_MS = 1000;
const refreshWebmailBadge = debounce(
  () => fetchWebmailAccounts([accountId.value, hasEmailInboxes.value]),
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
  [accountId, currentRole],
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

// Last entry of a section: opens the hub page that lists every screen of
// the group. It lights up on the hub-only screens of the group (Leads,
// Companies, all reports...) and on every screen of the entries the person
// hid, details included; `claimed` holds the screens that already have their
// own entry in the sidebar.
const seeAllEntry = (hub, claimed, hidden) => ({
  name: `See all ${hub}`,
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

// Daily screens, grouped by goal. Everything else of a group lives in its
// hub page ("See all in ..."); settings live in the footer.
const sectionEntries = computed(() => ({
  // Quick replies, macros and the other settings of the service live only on
  // "Ver tudo em Atendimento" (user's request, 21/12).
  service: [
    {
      name: 'Conversation',
      label: t('SIDEBAR.CONVERSATIONS'),
      icon: 'i-lucide-message-circle',
      children: [
        {
          name: 'All',
          label: t('SIDEBAR.ALL_CONVERSATIONS'),
          icon: 'i-lucide-inbox',
          // The server already leaves emails and phone calls out of this number.
          badgeCount: allUnreadCount.value,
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
    // Atendimento: the queue (with what the AI passed to people and the cases
    // it opened), AI-answered, mine, late and history. It replaced the Central
    // de alertas, so its count shows the AI alerts nobody attended yet.
    ...onlyIf(isAdminOrAgent.value, [
      {
        name: 'CRM Attendance',
        label: t('CRM_ATTENDANCE.SIDEBAR'),
        icon: 'i-lucide-headset',
        to: accountScopedRoute(ATTENDANCE_ROUTE),
        activeOn: [ATTENDANCE_ROUTE, CASE_ROUTE],
        getterKeys: { count: 'crmAlerts/getOpenCount' },
      },
    ]),
    // A window over the current screen, not a page: it never lights up.
    ...onlyIf(isAdminOrAgent.value && canOpenDialer.value, [
      {
        name: 'Twilio Dialer',
        label: t('TWILIO_VOICE_CALL.DIALER.SIDEBAR'),
        icon: 'i-lucide-phone',
        to: accountScopedRoute(TWILIO_DIALER_ROUTE),
        action: () => {
          closeMobileSidebar();
          openDialer();
        },
      },
    ]),
    ...onlyIf(isAdminOrAgent.value, [
      {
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
  // Apart from the service (user's request, 28/12). Direct and Messenger chats
  // are conversations and stay there.
  social: onlyIf(hasSocialInbox.value, [
    {
      name: 'Social Posts',
      label: t('SOCIAL_MEDIA.POSTS.TITLE'),
      icon: 'i-lucide-calendar-days',
      to: accountScopedRoute(SOCIAL_ROUTES.POSTS),
      activeOn: [
        SOCIAL_ROUTES.POSTS,
        SOCIAL_ROUTES.NEW_POST,
        SOCIAL_ROUTES.EDIT_POST,
      ],
    },
    {
      name: 'Social Stories',
      label: t('SOCIAL_STORIES.TITLE'),
      icon: 'i-lucide-circle-dashed',
      to: accountScopedRoute(SOCIAL_ROUTES.STORIES),
      activeOn: [
        SOCIAL_ROUTES.STORIES,
        SOCIAL_ROUTES.NEW_STORY,
        SOCIAL_ROUTES.EDIT_STORY,
        SOCIAL_ROUTES.NEW_STORY_RULE,
        SOCIAL_ROUTES.EDIT_STORY_RULE,
      ],
    },
    {
      name: 'Instagram Comments',
      label: t('INSTAGRAM_COMMENTS.SIDEBAR'),
      icon: 'i-lucide-message-circle-heart',
      to: accountScopedRoute(INSTAGRAM_COMMENTS_ROUTE),
      activeOn: [INSTAGRAM_COMMENTS_ROUTE],
    },
    {
      name: 'Comment Automations',
      label: t('INSTAGRAM_COMMENTS.AUTOMATIONS.OPEN'),
      icon: 'i-lucide-zap',
      to: accountScopedRoute(AUTOMATION_ROUTES.LIST),
      activeOn: Object.values(AUTOMATION_ROUTES),
    },
    {
      name: 'Social Library',
      label: t('SOCIAL_MEDIA.LIBRARY.TITLE'),
      icon: 'i-lucide-images',
      to: accountScopedRoute(SOCIAL_ROUTES.LIBRARY),
      activeOn: [SOCIAL_ROUTES.LIBRARY],
    },
  ]),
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
  // Configurações da IA live only on "Ver tudo em IA", which lights up on their
  // screens. The knowledge came back to the menu (user's request, 26/12).
  ai: [
    // Equipe de IA: who may open the Central sees it (its route decides).
    {
      name: 'CRM AI Team',
      label: t('CRM_AI_TEAM.SIDEBAR'),
      icon: 'i-lucide-sparkles',
      to: accountScopedRoute(AI_TEAM_ROUTES.CENTRAL),
      activeOn: AI_TEAM_ROUTE_NAMES,
    },
    // Administrators and the roles with ai_agent_manage.
    ...onlyIf(can('ai_agent_manage'), [
      {
        name: 'CRM AI Agents',
        label: t('CRM_AI_AGENTS.SIDEBAR'),
        icon: 'i-lucide-bot',
        to: accountScopedRoute(AI_ROUTES.INDEX),
        activeOn: AI_AGENT_ROUTE_NAMES,
      },
      {
        name: 'CRM AI Knowledge',
        label: t('CRM_AI_KNOWLEDGE.PAGE_TITLE'),
        icon: 'i-lucide-book-open',
        to: accountScopedRoute(AI_ROUTES.KNOWLEDGE),
        activeOn: AI_KNOWLEDGE_ROUTE_NAMES,
      },
      {
        name: 'CRM AI Routers',
        label: t('CRM_AI_ROUTERS.SIDEBAR'),
        icon: 'i-lucide-split',
        to: accountScopedRoute(AI_ROUTES.ROUTERS),
        activeOn: AI_ROUTER_ROUTE_NAMES,
      },
      {
        name: 'CRM Chatbots',
        label: t('CRM_CHATBOTS.SIDEBAR'),
        icon: 'i-lucide-bot-message-square',
        to: accountScopedRoute(CHATBOT_ROUTES.INDEX),
        activeOn: CHATBOT_ROUTE_NAMES,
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
  channels: [
    {
      name: 'Connections',
      label: t('NAV_HUB.ITEMS.INBOXES.TITLE'),
      icon: 'i-lucide-plug',
      to: accountScopedRoute('settings_inbox_list'),
      activeOn: [
        'settings_inbox_list',
        'settings_inbox_show',
        'settings_inbox_new',
        'settings_inbox_finish',
        'settings_inboxes_page_channel',
        'settings_inboxes_add_agents',
        'google_business_settings',
      ],
    },
    {
      name: 'WhatsApp Templates',
      label: t('NAV_HUB.ITEMS.WHATSAPP_TEMPLATES.TITLE'),
      icon: 'i-lucide-layout-template',
      to: accountScopedRoute('settings_templates'),
      activeOn: [
        'settings_templates',
        'settings_templates_new',
        'settings_templates_edit',
      ],
    },
    {
      name: 'WhatsApp Flows',
      label: t('NAV_HUB.ITEMS.WHATSAPP_FLOWS.TITLE'),
      icon: 'i-lucide-workflow',
      to: accountScopedRoute('settings_whatsapp_flows'),
      activeOn: ['settings_whatsapp_flows'],
    },
  ],
  // Reports split by subject: the live overview, the service numbers in one
  // dropdown, email on its own (it has its own metrics) and sales.
  analysis: [
    {
      name: 'Overview Reports',
      label: t('NAV_HUB.ITEMS.PERFORMANCE.TITLE'),
      icon: 'i-lucide-chart-spline',
      to: accountScopedRoute('account_overview_reports'),
      activeOn: ['account_overview_reports'],
    },
    {
      name: 'Service Reports',
      label: t('NAV_HUB.SIDEBAR.SERVICE_REPORTS'),
      icon: 'i-lucide-messages-square',
      children: [
        {
          name: 'Conversation Reports',
          label: t('NAV_HUB.ITEMS.CONVERSATION_REPORTS.TITLE'),
          to: accountScopedRoute('conversation_reports'),
          activeOn: ['conversation_reports'],
        },
        {
          name: 'Agent Reports',
          label: t('NAV_HUB.ITEMS.AGENT_REPORTS.TITLE'),
          to: accountScopedRoute('agent_reports_index'),
          activeOn: ['agent_reports_index', 'agent_reports_show'],
        },
        {
          name: 'Team Reports',
          label: t('NAV_HUB.ITEMS.TEAM_REPORTS.TITLE'),
          to: accountScopedRoute('team_reports_index'),
          activeOn: ['team_reports_index', 'team_reports_show'],
        },
        {
          name: 'Inbox Reports',
          label: t('NAV_HUB.ITEMS.INBOX_REPORTS.TITLE'),
          to: accountScopedRoute('inbox_reports_index'),
          activeOn: ['inbox_reports_index', 'inbox_reports_show'],
        },
        {
          name: 'Label Reports',
          label: t('NAV_HUB.ITEMS.LABEL_REPORTS.TITLE'),
          to: accountScopedRoute('label_reports_index'),
          activeOn: ['label_reports_index', 'label_reports_show'],
        },
        {
          name: 'Satisfaction',
          label: t('NAV_HUB.ITEMS.CSAT.TITLE'),
          to: accountScopedRoute('csat_reports'),
          activeOn: ['csat_reports'],
        },
      ],
    },
    {
      name: 'Email Reports',
      label: t('NAV_HUB.ITEMS.EMAIL_REPORTS.TITLE'),
      icon: 'i-lucide-mail',
      to: accountScopedRoute('email_reports'),
      activeOn: ['email_reports'],
    },
    {
      // Funnels, leads and ads in numbers.
      name: 'Sales Reports',
      label: t('NAV_HUB.ITEMS.SALES_REPORTS.TITLE'),
      icon: 'i-lucide-handshake',
      to: accountScopedRoute('sales_reports'),
      activeOn: ['sales_reports'],
    },
    {
      // What the AI agents did: handled, solved alone, handoffs, actions.
      name: 'AI Reports',
      label: t('NAV_HUB.ITEMS.AI_REPORTS.TITLE'),
      icon: 'i-lucide-bot',
      to: accountScopedRoute('ai_reports'),
      activeOn: ['ai_reports'],
    },
    {
      // WhatsApp calls: volume, unanswered, length, who answered.
      name: 'Call Reports',
      label: t('NAV_HUB.ITEMS.CALL_REPORTS.TITLE'),
      icon: 'i-lucide-phone',
      to: accountScopedRoute('call_reports'),
      activeOn: ['call_reports'],
    },
    {
      // The scores the AI gave to conversations and calls.
      name: 'Ratings',
      label: t('NAV_HUB.ITEMS.RATINGS.TITLE'),
      icon: 'i-lucide-star',
      to: accountScopedRoute('activity_log_ratings'),
      activeOn: ['activity_log_ratings', 'activity_log_rating'],
    },
    {
      // Everything people and the AI did, in one place.
      name: 'Activity Log',
      label: t('NAV_HUB.ITEMS.ACTIVITY_LOG.TITLE'),
      icon: 'i-lucide-scroll-text',
      to: accountScopedRoute('activity_log'),
      activeOn: ['activity_log'],
    },
  ],
}));

const SECTION_HUBS = {
  service: 'service',
  social: 'social',
  crm: 'crm',
  marketing: 'marketing',
  ai: 'ai',
  analysis: 'analysis',
};
const SECTION_ORDER = [
  'service',
  'social',
  'crm',
  'marketing',
  'ai',
  'channels',
  'analysis',
];

// The Caixa de Entrada sits above every section: it gathers what needs the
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

// A screen the person hid has no entry: "See all" lights up on it.
const hiddenItems = computed(
  () => uiSettings.value.sidebar_layout?.hidden_items || []
);

const claimedRouteNames = computed(
  () =>
    new Set(
      routeNamesOf([
        inboxEntry.value,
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
const hasOpenCard = hub =>
  NAV_HUB_ITEMS.some(
    item =>
      item.hub === hub &&
      item.route &&
      !item.agentsWhenShared &&
      (!item.needsSocialInbox || hasSocialInbox.value) &&
      router.hasRoute(item.route) &&
      isAllowed(accountScopedRoute(item.route, item.params))
  );

// A section lists only the entries this person and account may open. It shows
// while it has one, or while its hub still has a card to open.
const defaultSections = computed(() =>
  SECTION_ORDER.filter(
    name =>
      sectionEntries.value[name].some(isEntryVisible) ||
      hasOpenCard(SECTION_HUBS[name])
  ).map(name => ({
    name,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`NAV_HUB.SIDEBAR.${name.toUpperCase()}`),
    items: sectionEntries.value[name].filter(isEntryVisible),
  }))
);

// The same sections, the way the person arranged them.
const arrangedSections = computed(() =>
  arrangeSections(defaultSections.value, uiSettings.value.sidebar_layout)
);

const menuSections = computed(() =>
  arrangedSections.value
    .filter(({ isShown }) => isShown)
    .map(({ name, label, items }) => {
      const hub = SECTION_HUBS[name];
      const shown = items
        .filter(({ isShown }) => isShown)
        .map(({ isShown, ...entry }) => entry);
      const hidden = items.filter(({ isShown }) => !isShown);
      return {
        name,
        label,
        items: hub
          ? [...shown, seeAllEntry(hub, claimedRouteNames.value, hidden)]
          : shown,
      };
    })
    .filter(({ items }) => items.length)
);

const organizer = ref(null);
const openOrganizer = () => organizer.value?.open();
useEmitter(BUS_EVENTS.ORGANIZE_SIDEBAR, openOrganizer);

// The settings follow the person into every account. The default order here
// clears them only after "Restore default", or when they say nothing about
// screens that are not on this menu (another account, inboxes still loading).
const saveLayout = ({ sections, isDefault, isRestored }) => {
  const saved = isRestored ? null : uiSettings.value.sidebar_layout;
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

// Folded sections, saved per user like the sidebar width.
const foldedSections = computed(
  () => uiSettings.value.sidebar_folded_sections || []
);

const toggleSection = name => {
  const folded = foldedSections.value;
  updateUISettings({
    sidebar_folded_sections: folded.includes(name)
      ? folded.filter(section => section !== name)
      : [...folded, name],
  });
};
</script>

<template>
  <aside
    v-on-click-outside="[
      closeMobileSidebar,
      {
        ignore: [
          '#mobile-sidebar-launcher',
          '[data-popover-content]',
          '[data-popover-backdrop]',
        ],
      },
    ]"
    class="bg-n-background flex flex-col text-sm pb-px fixed top-0 ltr:left-0 rtl:right-0 h-full z-40 w-60 md:w-auto md:relative md:flex-shrink-0 md:ltr:translate-x-0 md:rtl:translate-x-0 ltr:border-r rtl:border-l border-n-weak"
    :class="[
      {
        'shadow-lg md:shadow-none': isMobileSidebarOpen,
        'ltr:-translate-x-full rtl:translate-x-full': !isMobileSidebarOpen,
        'transition-transform duration-200 ease-out md:transition-[width]':
          !isResizing,
      },
    ]"
    :style="isMobile ? undefined : { width: `${sidebarWidth}px` }"
  >
    <section
      class="grid"
      :class="isEffectivelyCollapsed ? 'mt-3 mb-6 gap-4' : 'mt-1 mb-4 gap-2'"
    >
      <div
        class="flex gap-2 items-center min-w-0"
        :class="{
          'justify-center px-1': isEffectivelyCollapsed,
          'px-2': !isEffectivelyCollapsed,
        }"
      >
        <template v-if="isEffectivelyCollapsed">
          <SidebarAccountSwitcher
            is-collapsed
            @show-create-account-modal="emit('showCreateAccountModal')"
          />
        </template>
        <template v-else>
          <div class="grid flex-shrink-0 place-content-center size-6">
            <Logo class="size-4" />
          </div>
          <div class="flex-shrink-0 w-px h-3 bg-n-strong" />
          <SidebarAccountSwitcher
            class="flex-grow -mx-1 min-w-0"
            @show-create-account-modal="emit('showCreateAccountModal')"
          />
        </template>
      </div>
      <div
        class="flex gap-2 min-w-0"
        :class="isEffectivelyCollapsed ? 'flex-col items-center' : 'px-2'"
      >
        <div
          v-if="!isEffectivelyCollapsed"
          class="flex items-center w-full min-w-0 h-7 rounded-lg outline outline-1 outline-n-weak bg-n-button-color transition-all duration-100 ease-out"
        >
          <RouterLink
            :to="{ name: 'search' }"
            class="flex flex-grow gap-2 items-center px-2 py-1 min-w-0 h-7"
          >
            <span
              class="flex-shrink-0 i-lucide-search size-4 text-n-slate-10"
            />
            <span class="flex-grow min-w-0 truncate text-start text-n-slate-10">
              {{ t('SIDEBAR.SEARCH') }}
            </span>
          </RouterLink>
          <button
            type="button"
            class="flex-shrink-0 px-2 h-full text-xs tracking-wide whitespace-nowrap rounded-e-lg text-n-slate-10 hover:text-n-slate-12 hover:bg-n-alpha-2 dark:hover:bg-n-slate-9/30"
            :title="t('COMMAND_BAR.SEARCH_PLACEHOLDER')"
            @click="commandBar.open()"
          >
            {{ searchShortcut }}
          </button>
        </div>
        <RouterLink
          v-else
          :to="{ name: 'search' }"
          class="flex items-center justify-center size-8 rounded-lg outline outline-1 outline-n-weak bg-n-button-color transition-all duration-100 ease-out hover:bg-n-alpha-2 dark:hover:bg-n-slate-9/30"
          :title="t('COMBOBOX.SEARCH_PLACEHOLDER')"
        >
          <span class="i-lucide-search size-4 text-n-slate-11" />
        </RouterLink>
        <ComposeConversation align="start">
          <template #trigger="{ isOpen }">
            <Button
              icon="i-lucide-pen-line"
              color="slate"
              size="sm"
              class="dark:hover:!bg-n-slate-9/30"
              :class="[
                isEffectivelyCollapsed
                  ? '!size-8 !outline-n-weak !text-n-slate-11'
                  : '!h-7 !outline-n-weak !text-n-slate-11',
                { '!bg-n-alpha-2 dark:!bg-n-slate-9/30': isOpen },
              ]"
            />
          </template>
        </ComposeConversation>
      </div>
    </section>
    <nav
      class="grid overflow-y-scroll flex-grow gap-2 pb-5 no-scrollbar min-w-0"
      :class="isEffectivelyCollapsed ? 'px-1' : 'px-2'"
    >
      <ul class="flex flex-col gap-2 m-0 list-none min-w-0">
        <SidebarGroup v-if="isEntryVisible(inboxEntry)" v-bind="inboxEntry" />
        <SidebarSection
          v-for="section in menuSections"
          :key="section.name"
          :name="section.name"
          :label="section.label"
          :is-folded="foldedSections.includes(section.name)"
          @toggle="toggleSection"
        >
          <SidebarGroup
            v-for="item in section.items"
            :key="item.name"
            v-bind="item"
          />
        </SidebarSection>
      </ul>
      <button
        v-if="!isEffectivelyCollapsed"
        type="button"
        data-organize-menu
        class="flex items-center self-start w-full min-w-0 gap-2 px-1.5 text-xs rounded-md min-h-7 text-n-slate-10 hover:text-n-slate-12 hover:bg-n-alpha-1"
        @click="openOrganizer"
      >
        <span class="flex-shrink-0 i-lucide-sliders-horizontal size-3.5" />
        <span class="truncate">{{ t('NAV_HUB.ORGANIZE.OPEN') }}</span>
      </button>
    </nav>
    <section
      class="flex relative flex-col flex-shrink-0 gap-1 justify-between items-center"
    >
      <div
        class="pointer-events-none absolute inset-x-0 -top-[1.938rem] h-8 bg-gradient-to-t from-n-background to-transparent"
      />
      <SidebarChangelogCard
        v-if="
          isOnChatwootCloud &&
          !isACustomBrandedInstance &&
          !isEffectivelyCollapsed
        "
      />
      <SidebarChangelogButton
        v-if="
          isOnChatwootCloud &&
          !isACustomBrandedInstance &&
          isEffectivelyCollapsed
        "
      />
      <ul
        class="flex flex-col w-full gap-1 pt-1 m-0 list-none min-w-0 border-t border-n-weak"
        :class="isEffectivelyCollapsed ? 'items-center px-1' : 'px-2'"
      >
        <SidebarGroup v-bind="settingsEntry" />
      </ul>
      <div
        class="px-1 py-1.5 flex-shrink-0 flex w-full z-50 gap-2 items-center border-t border-n-weak shadow-[0px_-2px_4px_0px_rgba(27,28,29,0.02)]"
        :class="isEffectivelyCollapsed ? 'justify-center' : 'justify-between'"
      >
        <SidebarProfileMenu
          :is-collapsed="isEffectivelyCollapsed"
          @open-key-shortcut-modal="emit('openKeyShortcutModal')"
        />
      </div>
    </section>
    <!-- Resize Handle (desktop only) -->
    <div
      class="hidden md:block absolute top-0 h-full w-1 cursor-col-resize z-40 ltr:right-0 rtl:left-0 group"
      @mousedown="onResizeStart"
      @touchstart="onResizeStart"
      @dblclick="onResizeHandleDoubleClick"
    >
      <div
        class="absolute top-0 h-full w-px ltr:right-0 rtl:left-0 bg-transparent group-hover:bg-n-brand transition-colors"
        :class="{ 'bg-n-brand': isResizing }"
      />
    </div>
    <SidebarOrganizer
      ref="organizer"
      :sections="arrangedSections"
      :default-sections="arrangeSections(defaultSections)"
      :has-saved-layout="Boolean(uiSettings.sidebar_layout)"
      @save="saveLayout"
    />
    <CrmAlertsWatcher
      v-if="isAdminOrAgent && isModuleOn(FEATURE_FLAGS.AI_AGENTS)"
    />
  </aside>
</template>
