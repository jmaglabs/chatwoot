import AuthAPI from '../api/auth';
import types from '../store/mutation-types';
import BaseActionCableConnector from '../../shared/helpers/BaseActionCableConnector';
import DashboardAudioNotificationHelper from './AudioAlerts/DashboardAudioNotificationHelper';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { emitter } from 'shared/helpers/mitt';
import { useAlert } from 'dashboard/composables';
import { useImpersonation } from 'dashboard/composables/useImpersonation';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { WHATSAPP_VOICE_CALL_EVENTS } from 'dashboard/composables/useWhatsappVoiceCall';
import { TWILIO_VOICE_CALL_EVENTS } from 'dashboard/composables/useTwilioVoiceCall';

const { isImpersonating } = useImpersonation();
// Same beat as the presence: the backend forgets a viewer after 60 s without it.
const VIEWING_INTERVAL_MS = 20000;
const UNREAD_COUNTS_REFETCH_THROTTLE_MS = 5000;
const HANDOFF_ALERT_WINDOW_MS = 2500;
const FILTERED_UNREAD_COUNTS_REFRESH_RETRY_MS = 30000;
const FILTERED_UNREAD_COUNTS_REFRESH_RETRY_JITTER_MS = 15000;
const MENTION_UNREAD_COUNTS_REFETCH_DELAY_MS =
  UNREAD_COUNTS_REFETCH_THROTTLE_MS;
const getFilteredUnreadCountsRefreshRetryDelay = () =>
  FILTERED_UNREAD_COUNTS_REFRESH_RETRY_MS +
  Math.random() * FILTERED_UNREAD_COUNTS_REFRESH_RETRY_JITTER_MS;

class ActionCableConnector extends BaseActionCableConnector {
  constructor(app, pubsubToken) {
    const { websocketURL = '' } = window.chatwootConfig || {};
    super(app, pubsubToken, websocketURL);
    this.CancelTyping = {};
    this.aiActivityTimers = {};
    this.viewingConversationId = null;
    this.viewingTimer = null;
    emitter.on(BUS_EVENTS.CONVERSATION_VIEWING, this.onViewingChanged);
    this.pendingHandoffAlerts = new Map();
    this.lastUnreadCountsFetchAt = null;
    this.unreadCountsFetchTimer = null;
    this.mentionUnreadCountsFetchTimer = null;
    this.mentionUnreadCountsRetryTimer = null;
    this.filteredUnreadCountsRetryTimer = null;
    this.events = {
      'monitor.updated': this.onMonitorUpdated,
      'message.created': this.onMessageCreated,
      'message.updated': this.onMessageUpdated,
      'message.reaction_updated': this.onMessageReactionUpdated,
      'conversation.created': this.onConversationCreated,
      'webmail.conversation_created': this.onWebmailConversationCreated,
      'conversation.bot_handoff': this.onConversationBotHandoff,
      'conversation.status_changed': this.onStatusChange,
      'user:logout': this.onLogout,
      'page:reload': this.onReload,
      // The role of the person (Configurações > Funções) changed: what each screen shows too.
      'account_user.access_changed': this.onReload,
      'conversation.access_revoked': this.onConversationAccessRevoked,
      'assignee.changed': this.onAssigneeChanged,
      'conversation.typing_on': this.onTypingOn,
      'conversation.typing_off': this.onTypingOff,
      'conversation.viewers': this.onConversationViewers,
      'conversation.ai_activity': this.onConversationAiActivity,
      'conversation.contact_changed': this.onConversationContactChange,
      'presence.update': this.onPresenceUpdate,
      'contact.deleted': this.onContactDelete,
      'contact.updated': this.onContactUpdate,
      'conversation.mentioned': this.onConversationMentioned,
      'notification.created': this.onNotificationCreated,
      'notification.deleted': this.onNotificationDeleted,
      'notification.updated': this.onNotificationUpdated,
      'conversation.read': this.onConversationRead,
      'conversation.updated': this.onConversationUpdated,
      'conversation.messaging_window_updated': this.onMessagingWindowUpdated,
      'conversation.unread_count_changed':
        this.onConversationUnreadCountChanged,
      'account.cache_invalidated': this.onCacheInvalidate,
      'account.enrichment_completed': this.onEnrichmentCompleted,
      'account.billing_updated': this.onBillingUpdated,
      'copilot.message.created': this.onCopilotMessageCreated,
      // The store upserts by ID, so an updated approval card replaces the old one.
      'copilot.message.updated': this.onCopilotMessageCreated,
      'captain.playground.response': this.onCaptainPlaygroundResponse,
      'article.bulk_action_completed': this.onArticleBulkActionCompleted,
      'crm.task_created': this.onCrmTaskCreated,
      'crm.task_updated': this.onCrmTaskUpdated,
      'crm.task_deleted': this.onCrmTaskDeleted,
      'crm.ai_handoff.updated': this.onCrmAiHandoffUpdated,
      'attendance_notice.changed': this.onAttendanceNoticeChanged,
      'macro_run.updated': this.onMacroRunUpdated,
      'instagram_comments.updated': this.onInstagramCommentsUpdated,
      'google_business_reviews.updated': this.onGoogleBusinessReviewsUpdated,
      'crm.support_case.updated': this.onCrmSupportCaseUpdated,
      'crm.ai_budget_alert.updated': this.onCrmAiBudgetAlertUpdated,
      'conversation_export.updated': this.onConversationExportUpdated,
      'whatsapp_voice_call.ringing': this.onWhatsappVoiceCallRinging,
      'whatsapp_voice_call.updated': this.onWhatsappVoiceCallUpdated,
      'twilio_voice_call.ringing': this.onTwilioVoiceCallRinging,
      'twilio_voice_call.updated': this.onTwilioVoiceCallUpdated,
    };
  }

