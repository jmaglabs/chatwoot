import { shallowRef } from 'vue';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { isAIAssigneeType } from 'dashboard/helper/agentHelper';
import { isWaitingToBeTaken } from 'dashboard/helper/pendingRule';
import {
  canChangeStatusOf,
  canManageAttendance,
  hasNobodyAnswering,
  isGuestOf,
  isReplyRuleOn,
  isResponsibleFor,
  personAssigneeOf,
  replyLockOf,
} from 'dashboard/helper/replyRule';
import ConversationApi from 'dashboard/api/inbox/conversation';

// The windows about who answers a conversation ("Só o atribuído responde"): take
// it, transfer it, invite somebody, leave it. AttendanceWindows (Dashboard.vue)
// shows the one asked for here, so the panel, the lists, the shortcuts and the
// Atendimento page ask the same way. With the rule off nothing is asked.
export const requestedWindow = shallowRef(null);

export const attendanceErrorText = (error, fallback) =>
  error?.response?.data?.error || fallback;

export function useAttendanceWindows() {
  const store = useStore();
  const { t } = useI18n();
  const { isAdmin } = useAdmin();
  const currentUser = useMapGetter('getCurrentUser');
  const accountId = useMapGetter('getCurrentAccountId');
  const getAccount = useMapGetter('accounts/getAccount');

  const settingsNow = () => getAccount.value(accountId.value)?.settings;
  const isRuleOn = () => isReplyRuleOn(settingsNow());
  const partOf = chat => ({
    settings: settingsNow(),
    chat,
    userId: currentUser.value?.id,
    isAdmin: isAdmin.value,
  });

  const show = request => {
    requestedWindow.value = request;
  };
  const confirmWith = request => show({ kind: 'confirm', ...request });

  // What the server answers with; a conversation out of the list stays out.
  const showChanged = conversation => {
    if (store.getters.getConversationById?.(conversation?.id)) {
      store.dispatch('updateConversation', conversation);
    }
  };

  // opens: a pending conversation of a bot opens too, whatever the settings.
  const takeConversation = async (chat, { opens = false, message } = {}) => {
    const conversationId = chat.id;
    const opensIt = opens || isWaitingToBeTaken(chat, settingsNow());
    const { data } = await ConversationApi.assignAgent({
      conversationId,
      agentId: currentUser.value.id,
      assigneeType: 'User',
    });
    await store.dispatch('setCurrentChatAssignee', {
      conversationId,
      assignee: data,
      assigneeType: 'User',
    });
    if (opensIt) {
      store.commit('CHANGE_CONVERSATION_STATUS', {
        conversationId,
        status: 'open',
        snoozedUntil: null,
      });
    }
    useAlert(message || t('CONVERSATION.REPLY_RULE.TAKEN'));
  };

  // Someone else has it: says who may transfer it or invite.
  const explain = (chat, { status = false } = {}) => {
    const name = personAssigneeOf(chat)?.name || '';
    const key = isGuestOf(chat, currentUser.value?.id) ? 'GUEST' : 'OUTSIDER';
    confirmWith({
      title: t('CONVERSATION_ATTENDANCE.EXPLAIN.TITLE', { name }),
      description: status
        ? t('CONVERSATION_ATTENDANCE.EXPLAIN.STATUS', { name })
        : // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
          t(`CONVERSATION_ATTENDANCE.EXPLAIN.${key}`, { name }),
      cancelLabel: t('CONVERSATION_ATTENDANCE.OK'),
    });
  };

  // Takes it for this person, after a window that says what taking means.
  // take: what takes it, when it is not the assignment of the conversation.
  const askToTake = async (chat, options = {}) => {
    const run = options.take || (() => takeConversation(chat, options));
    const failed = options.failed || t('CONVERSATION.REPLY_RULE.TAKE_FAILED');
    if (!isRuleOn()) {
      try {
        await run();
      } catch (error) {
        useAlert(attendanceErrorText(error, failed));
      }
      return;
    }

    const holder = hasNobodyAnswering(chat, settingsNow())
      ? null
      : personAssigneeOf(chat);
    if (holder && !isAdmin.value && !replyLockOf(partOf(chat))?.canTake) {
      explain(chat);
      return;
    }
    const name = holder?.name;
    confirmWith({
      title: t('CONVERSATION_ATTENDANCE.TAKE.TITLE', { id: chat.id }),
      description: holder
        ? t('CONVERSATION_ATTENDANCE.TAKE.FROM', { name })
        : t('CONVERSATION_ATTENDANCE.TAKE.DESCRIPTION'),
      points: [
        t('CONVERSATION_ATTENDANCE.TAKE.STAYS'),
        holder
          ? t('CONVERSATION_ATTENDANCE.TAKE.COLLEAGUE_STAYS', { name })
          : t('CONVERSATION_ATTENDANCE.TAKE.OTHERS'),
      ],
      confirmLabel: t('CONVERSATION_ATTENDANCE.TAKE.CONFIRM'),
      failed,
      run,
    });
  };

  // target: { assigneeId } or { teamId }, already chosen when it opens.
  const openTransfer = (chat, { target } = {}) =>
    show({ kind: 'transfer', chat, target });
  const openInvite = chat => show({ kind: 'invite', chat });
  // Shows again an invitation left for later.
  const openNotices = () => show({ kind: 'notices' });

  const askToLeave = chat => {
    const name = personAssigneeOf(chat)?.name || '';
    confirmWith({
      title: t('CONVERSATION_ATTENDANCE.LEAVE.TITLE', { id: chat.id }),
      description: t('CONVERSATION_ATTENDANCE.LEAVE.DESCRIPTION', { name }),
      confirmLabel: t('CONVERSATION_ATTENDANCE.LEAVE.CONFIRM'),
      isAlert: true,
      run: async () => {
        const { data } = await ConversationApi.leaveAttendance({
          conversationId: chat.id,
        });
        showChanged(data);
        useAlert(t('CONVERSATION_ATTENDANCE.LEAVE.DONE'));
      },
    });
  };

  // person: a guest, or somebody whose invitation is still open (isInvited).
  const askToRemove = (chat, person, { isInvited = false } = {}) => {
    const key = isInvited ? 'CANCEL_INVITE' : 'REMOVE';
    /* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
    const text = name =>
      t(`CONVERSATION_ATTENDANCE.${key}.${name}`, { name: person.name });
    /* eslint-enable @intlify/vue-i18n/no-dynamic-keys */
    confirmWith({
      title: text('TITLE'),
      description: text('DESCRIPTION'),
      confirmLabel: text('CONFIRM'),
      // Not "Cancelar" under "Cancelar o convite?".
      cancelLabel: isInvited ? t('CONVERSATION_ATTENDANCE.BACK') : '',
      isAlert: true,
      run: async () => {
        const { data } = await ConversationApi.removeFromAttendance({
          conversationId: chat.id,
          userId: person.id,
        });
        showChanged(data);
        useAlert(text('DONE'));
      },
    });
  };

  // Somebody chosen in a menu (id 0: nobody). assign: the direct assignment,
  // while nobody answers for the conversation.
  const passToAgent = (chat, agent, assign) => {
    if (!chat || !isRuleOn()) return assign();

    const isBot = isAIAssigneeType(agent?.assignee_type);
    if (agent?.id && !isBot && agent.id === currentUser.value?.id) {
      return isResponsibleFor(chat, agent.id) &&
        !isWaitingToBeTaken(chat, settingsNow())
        ? null
        : askToTake(chat);
    }
    if (hasNobodyAnswering(chat, settingsNow())) return assign();
    if (!canManageAttendance(partOf(chat))) return explain(chat);
    if (agent?.id && !isBot) {
      return openTransfer(chat, { target: { assigneeId: agent.id } });
    }
    // Leaving it with nobody, or with a bot, is for administrators only.
    if (!isAdmin.value) return openTransfer(chat);

    const name = personAssigneeOf(chat).name;
    return confirmWith({
      title: t('CONVERSATION_ATTENDANCE.RELEASE.TITLE', { id: chat.id }),
      description: isBot
        ? t('CONVERSATION_ATTENDANCE.RELEASE.TO_BOT', { name, bot: agent.name })
        : t('CONVERSATION_ATTENDANCE.RELEASE.TO_NOBODY', { name }),
      confirmLabel: t('CONVERSATION_ATTENDANCE.RELEASE.CONFIRM'),
      isAlert: true,
      run: assign,
    });
  };

  // A team that has the responsible person only labels the conversation; to
  // another one it is a transfer (the server says so: transfer_needed).
  const passToTeam = async (chat, team, { done, failed } = {}) => {
    if (chat && !canManageAttendance(partOf(chat))) {
      explain(chat);
      return;
    }
    try {
      const { data } = await ConversationApi.assignTeam({
        conversationId: chat.id,
        teamId: team?.id || 0,
      });
      store.dispatch('setCurrentChatTeam', {
        team: data,
        conversationId: chat.id,
      });
      useAlert(done || t('CONVERSATION.CHANGE_TEAM'));
    } catch (error) {
      if (error?.response?.data?.reason === 'transfer_needed') {
        openTransfer(chat, { target: { teamId: team.id } });
        return;
      }
      useAlert(
        attendanceErrorText(error, failed || t('CONVERSATION_ATTENDANCE.ERROR'))
      );
    }
  };

  // Says why, when this person may not resolve, snooze, block or reopen it.
  const refusesStatus = (chat, status) => {
    if (canChangeStatusOf(partOf(chat), status)) return false;
    explain(chat, { status: true });
    return true;
  };

  return {
    askToTake,
    takeConversation,
    openTransfer,
    openInvite,
    openNotices,
    askToLeave,
    askToRemove,
    passToAgent,
    passToTeam,
    refusesStatus,
    explain,
    partOf,
    isRuleOn,
    showChanged,
  };
}
