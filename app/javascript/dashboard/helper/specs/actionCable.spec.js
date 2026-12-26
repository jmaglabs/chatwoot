import { describe, it, beforeEach, afterEach, expect, vi } from 'vitest';
import ActionCableConnector from '../actionCable';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import types from 'dashboard/store/mutation-types';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { emitter } from 'shared/helpers/mitt';
import DashboardAudioNotificationHelper from '../AudioAlerts/DashboardAudioNotificationHelper';

vi.mock('shared/helpers/mitt', () => ({
  emitter: {
    emit: vi.fn(),
    on: vi.fn(),
  },
}));

vi.mock('dashboard/composables/useImpersonation', () => ({
  useImpersonation: () => ({
    isImpersonating: { value: false },
  }),
}));

global.chatwootConfig = {
  websocketURL: 'wss://test.chatwoot.com',
};

const mockRetryJitter = value =>
  vi.spyOn(Math, 'random').mockReturnValue(value);

describe('ActionCableConnector - Copilot Tests', () => {
  let store;
  let actionCable;
  let mockDispatch;

  beforeEach(() => {
    vi.clearAllMocks();
    mockDispatch = vi.fn();
    store = {
      $store: {
        dispatch: mockDispatch,
        getters: {
          getCurrentAccountId: 1,
          'accounts/isFeatureEnabledonAccount': vi.fn(() => true),
        },
      },
    };

    actionCable = ActionCableConnector.init(store.$store, 'test-token');
  });

  afterEach(() => {
    vi.restoreAllMocks();
    vi.clearAllTimers();
    vi.useRealTimers();
  });
  it('updates the WhatsApp window of the open conversations', () => {
    actionCable.onReceived({
      event: 'conversation.messaging_window_updated',
      data: {
        account_id: 1,
        conversation_ids: [4, 5],
        can_reply: true,
        messaging_window: { status: 'open' },
      },
    });
    expect(mockDispatch).toHaveBeenCalledWith('updateMessagingWindow', {
      conversationIds: [4, 5],
      canReply: true,
      messagingWindow: { status: 'open' },
    });
  });

  describe('when a reaction changes', () => {
    const receive = failure => {
      store.$store.getters.getCurrentUser = { id: 7 };
      actionCable.onReceived({
        event: 'message.reaction_updated',
        data: {
          account_id: 1,
          conversation_id: 4,
          message_id: 9,
          reactions: [{ side: 'customer', emoji: '❤️', user: null }],
          ...(failure && { failure }),
        },
      });
    };
    const toast = expect.objectContaining({ message: 'Motivo de teste' });

    it('updates only the reactions of the message', () => {
      receive();
      expect(mockDispatch).toHaveBeenCalledTimes(1);
      expect(mockDispatch).toHaveBeenCalledWith('updateMessageReactions', {
        conversationId: 4,
        messageId: 9,
        reactions: [{ side: 'customer', emoji: '❤️', user: null }],
      });
      expect(emitter.emit).not.toHaveBeenCalled();
    });

    it('tells whoever reacted, and only them, that the channel refused it', () => {
      receive({ user_id: 8, text: 'Motivo de teste' });
      expect(emitter.emit).not.toHaveBeenCalled();
      receive({ user_id: 7, text: 'Motivo de teste' });
      expect(emitter.emit).toHaveBeenCalledWith('newToastMessage', toast);
    });
  });

  describe('when the person loses access to a conversation', () => {
    const revoke = selectedId => {
      store.$store.commit = vi.fn();
      store.$store.getters.getSelectedChat = { id: selectedId };
      actionCable.fetchConversationStats = vi.fn();
      actionCable.onReceived({
        event: 'conversation.access_revoked',
        data: { account_id: 1, id: 4 },
      });
      expect(store.$store.commit).toHaveBeenCalledWith(
        types.DELETE_CONVERSATION,
        4
      );
      expect(actionCable.fetchConversationStats).toHaveBeenCalled();
    };

    it('takes it off the list and closes it when it is open', () => {
      revoke(4);
      expect(mockDispatch).toHaveBeenCalledWith('clearSelectedState');
    });

    it('leaves another open conversation alone', () => {
      revoke(5);
      expect(mockDispatch).not.toHaveBeenCalledWith('clearSelectedState');
    });
  });

  describe('copilot event handlers', () => {
    it('should register the copilot.message.created event handler', () => {
      expect(Object.keys(actionCable.events)).toContain(
        'copilot.message.created'
      );
      expect(actionCable.events['copilot.message.created']).toBe(
        actionCable.onCopilotMessageCreated
      );
    });

    it('should handle the copilot.message.created event through the ActionCable system', () => {
      const copilotData = {
        id: 2,
        content: 'This is a copilot message from ActionCable',
        conversation_id: 456,
        created_at: '2025-05-27T15:58:04-06:00',
        account_id: 1,
      };
      actionCable.onReceived({
        event: 'copilot.message.created',
        data: copilotData,
      });
      expect(mockDispatch).toHaveBeenCalledWith(
        'copilotMessages/upsert',
        copilotData
      );
    });
  });

  describe('Captain Playground event handlers', () => {
    it('registers the captain.playground.response event handler', () => {
      expect(actionCable.events['captain.playground.response']).toBe(
        actionCable.onCaptainPlaygroundResponse
      );
    });

    it('emits the Playground response on the dashboard event bus', () => {
      const playgroundData = {
        account_id: 1,
        request_id: 'playground-request-1',
        response: 'Hello from Captain',
      };

      actionCable.onReceived({
        event: 'captain.playground.response',
        data: playgroundData,
      });

      expect(emitter.emit).toHaveBeenCalledWith(
        BUS_EVENTS.CAPTAIN_PLAYGROUND_RESPONSE,
        playgroundData
      );
    });
  });

  describe('monitor.updated', () => {
    it('forwards updates for the active account', () => {
      const data = { account_id: 1, monitor_id: 2, data_revision: 3 };

      actionCable.onReceived({ event: 'monitor.updated', data });

      expect(emitter.emit).toHaveBeenCalledWith(
        BUS_EVENTS.MONITOR_UPDATED,
        data
      );
    });

    it('ignores updates from another account', () => {
      actionCable.onReceived({
        event: 'monitor.updated',
        data: { account_id: 2, monitor_id: 2 },
      });

      expect(emitter.emit).not.toHaveBeenCalledWith(
        BUS_EVENTS.MONITOR_UPDATED,
        expect.anything()
      );
    });
  });

  describe('crm funnel task events', () => {
    it.each([
      ['crm.task_created', BUS_EVENTS.CRM_TASK_CREATED],
      ['crm.task_updated', BUS_EVENTS.CRM_TASK_UPDATED],
      ['crm.task_deleted', BUS_EVENTS.CRM_TASK_DELETED],
    ])('passes %s on to the funnel board', (event, busEvent) => {
      const data = { account_id: 1, funnel_id: 3, task: { id: 9 } };

      actionCable.onReceived({ event, data });

      expect(emitter.emit).toHaveBeenCalledWith(busEvent, data);
    });

    it('ignores task events of another account', () => {
      actionCable.onReceived({
        event: 'crm.task_updated',
        data: { account_id: 2, funnel_id: 3, task: { id: 9 } },
      });

      expect(emitter.emit).not.toHaveBeenCalledWith(
        BUS_EVENTS.CRM_TASK_UPDATED,
        expect.anything()
      );
    });
  });

  describe('conversation_export.updated', () => {
    it('refreshes the history and tells the agent the PDF is ready', () => {
      const data = { account_id: 1, id: 5, status: 'completed' };

      actionCable.onReceived({ event: 'conversation_export.updated', data });

      expect(emitter.emit).toHaveBeenCalledWith(
        BUS_EVENTS.CONVERSATION_EXPORT_UPDATED,
        data
      );
      expect(emitter.emit).toHaveBeenCalledWith(BUS_EVENTS.SHOW_TOAST, {
        message: 'CONVERSATION_EXPORTS.TOAST.READY',
        action: { usei18n: true, duration: 8000 },
      });
    });

    it('warns the agent when the PDF failed', () => {
      actionCable.onReceived({
        event: 'conversation_export.updated',
        data: { account_id: 1, id: 5, status: 'failed' },
      });

      expect(emitter.emit).toHaveBeenCalledWith(BUS_EVENTS.SHOW_TOAST, {
        message: 'CONVERSATION_EXPORTS.TOAST.FAILED',
        action: { usei18n: true, duration: 8000 },
      });
    });

    it('ignores exports of another account', () => {
      actionCable.onReceived({
        event: 'conversation_export.updated',
        data: { account_id: 2, id: 5, status: 'completed' },
      });

      expect(emitter.emit).not.toHaveBeenCalled();
    });
  });

  describe('article.bulk_action_completed', () => {
    it('tells the article list that the background work is done', () => {
      actionCable.onReceived({
        event: 'article.bulk_action_completed',
        data: { account_id: 1 },
      });

      expect(emitter.emit).toHaveBeenCalledWith(
        BUS_EVENTS.ARTICLE_BULK_ACTION_COMPLETED
      );
    });
  });

  describe('webmail updates', () => {
    const inboxes = {
      3: { id: 3, channel_type: 'Channel::Email' },
      4: { id: 4, channel_type: 'Channel::WebWidget' },
      5: { id: 5, channel_type: 'Channel::TwilioVoice' },
    };

    beforeEach(() => {
      store.$store.getters['inboxes/getInbox'] = id => inboxes[id] || {};
    });

    it.each([
      'conversation.created',
      'conversation.status_changed',
      'conversation.read',
      'conversation.updated',
    ])('tells the mailbox about %s in email inboxes', event => {
      const data = { account_id: 1, id: 10, inbox_id: 3 };

      actionCable.onReceived({ event, data });

      expect(emitter.emit).toHaveBeenCalledWith(
        BUS_EVENTS.WEBMAIL_UPDATED,
        data
      );
    });

    it('tells the mailbox about new messages in email inboxes', () => {
      vi.spyOn(
        DashboardAudioNotificationHelper,
        'onNewMessage'
      ).mockReturnValue(undefined);
      const data = {
        account_id: 1,
        inbox_id: 3,
        conversation_id: 10,
        conversation: { last_activity_at: 1 },
      };

      actionCable.onMessageCreated(data);

      expect(emitter.emit).toHaveBeenCalledWith(
        BUS_EVENTS.WEBMAIL_UPDATED,
        data
      );
    });

    it('tells the mailbox about message status changes in email inboxes', () => {
      const data = {
        account_id: 1,
        id: 7,
        inbox_id: 3,
        conversation_id: 10,
        status: 'failed',
      };

      actionCable.onReceived({ event: 'message.updated', data });

      expect(emitter.emit).toHaveBeenCalledWith(
        BUS_EVENTS.WEBMAIL_UPDATED,
        data
      );
    });

    it('keeps new email conversations out of the conversation lists', () => {
      const data = { account_id: 1, id: 10, inbox_id: 3 };

      actionCable.onReceived({ event: 'webmail.conversation_created', data });
      actionCable.onReceived({ event: 'conversation.created', data });

      expect(mockDispatch).not.toHaveBeenCalledWith('addConversation', data);
      expect(emitter.emit).toHaveBeenCalledTimes(2);
      expect(emitter.emit).toHaveBeenCalledWith(
        BUS_EVENTS.WEBMAIL_UPDATED,
        data
      );
    });

    it('keeps new phone calls out of the conversation lists', () => {
      const data = { account_id: 1, id: 12, inbox_id: 5 };

      actionCable.onReceived({ event: 'conversation.created', data });

      expect(mockDispatch).not.toHaveBeenCalledWith('addConversation', data);
      expect(emitter.emit).not.toHaveBeenCalledWith(
        BUS_EVENTS.WEBMAIL_UPDATED,
        data
      );
    });

    it('adds new channel conversations to the conversation lists', () => {
      const data = { account_id: 1, id: 11, inbox_id: 4 };

      actionCable.onReceived({ event: 'conversation.created', data });

      expect(mockDispatch).toHaveBeenCalledWith('addConversation', data);
    });

    it('ignores events from other channels', () => {
      actionCable.onReceived({
        event: 'conversation.read',
        data: { account_id: 1, id: 11, inbox_id: 4 },
      });

      expect(emitter.emit).not.toHaveBeenCalledWith(
        BUS_EVENTS.WEBMAIL_UPDATED,
        expect.anything()
      );
    });

    it('ignores events when inboxes are not loaded', () => {
      delete store.$store.getters['inboxes/getInbox'];

      actionCable.onReceived({
        event: 'conversation.read',
        data: { account_id: 1, id: 11, inbox_id: 3 },
      });

      expect(emitter.emit).not.toHaveBeenCalledWith(
        BUS_EVENTS.WEBMAIL_UPDATED,
        expect.anything()
      );
    });
  });

  describe('presence.update', () => {
    it('updates the work preferences of the current user', () => {
      const workPreferences = {
        accepts_conversations: true,
        accepts_calls: false,
      };

      actionCable.onReceived({
        event: 'presence.update',
        data: {
          account_id: 1,
          users: { 1: 'online' },
          contacts: {},
          work_preferences: workPreferences,
        },
      });

      expect(mockDispatch).toHaveBeenCalledWith(
        'setCurrentUserWorkPreferences',
        workPreferences
      );
    });
  });

  describe('conversation unread count event handlers', () => {
    it('should register the conversation.unread_count_changed event handler', () => {
      expect(Object.keys(actionCable.events)).toContain(
        'conversation.unread_count_changed'
      );
      expect(actionCable.events['conversation.unread_count_changed']).toBe(
        actionCable.onConversationUnreadCountChanged
      );
    });

    it('should refetch unread counts when unread count changes', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));
      mockRetryJitter(0.5);

      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });

      expect(mockDispatch).toHaveBeenCalledWith('conversationUnreadCounts/get');

      vi.advanceTimersByTime(37499);
      expect(mockDispatch).toHaveBeenCalledTimes(1);

      vi.advanceTimersByTime(1);
      expect(mockDispatch).toHaveBeenCalledTimes(2);
      expect(mockDispatch).toHaveBeenLastCalledWith(
        'conversationUnreadCounts/get'
      );
    });

    it('does not retry unread count changes when filtered counts are disabled', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));
      store.$store.getters[
        'accounts/isFeatureEnabledonAccount'
      ].mockImplementation(
        (_, featureFlag) =>
          featureFlag === FEATURE_FLAGS.CONVERSATION_UNREAD_COUNTS
      );

      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });

      expect(mockDispatch).toHaveBeenCalledTimes(1);

      vi.advanceTimersByTime(45000);
      expect(mockDispatch).toHaveBeenCalledTimes(1);
    });

    it('delays unread count refetch when a conversation is mentioned', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));

      const conversation = { id: 1, account_id: 1 };

      actionCable.onReceived({
        event: 'conversation.mentioned',
        data: conversation,
      });

      expect(mockDispatch).toHaveBeenCalledWith('addMentions', conversation);
      expect(mockDispatch).not.toHaveBeenCalledWith(
        'conversationUnreadCounts/get'
      );

      vi.advanceTimersByTime(4999);
      expect(mockDispatch).not.toHaveBeenCalledWith(
        'conversationUnreadCounts/get'
      );

      vi.advanceTimersByTime(1);
      expect(mockDispatch).toHaveBeenCalledWith('conversationUnreadCounts/get');
    });

    it('does not schedule mention unread count fetches when filtered counts are disabled', () => {
      vi.useFakeTimers();
      store.$store.getters[
        'accounts/isFeatureEnabledonAccount'
      ].mockImplementation(
        (_, featureFlag) =>
          featureFlag === FEATURE_FLAGS.CONVERSATION_UNREAD_COUNTS
      );

      const conversation = { id: 1, account_id: 1 };

      actionCable.onReceived({
        event: 'conversation.mentioned',
        data: conversation,
      });

      expect(mockDispatch).toHaveBeenCalledWith('addMentions', conversation);

      vi.advanceTimersByTime(45000);
      expect(mockDispatch).not.toHaveBeenCalledWith(
        'conversationUnreadCounts/get'
      );
    });

    it('retries mentioned unread counts after the backend refresh window', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));
      mockRetryJitter(0.5);

      actionCable.onReceived({
        event: 'conversation.mentioned',
        data: { id: 1, account_id: 1 },
      });

      const unreadCountFetches = () =>
        mockDispatch.mock.calls.filter(
          ([action]) => action === 'conversationUnreadCounts/get'
        );

      vi.advanceTimersByTime(5000);
      expect(unreadCountFetches()).toHaveLength(1);

      vi.advanceTimersByTime(32499);
      expect(unreadCountFetches()).toHaveLength(1);

      vi.advanceTimersByTime(1);
      expect(unreadCountFetches()).toHaveLength(2);
    });

    it('reschedules mentioned unread count retries for later invalidations', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));
      mockRetryJitter(0);

      const unreadCountFetches = () =>
        mockDispatch.mock.calls.filter(
          ([action]) => action === 'conversationUnreadCounts/get'
        );

      actionCable.onReceived({
        event: 'conversation.mentioned',
        data: { id: 1, account_id: 1 },
      });

      vi.advanceTimersByTime(5000);
      expect(unreadCountFetches()).toHaveLength(1);

      vi.advanceTimersByTime(10000);
      actionCable.onReceived({
        event: 'conversation.mentioned',
        data: { id: 1, account_id: 1 },
      });

      vi.advanceTimersByTime(5000);
      expect(unreadCountFetches()).toHaveLength(2);

      vi.advanceTimersByTime(10000);
      expect(unreadCountFetches()).toHaveLength(2);

      vi.advanceTimersByTime(15000);
      expect(unreadCountFetches()).toHaveLength(3);
    });

    it('refetches filtered unread counts after account cache invalidation', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));
      mockRetryJitter(0.5);

      const cacheKeys = {
        label: 'label-key',
        inbox: 'inbox-key',
        team: 'team-key',
      };
      const unreadCountFetches = () =>
        mockDispatch.mock.calls.filter(
          ([action]) => action === 'conversationUnreadCounts/get'
        );

      actionCable.onReceived({
        event: 'account.cache_invalidated',
        data: { account_id: 1, cache_keys: cacheKeys },
      });

      expect(mockDispatch).toHaveBeenCalledWith('labels/revalidate', {
        newKey: cacheKeys.label,
      });
      expect(mockDispatch).toHaveBeenCalledWith('inboxes/revalidate', {
        newKey: cacheKeys.inbox,
      });
      expect(mockDispatch).toHaveBeenCalledWith('teams/revalidate', {
        newKey: cacheKeys.team,
      });
      expect(unreadCountFetches()).toHaveLength(1);

      vi.advanceTimersByTime(37499);
      expect(unreadCountFetches()).toHaveLength(1);

      vi.advanceTimersByTime(1);
      expect(unreadCountFetches()).toHaveLength(2);
    });

    it('does not refetch unread counts after cache invalidation when filtered counts are disabled', () => {
      vi.useFakeTimers();
      store.$store.getters[
        'accounts/isFeatureEnabledonAccount'
      ].mockImplementation(
        (_, featureFlag) =>
          featureFlag === FEATURE_FLAGS.CONVERSATION_UNREAD_COUNTS
      );

      actionCable.onReceived({
        event: 'account.cache_invalidated',
        data: {
          account_id: 1,
          cache_keys: {
            label: 'label-key',
            inbox: 'inbox-key',
            team: 'team-key',
          },
        },
      });

      expect(mockDispatch).not.toHaveBeenCalledWith(
        'conversationUnreadCounts/get'
      );

      vi.advanceTimersByTime(45000);
      expect(mockDispatch).not.toHaveBeenCalledWith(
        'conversationUnreadCounts/get'
      );
    });

    it('does not refetch unread counts when unread count feature is disabled', () => {
      store.$store.getters[
        'accounts/isFeatureEnabledonAccount'
      ].mockReturnValue(false);

      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });

      expect(mockDispatch).not.toHaveBeenCalledWith(
        'conversationUnreadCounts/get'
      );
    });

    it('should throttle unread count refetches for repeated events', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));

      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });
      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });
      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });

      expect(mockDispatch).toHaveBeenCalledTimes(1);

      vi.advanceTimersByTime(4999);
      expect(mockDispatch).toHaveBeenCalledTimes(1);

      vi.advanceTimersByTime(1);
      expect(mockDispatch).toHaveBeenCalledTimes(2);
      expect(mockDispatch).toHaveBeenLastCalledWith(
        'conversationUnreadCounts/get'
      );
    });

    it('clears pending unread count refetch before immediate refetch', () => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date('2026-01-01T00:00:00Z'));

      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });

      vi.advanceTimersByTime(1000);
      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });

      vi.setSystemTime(new Date('2026-01-01T00:00:06Z'));
      actionCable.onReceived({
        event: 'conversation.unread_count_changed',
        data: { account_id: 1 },
      });

      expect(mockDispatch).toHaveBeenCalledTimes(2);

      vi.advanceTimersByTime(4000);
      expect(mockDispatch).toHaveBeenCalledTimes(2);
    });
  });

  describe('live status of a conversation', () => {
    const NOW = 1766188800;

    beforeEach(() => {
      vi.useFakeTimers();
      vi.setSystemTime(new Date(NOW * 1000));
      actionCable.subscription = { perform: vi.fn() };
    });

    it('listens for the open conversation on the bus', () => {
      expect(emitter.on).toHaveBeenCalledWith(
        BUS_EVENTS.CONVERSATION_VIEWING,
        expect.any(Function)
      );
    });

    it('tells the backend which conversation is open, then keeps a beat', () => {
      actionCable.onViewingChanged({ conversationId: 4 });
      expect(actionCable.subscription.perform).toHaveBeenCalledWith('viewing', {
        conversation_id: 4,
        initial: true,
      });

      vi.advanceTimersByTime(20000);
      expect(actionCable.subscription.perform).toHaveBeenLastCalledWith(
        'viewing',
        { conversation_id: 4, initial: false }
      );

      actionCable.onViewingChanged({ conversationId: null });
      expect(actionCable.subscription.perform).toHaveBeenLastCalledWith(
        'viewing',
        { conversation_id: null, initial: true }
      );
      const calls = actionCable.subscription.perform.mock.calls.length;
      vi.advanceTimersByTime(60000);
      expect(actionCable.subscription.perform).toHaveBeenCalledTimes(calls);
    });

    it('sends the open conversation again after reconnecting', () => {
      actionCable.onViewingChanged({ conversationId: 4 });
      actionCable.subscription.perform.mockClear();
      actionCable.onReconnect();
      expect(actionCable.subscription.perform).toHaveBeenCalledWith('viewing', {
        conversation_id: 4,
        initial: true,
      });
    });

    it('stores the viewers and the AI activity they come with', () => {
      const activity = { state: 'typing', expires_at: NOW + 30 };
      actionCable.onReceived({
        event: 'conversation.viewers',
        data: {
          account_id: 1,
          conversation_id: 4,
          viewers: [{ id: 8, name: 'Ana' }],
          ai_activity: activity,
        },
      });
      expect(mockDispatch).toHaveBeenCalledWith(
        'conversationLiveStatus/setViewers',
        { conversationId: 4, viewers: [{ id: 8, name: 'Ana' }] }
      );
      expect(mockDispatch).toHaveBeenCalledWith(
        'conversationLiveStatus/setAiActivity',
        { conversationId: 4, activity }
      );
    });

    it('drops the AI activity at expires_at even without an "off"', () => {
      actionCable.onReceived({
        event: 'conversation.ai_activity',
        data: {
          account_id: 1,
          conversation_id: 4,
          activity: { state: 'reading', expires_at: NOW + 60 },
        },
      });
      mockDispatch.mockClear();

      vi.advanceTimersByTime(59000);
      expect(mockDispatch).not.toHaveBeenCalled();
      vi.advanceTimersByTime(1000);
      expect(mockDispatch).toHaveBeenCalledWith(
        'conversationLiveStatus/setAiActivity',
        { conversationId: 4, activity: null }
      );
    });

    it('clears the AI activity when a person replies to the customer', () => {
      vi.spyOn(
        DashboardAudioNotificationHelper,
        'onNewMessage'
      ).mockReturnValue(undefined);
      actionCable.onMessageCreated({
        account_id: 1,
        conversation_id: 4,
        message_type: 1,
        private: false,
        sender: { id: 8, type: 'user' },
        conversation: { last_activity_at: NOW },
      });
      expect(mockDispatch).toHaveBeenCalledWith(
        'conversationLiveStatus/setAiActivity',
        { conversationId: 4, activity: null }
      );
    });

    it('keeps one typing timer per person', () => {
      const conversation = { id: 4 };
      const ana = { id: 8, type: 'user', name: 'Ana' };
      const bruno = { id: 9, type: 'user', name: 'Bruno' };
      actionCable.onTypingOn({ conversation, user: ana });
      vi.advanceTimersByTime(20000);
      actionCable.onTypingOn({ conversation, user: bruno });
      mockDispatch.mockClear();

      vi.advanceTimersByTime(10000);
      expect(mockDispatch).toHaveBeenCalledWith(
        'conversationTypingStatus/destroy',
        { conversationId: 4, user: ana }
      );
      expect(mockDispatch).not.toHaveBeenCalledWith(
        'conversationTypingStatus/destroy',
        { conversationId: 4, user: bruno }
      );
    });
  });

  describe('when the AI passes a conversation to people', () => {
    const handoffOf = extra => ({
      account_id: 1,
      id: 42,
      status: 'pending',
      updated_at: 10,
      ...extra,
    });
    let ring;

    beforeEach(() => {
      vi.useFakeTimers();
      store.$store.getters.getConversationById = () => undefined;
      ring = vi
        .spyOn(DashboardAudioNotificationHelper, 'onConversationBotHandoff')
        .mockImplementation(() => {});
    });

    it('updates and announces a pending one that waits for a person', () => {
      const data = handoffOf({ needs_person: true });
      actionCable.onReceived({ event: 'conversation.bot_handoff', data });
      vi.runOnlyPendingTimers();

      expect(mockDispatch).toHaveBeenCalledWith('updateConversation', data);
      expect(ring).toHaveBeenCalledWith(data);
    });

    it('stays quiet about a pending one the AI or a bot still answers', () => {
      const data = handoffOf({ needs_person: false });
      actionCable.onReceived({ event: 'conversation.bot_handoff', data });
      vi.runOnlyPendingTimers();

      expect(mockDispatch).not.toHaveBeenCalledWith('updateConversation', data);
      expect(ring).not.toHaveBeenCalled();
    });
  });

  it('tells the screens that a conversation changed status', () => {
    const data = { account_id: 1, id: 42, status: 'resolved' };
    actionCable.onReceived({ event: 'conversation.status_changed', data });

    expect(emitter.emit).toHaveBeenCalledWith(
      BUS_EVENTS.CONVERSATION_STATUS_CHANGED,
      data
    );
  });

  it('tells the open conversation that a waiting macro changed', () => {
    const data = { account_id: 1, conversation_id: 42 };
    actionCable.onReceived({ event: 'macro_run.updated', data });

    expect(emitter.emit).toHaveBeenCalledWith(
      BUS_EVENTS.MACRO_RUN_UPDATED,
      data
    );
  });
});