  // eslint-disable-next-line class-methods-use-this
  onReconnect = () => {
    emitter.emit(BUS_EVENTS.WEBSOCKET_RECONNECT);
    this.sendViewing(true);
  };

  // The open conversation (or null), so the team sees who else is looking at it.
  onViewingChanged = ({ conversationId } = {}) => {
    const id = conversationId ? Number(conversationId) : null;
    if (id === this.viewingConversationId) return;
    this.viewingConversationId = id;
    this.sendViewing(true);
    // Beat only while a conversation is open.
    clearInterval(this.viewingTimer);
    this.viewingTimer = id
      ? setInterval(() => this.sendViewing(false), VIEWING_INTERVAL_MS)
      : null;
  };

  sendViewing = initial => {
    if (!initial && !this.viewingConversationId) return;
    try {
      this.subscription.perform('viewing', {
        conversation_id: this.viewingConversationId,
        initial,
      });
    } catch (error) {
      // The cable is reconnecting: the next beat sends it again.
    }
  };

  onConversationViewers = data => {
    this.app.$store.dispatch('conversationLiveStatus/setViewers', {
      conversationId: data.conversation_id,
      viewers: data.viewers,
    });
    this.applyAiActivity(data.conversation_id, data.ai_activity);
  };

  onConversationAiActivity = data => {
    this.applyAiActivity(data.conversation_id, data.activity);
  };

  // The notice goes away at expires_at even when "off" never comes (job died).
  applyAiActivity = (conversationId, activity) => {
    clearTimeout(this.aiActivityTimers[conversationId]);
    this.app.$store.dispatch('conversationLiveStatus/setAiActivity', {
      conversationId,
      activity: activity || null,
    });
    if (!activity) return;
    const wait = Number(activity.expires_at) * 1000 - Date.now();
    this.aiActivityTimers[conversationId] = setTimeout(
      () => this.applyAiActivity(conversationId, null),
      Math.max(wait, 0)
    );
  };

  // eslint-disable-next-line class-methods-use-this
  onMonitorUpdated = data => {
    emitter.emit(BUS_EVENTS.MONITOR_UPDATED, data);
  };

  // The channel may refuse a reaction seconds after taking it: whoever reacted is told why.
  onMessageReactionUpdated = data => {
    const { failure } = data;
    this.app.$store.dispatch('updateMessageReactions', {
      conversationId: data.conversation_id,
      messageId: data.message_id,
      reactions: data.reactions,
    });
    const currentUserId = this.app.$store.getters.getCurrentUser?.id;
    if (failure?.text && failure.user_id === currentUserId) {
      useAlert(failure.text);
    }
  };

  onMessagingWindowUpdated = data => {
    this.app.$store.dispatch('updateMessagingWindow', {
      conversationIds: data.conversation_ids,
      canReply: data.can_reply,
      messagingWindow: data.messaging_window,
    });
  };

  // eslint-disable-next-line class-methods-use-this
  onArticleBulkActionCompleted = () => {
    emitter.emit(BUS_EVENTS.ARTICLE_BULK_ACTION_COMPLETED);
  };

  // Funnel boards and the conversation "Funnels" section patch their own state.
  // eslint-disable-next-line class-methods-use-this
  onCrmTaskCreated = data => {
    emitter.emit(BUS_EVENTS.CRM_TASK_CREATED, data);
  };

  // eslint-disable-next-line class-methods-use-this
  onCrmTaskUpdated = data => {
    emitter.emit(BUS_EVENTS.CRM_TASK_UPDATED, data);
  };

  // eslint-disable-next-line class-methods-use-this
  onCrmTaskDeleted = data => {
    emitter.emit(BUS_EVENTS.CRM_TASK_DELETED, data);
  };

  // Atendimento: the sidebar count, the alerts page and the toast of a
  // new alert listen to this (CrmAlertsWatcher).
  // eslint-disable-next-line class-methods-use-this
  onCrmAiHandoffUpdated = data => {
    emitter.emit(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, data);
  };

  // eslint-disable-next-line class-methods-use-this
  onMacroRunUpdated = data => {
    emitter.emit(BUS_EVENTS.MACRO_RUN_UPDATED, data);
  };

  // Only says which inbox and post changed; the page reads them again.
  // eslint-disable-next-line class-methods-use-this
  onInstagramCommentsUpdated = data => {
    emitter.emit(BUS_EVENTS.INSTAGRAM_COMMENTS_UPDATED, data);
  };

  // Only says that they changed, and how many new ones are negative.
  // eslint-disable-next-line class-methods-use-this
  onAttendanceNoticeChanged = data => {
    emitter.emit(BUS_EVENTS.ATTENDANCE_NOTICE_CHANGED, data);
  };

  // eslint-disable-next-line class-methods-use-this
  onGoogleBusinessReviewsUpdated = data => {
    emitter.emit(BUS_EVENTS.GOOGLE_BUSINESS_REVIEWS_UPDATED, data);
  };

  // A case the AI opened (or someone took/resolved) for Atendimento.
  // eslint-disable-next-line class-methods-use-this
  onCrmSupportCaseUpdated = data => {
    emitter.emit(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, data);
  };

  // The AI spending got close to the monthly limit, or the limit ended.
  // eslint-disable-next-line class-methods-use-this
  onCrmAiBudgetAlertUpdated = data => {
    emitter.emit(BUS_EVENTS.CRM_AI_BUDGET_ALERT_UPDATED, data);
  };

  // Conversation PDF export (background job): tells the agent who asked for it
  // that the file is ready or failed, and refreshes an open history dialog.
  // eslint-disable-next-line class-methods-use-this
  onConversationExportUpdated = data => {
    emitter.emit(BUS_EVENTS.CONVERSATION_EXPORT_UPDATED, data);
    const message = {
      completed: 'CONVERSATION_EXPORTS.TOAST.READY',
      failed: 'CONVERSATION_EXPORTS.TOAST.FAILED',
    }[data.status];
    if (!message) return;
    emitter.emit(BUS_EVENTS.SHOW_TOAST, {
      message,
      action: { usei18n: true, duration: 8000 },
    });
  };

  // Received WhatsApp Cloud API calls: the call widget rings and follows the call.
  // eslint-disable-next-line class-methods-use-this
  onWhatsappVoiceCallRinging = data => {
    emitter.emit(WHATSAPP_VOICE_CALL_EVENTS.RINGING, data);
  };

  // eslint-disable-next-line class-methods-use-this
  onWhatsappVoiceCallUpdated = data => {
    emitter.emit(WHATSAPP_VOICE_CALL_EVENTS.UPDATED, data);
  };

  // "Ligação (Twilio)" calls: the call widget rings and follows the call.
  // eslint-disable-next-line class-methods-use-this
  onTwilioVoiceCallRinging = data => {
    emitter.emit(TWILIO_VOICE_CALL_EVENTS.RINGING, data);
  };

  // eslint-disable-next-line class-methods-use-this
  onTwilioVoiceCallUpdated = data => {
    emitter.emit(TWILIO_VOICE_CALL_EVENTS.UPDATED, data);
  };

  // eslint-disable-next-line class-methods-use-this
  onDisconnected = () => {
    emitter.emit(BUS_EVENTS.WEBSOCKET_DISCONNECT);
  };

  isAValidEvent = data => {
    return this.app.$store.getters.getCurrentAccountId === data.account_id;
  };

  onMessageUpdated = data => {
    this.app.$store.dispatch('updateMessage', data);
    // A delivery status change (e.g. a failed email) shows in the mailbox.
    this.notifyWebmail(data);
  };

  onPresenceUpdate = data => {
    if (isImpersonating.value) return;
    this.app.$store.dispatch('contacts/updatePresence', data.contacts);
    this.app.$store.dispatch('agents/updatePresence', data.users);
    this.app.$store.dispatch('setCurrentUserAvailability', data.users);
    this.app.$store.dispatch(
      'setCurrentUserWorkPreferences',
      data.work_preferences
    );
  };

  onConversationContactChange = payload => {
    const { meta = {}, id: conversationId } = payload;
    const { sender } = meta || {};
    if (conversationId) {
      this.app.$store.dispatch('updateConversationContact', {
        conversationId,
        ...sender,
      });
    }
  };

  onAssigneeChanged = payload => {
    const { id } = payload;
    if (id) {
      this.app.$store.dispatch('updateConversation', payload);
    }
    this.fetchConversationStats();
  };

  onConversationCreated = data => {
    // Email conversations live in the Webmail, not in the conversation lists.
    if (this.isEmailInboxEvent(data)) {
      this.notifyWebmail(data);
      return;
    }
    // Phone calls live in "Ligações".
    if (this.inboxChannelOf(data) === INBOX_TYPES.TWILIO_VOICE) return;
    this.app.$store.dispatch('addConversation', data);
    this.fetchConversationStats();
  };

  // The server sends new email conversations under their own event so they
  // never reach the conversation lists; only the Webmail refreshes.
  onWebmailConversationCreated = data => {
    this.notifyWebmail(data);
  };

  inboxChannelOf = data => {
    const getInbox = this.app.$store.getters['inboxes/getInbox'];
    return getInbox?.(data?.inbox_id)?.channel_type;
  };

  isEmailInboxEvent = data => this.inboxChannelOf(data) === INBOX_TYPES.EMAIL;

  // The Webmail mailbox has its own lists, so it only needs to know that
  // something changed in an email inbox and refreshes itself.
  notifyWebmail = data => {
    if (!this.isEmailInboxEvent(data)) return;

    emitter.emit(BUS_EVENTS.WEBMAIL_UPDATED, data);
  };

  onConversationBotHandoff = data => {
    // A pending one that now waits for a person keeps its status, so nothing
    // else tells the store.
    if (data.needs_person) this.onConversationUpdated(data);

    // Trust the handoff event, not its request's performer: a bot handoff can
    // run inside an agent-authenticated API request.
    const key = `${data.account_id}:${data.id}`;
    if (this.pendingHandoffAlerts.has(key)) return;

    // One fixed window lets the normal store absorb assignment/status updates,
    // even assignments delivered before the handoff. Duplicates do not extend it.
    // Late assignments intentionally do not resurrect alerts after this window.
    this.pendingHandoffAlerts.set(
      key,
      setTimeout(() => {
        this.pendingHandoffAlerts.delete(key);
        if (!this.isAValidEvent(data)) return;
        this.alertOnSettledHandoff(data);
      }, HANDOFF_ALERT_WINDOW_MS)
    );
  };

  alertOnSettledHandoff = handoff => {
    const stored = this.app.$store.getters.getConversationById(handoff.id);
    // Fall back to the handoff snapshot when local state is missing or older.
    const conversation =
      stored?.updated_at >= handoff.updated_at ? stored : handoff;
    // Under "Conversa nova nasce pendente" it waits for a person as pending.
    if (conversation.status !== 'open' && !conversation.needs_person) return;

    const { assignment, meta } = conversation;
    const hasAssignmentChange =
      assignment?.updated_at > handoff.updated_at ||
      meta?.assignee?.id !== handoff.meta?.assignee?.id ||
      meta?.assignee_type !== handoff.meta?.assignee_type;

    if (hasAssignmentChange) {
      // Unrelated updates (e.g. out-of-office messages) must not cancel alerts.
      // A changed owner needs a matching automatic assignment since the handoff,
      // even if a refreshed status payload exposes it before the assignment event.
      if (
        !assignment?.automatic ||
        assignment.updated_at < handoff.updated_at ||
        assignment.assignee_id !== meta?.assignee?.id ||
        assignment.assignee_type !== meta?.assignee_type
      ) {
        return;
      }
    }
    DashboardAudioNotificationHelper.onConversationBotHandoff(conversation);
  };

  disconnect() {
    this.pendingHandoffAlerts.forEach(clearTimeout);
    this.pendingHandoffAlerts.clear();
    super.disconnect();
  }

  onConversationRead = data => {
    this.app.$store.dispatch('updateConversation', data);
    this.notifyWebmail(data);
  };

  // eslint-disable-next-line class-methods-use-this
  onLogout = () => AuthAPI.logout();

  onMessageCreated = data => {
    const {
      conversation: { last_activity_at: lastActivityAt },
      conversation_id: conversationId,
    } = data;
    DashboardAudioNotificationHelper.onNewMessage(data);
    this.app.$store.dispatch('addMessage', data);
    if (
      data.message_type === 1 &&
      !data.private &&
      data.sender?.type === 'user'
    ) {
      this.applyAiActivity(conversationId, null);
    }
    this.app.$store.dispatch('updateConversationLastActivity', {
      lastActivityAt,
      conversationId,
    });
    this.notifyWebmail(data);
  };

  // eslint-disable-next-line class-methods-use-this
  onReload = () => window.location.reload();

  onStatusChange = data => {
    this.app.$store.dispatch('updateConversation', data);
    this.fetchConversationStats();
    this.notifyWebmail(data);
    emitter.emit(BUS_EVENTS.CONVERSATION_STATUS_CHANGED, data);
  };

  onConversationUpdated = data => {
    this.app.$store.dispatch('updateConversation', data);
    this.fetchConversationStats();
    this.notifyWebmail(data);
  };

  // The conversation went to someone else and the role of the person no longer opens it.
  onConversationAccessRevoked = ({ id }) => {
    const { dispatch, commit, getters } = this.app.$store;
    if (getters.getSelectedChat?.id === id) dispatch('clearSelectedState');
    commit(types.DELETE_CONVERSATION, id);
    this.fetchConversationStats();
  };

  onConversationUnreadCountChanged = () => {
    this.refreshConversationUnreadCountsWithFilteredRetry();
  };

  refreshConversationUnreadCountsWithFilteredRetry = () => {
    this.throttledFetchConversationUnreadCounts();
    this.scheduleFilteredUnreadCountsRetry();
  };

  throttledFetchConversationUnreadCounts = () => {
    const now = Date.now();
    const elapsedTime = now - this.lastUnreadCountsFetchAt;

    if (
      this.lastUnreadCountsFetchAt === null ||
      elapsedTime >= UNREAD_COUNTS_REFETCH_THROTTLE_MS
    ) {
      this.clearUnreadCountsFetchTimer();
      this.fetchConversationUnreadCounts();
      return;
    }

    if (this.unreadCountsFetchTimer) return;

    this.unreadCountsFetchTimer = setTimeout(() => {
      this.unreadCountsFetchTimer = null;
      this.fetchConversationUnreadCounts();
    }, UNREAD_COUNTS_REFETCH_THROTTLE_MS - elapsedTime);
  };

  clearUnreadCountsFetchTimer = () => {
    if (!this.unreadCountsFetchTimer) return;

    clearTimeout(this.unreadCountsFetchTimer);
    this.unreadCountsFetchTimer = null;
  };

  scheduleMentionUnreadCountsFetch = () => {
    if (!this.isFilteredUnreadCountsEnabled()) return;

    // Mention invalidation runs through the async dispatcher, and stale snapshots
    // can be served until the filtered-count backend refresh window opens.
    this.scheduleUnreadCountsFetchAfter(
      'mentionUnreadCountsFetchTimer',
      MENTION_UNREAD_COUNTS_REFETCH_DELAY_MS
    );
    this.scheduleUnreadCountsFetchAfter(
      'mentionUnreadCountsRetryTimer',
      getFilteredUnreadCountsRefreshRetryDelay(),
      { reset: true }
    );
  };

  scheduleFilteredUnreadCountsRetry = () => {
    if (!this.isFilteredUnreadCountsEnabled()) return;

    // Filtered snapshots can intentionally stay stale until the backend
    // refresh window opens.
    this.scheduleUnreadCountsFetchAfter(
      'filteredUnreadCountsRetryTimer',
      getFilteredUnreadCountsRefreshRetryDelay(),
      { reset: true }
    );
  };

  scheduleUnreadCountsFetchAfter = (
    timerName,
    delay,
    { reset = false } = {}
  ) => {
    if (this[timerName]) {
      if (!reset) return;

      clearTimeout(this[timerName]);
    }

    this[timerName] = setTimeout(() => {
      this[timerName] = null;
      this.throttledFetchConversationUnreadCounts();
    }, delay);
  };

  fetchConversationUnreadCounts = () => {
    if (!this.isConversationUnreadCountsEnabled()) return;

    this.lastUnreadCountsFetchAt = Date.now();
    this.app.$store.dispatch('conversationUnreadCounts/get');
  };

  isConversationUnreadCountsEnabled = () => {
    const accountId = this.app.$store.getters.getCurrentAccountId;
    const isFeatureEnabled =
      this.app.$store.getters['accounts/isFeatureEnabledonAccount'];

    return isFeatureEnabled?.(
      accountId,
      FEATURE_FLAGS.CONVERSATION_UNREAD_COUNTS
    );
  };

  isFilteredUnreadCountsEnabled = () => {
    const accountId = this.app.$store.getters.getCurrentAccountId;
    const isFeatureEnabled =
      this.app.$store.getters['accounts/isFeatureEnabledonAccount'];

    return (
      isFeatureEnabled?.(accountId, FEATURE_FLAGS.CONVERSATION_UNREAD_COUNTS) &&
      isFeatureEnabled?.(accountId, FEATURE_FLAGS.UNREAD_COUNT_FOR_FILTERS)
    );
  };

  onTypingOn = ({ conversation, user }) => {
    const conversationId = conversation.id;

    this.clearTimer(conversationId, user);
    this.app.$store.dispatch('conversationTypingStatus/create', {
      conversationId,
      user,
    });
    this.initTimer({ conversation, user });
  };

  onTypingOff = ({ conversation, user }) => {
    const conversationId = conversation.id;

    this.clearTimer(conversationId, user);
    this.app.$store.dispatch('conversationTypingStatus/destroy', {
      conversationId,
      user,
    });
  };

  onConversationMentioned = data => {
    this.app.$store.dispatch('addMentions', data);
    this.scheduleMentionUnreadCountsFetch();
  };

  // One timer per person typing: two people typing in the same conversation
  // must not cancel each other's timer.
  // eslint-disable-next-line class-methods-use-this
  typingTimerKey = (conversationId, user) =>
    `${conversationId}:${user?.type}:${user?.id}`;

  clearTimer = (conversationId, user) => {
    const key = this.typingTimerKey(conversationId, user);
    const timerEvent = this.CancelTyping[key];

    if (timerEvent) {
      clearTimeout(timerEvent);
      this.CancelTyping[key] = null;
    }
  };

  initTimer = ({ conversation, user }) => {
    const conversationId = conversation.id;
    // Turn off typing automatically after 30 seconds
    this.CancelTyping[this.typingTimerKey(conversationId, user)] = setTimeout(
      () => {
        this.onTypingOff({ conversation, user });
      },
      30000
    );
  };

  // eslint-disable-next-line class-methods-use-this
  fetchConversationStats = () => {
    emitter.emit('fetch_conversation_stats');
  };

  onContactDelete = data => {
    this.app.$store.dispatch(
      'contacts/deleteContactThroughConversations',
      data.id
    );
    this.fetchConversationStats();
  };

  onContactUpdate = data => {
    this.app.$store.dispatch('contacts/updateContact', data);
  };

  onNotificationCreated = data => {
    this.app.$store.dispatch('notifications/addNotification', data);
  };

  onNotificationDeleted = data => {
    this.app.$store.dispatch('notifications/deleteNotification', data);
  };

  onNotificationUpdated = data => {
    this.app.$store.dispatch('notifications/updateNotification', data);
  };

  onCopilotMessageCreated = data => {
    this.app.$store.dispatch('copilotMessages/upsert', data);
  };

  // eslint-disable-next-line class-methods-use-this
  onCaptainPlaygroundResponse = data => {
    emitter.emit(BUS_EVENTS.CAPTAIN_PLAYGROUND_RESPONSE, data);
  };

  onEnrichmentCompleted = () => {
    this.app.$store.dispatch('accounts/get', { silent: true });
  };

  onBillingUpdated = data => {
    this.app.$store.dispatch('accounts/get', {
      accountId: data.account_id,
      silent: true,
    });
  };

  onCacheInvalidate = data => {
    const keys = data.cache_keys;
    this.app.$store.dispatch('labels/revalidate', { newKey: keys.label });
    this.app.$store.dispatch('inboxes/revalidate', { newKey: keys.inbox });
    this.app.$store.dispatch('teams/revalidate', { newKey: keys.team });
    this.app.$store.dispatch('revalidateCannedResponses', {
      newKey: keys.canned_response,
    });

    if (this.isFilteredUnreadCountsEnabled()) {
      // Inbox/team/label visibility changes can change the accessible set used
      // by filtered unread counts even when no conversation row changes.
      this.refreshConversationUnreadCountsWithFilteredRetry();
    }
  };
}

export default {
  init(store, pubsubToken) {
    return new ActionCableConnector({ $store: store }, pubsubToken);
  },
};
