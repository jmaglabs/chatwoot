<script setup>
import { computed, onBeforeUnmount, onMounted, ref, useTemplateRef } from 'vue';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import {
  attendanceErrorText,
  useAttendanceWindows,
} from 'dashboard/composables/useAttendanceWindows';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { isAIAssigneeType } from 'dashboard/helper/agentHelper';
import { invitedPeopleOf, replyLockOf } from 'dashboard/helper/replyRule';
import wootConstants from 'dashboard/constants/globals';
import NextButton from 'dashboard/components-next/button/Button.vue';
import GiveBackFlow from 'dashboard/routes/dashboard/crm/alerts/GiveBackFlow.vue';
import PendingQuestion from 'dashboard/routes/dashboard/crm/alerts/PendingQuestion.vue';
import { useAiHandoff } from 'dashboard/routes/dashboard/crm/alerts/useAiHandoff';

// "Só o atribuído responde": tells why this person cannot answer the
// customer, with the button that takes the conversation when they may
// (nobody has it, the idle time passed, or an administrator). A new
// conversation that waits as pending opens when it is taken (helper/pendingRule).
//
// While the AI waits for the team there (request of 29/12/2026) the strip shows
// its doubt instead, with "Devolver para a IA" first; "Assumir" then asks for a
// confirmation (GiveBackFlow). Without the AI there, useAttendanceWindows asks.
const store = useStore();
const { t } = useI18n();
const currentChat = useMapGetter('getSelectedChat');
const currentUser = useMapGetter('getCurrentUser');
const currentAccountId = useMapGetter('getCurrentAccountId');
const getAccount = useMapGetter('accounts/getAccount');
const { isAdmin } = useAdmin();

// The idle time passes while the conversation stays open.
const now = ref(Date.now());
let timer = null;
onMounted(() => {
  timer = setInterval(() => {
    now.value = Date.now();
  }, 30000);
});
onBeforeUnmount(() => clearInterval(timer));

const lock = computed(() =>
  replyLockOf({
    settings: getAccount.value(currentAccountId.value)?.settings,
    chat: currentChat.value,
    userId: currentUser.value?.id,
    isAdmin: isAdmin.value,
    now: now.value,
  })
);

// A pending conversation of the AI already shows "Assumir" (ReplyBoxBanner).
const isBotHandoff = computed(
  () =>
    currentChat.value?.status === wootConstants.STATUS_TYPE.PENDING &&
    isAIAssigneeType(currentChat.value?.meta?.assignee_type)
);

// Nobody answers the customer yet, so the AI may still go on. It never answers a
// WhatsApp group.
const nobodyHasIt = computed(() =>
  ['pending', 'unassigned'].includes(lock.value?.reason)
);
const {
  handoff,
  isReady,
  question,
  hasDoubt,
  canGiveBack,
  target,
  load: loadHandoff,
} = useAiHandoff(() =>
  nobodyHasIt.value && !isBotHandoff.value && !currentChat.value.group_chat
    ? currentChat.value.id
    : null
);

// It waits for the alert of the AI, so the buttons never change under the finger.
const isVisible = computed(
  () => !!lock.value && !isBotHandoff.value && isReady.value
);

// Why the AI stopped, when it left no question.
const silenceTitle = computed(() => {
  const { status, reason } = handoff.value || {};
  if (status !== 'open' || !reason || reason === 'manual') {
    return t('CONVERSATION.REPLY_RULE.AI_SILENT');
  }
  return t('CONVERSATION.REPLY_RULE.AI_PASSED', {
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    reason: t(`CRM_AI_AGENTS.REASONS.${reason.toUpperCase()}`),
  });
});

// The invitation of this person is still open: answering it comes first.
const isInvited = computed(() =>
  invitedPeopleOf(currentChat.value).some(
    person => person.id === currentUser.value?.id
  )
);

const message = computed(() => {
  const current = lock.value;
  if (!current) return '';
  if (canGiveBack.value) {
    return hasDoubt.value
      ? t('CONVERSATION.REPLY_RULE.AI_GUIDE_HINT')
      : t('CONVERSATION.REPLY_RULE.AI_GIVE_BACK_HINT');
  }
  const params = {
    name: current.assigneeName,
    minutes: current.idleMinutes,
  };
  if (current.reason === 'pending') return t('CONVERSATION.REPLY_RULE.PENDING');
  if (current.reason === 'unassigned') {
    // The AI never answers a WhatsApp group, so "only the AI answers" is wrong there.
    return currentChat.value?.group_chat
      ? t('CONVERSATION.REPLY_RULE.UNASSIGNED_GROUP')
      : t('CONVERSATION.REPLY_RULE.UNASSIGNED');
  }
  if (isInvited.value) return t('CONVERSATION_ATTENDANCE.LOCK.INVITED');
  if (current.isIdle) return t('CONVERSATION.REPLY_RULE.IDLE', params);
  if (current.canTake) return t('CONVERSATION.REPLY_RULE.ADMIN', params);
  if (current.idleMinutes) {
    return t('CONVERSATION.REPLY_RULE.ASSIGNED_WITH_IDLE', params);
  }
  return t('CONVERSATION.REPLY_RULE.ASSIGNED', params);
});

const buttonLabel = computed(() =>
  nobodyHasIt.value
    ? t('CONVERSATION.REPLY_RULE.TAKE')
    : t('CONVERSATION.REPLY_RULE.TAKE_OVER')
);

const {
  askToTake: confirmTake,
  takeConversation,
  openNotices,
} = useAttendanceWindows();
const isTaking = ref(false);
const onTake = async () => {
  isTaking.value = true;
  try {
    await takeConversation(currentChat.value);
  } catch (error) {
    useAlert(
      attendanceErrorText(error, t('CONVERSATION.REPLY_RULE.TAKE_FAILED'))
    );
  } finally {
    isTaking.value = false;
  }
};

const flow = useTemplateRef('flow');
const isGivingBack = ref(false);
const giveBack = () =>
  flow.value.giveBack(target(), { needsGuidance: hasDoubt.value });
const askToTake = async () => {
  if (!canGiveBack.value) {
    isTaking.value = true;
    await confirmTake(currentChat.value);
    isTaking.value = false;
    return;
  }
  flow.value.askToTake(target(), {
    needsGuidance: hasDoubt.value,
    untilResolved: lock.value.reason === 'pending',
  });
};
const onGivenBack = () => {
  store.dispatch('crmAlerts/fetchSummary');
  loadHandoff();
};
// Meanwhile a colleague may have taken it, or the AI gone on.
const takeAsked = () => {
  if (lock.value?.canTake) onTake();
};
</script>

<template>
  <div
    v-if="isVisible"
    role="status"
    data-testid="reply-assignment-lock"
    class="flex flex-wrap items-center gap-x-3 gap-y-2 mx-2 mb-2 px-3 py-2 rounded-lg bg-n-amber-3 text-n-amber-12 text-sm min-w-0"
  >
    <span
      v-if="!canGiveBack && !question"
      class="i-lucide-lock size-4 flex-shrink-0 text-n-amber-11"
      aria-hidden="true"
    />
    <div class="flex flex-col flex-1 min-w-[12rem] gap-1">
      <PendingQuestion v-if="question" :question="question" />
      <p
        v-else-if="canGiveBack"
        data-testid="reply-assignment-silence"
        class="mb-0 font-medium break-words"
      >
        {{ silenceTitle }}
      </p>
      <p
        data-testid="reply-assignment-message"
        class="mb-0 break-words"
        :class="{ 'text-xs': canGiveBack || question }"
      >
        {{ message }}
      </p>
    </div>
    <div
      v-if="lock.canTake || isInvited"
      data-testid="reply-assignment-actions"
      class="flex flex-wrap items-center gap-2"
    >
      <NextButton
        v-if="isInvited"
        sm
        blue
        data-testid="reply-assignment-invite"
        :label="t('CONVERSATION_ATTENDANCE.LOCK.ANSWER_INVITE')"
        @click="openNotices"
      />
      <NextButton
        v-if="canGiveBack"
        sm
        blue
        icon="i-lucide-bot"
        data-testid="reply-assignment-give-back"
        :is-loading="isGivingBack"
        :disabled="isTaking || isGivingBack"
        :label="t('CRM_AI_AGENTS.GIVE_BACK.OPEN')"
        @click="giveBack"
      />
      <NextButton
        v-if="lock.canTake"
        :xs="!canGiveBack"
        :sm="canGiveBack"
        :amber="!canGiveBack"
        :slate="canGiveBack"
        faded
        :icon="canGiveBack ? '' : 'i-lucide-user-round-check'"
        data-testid="reply-assignment-take"
        :is-loading="isTaking"
        :disabled="isTaking || isGivingBack"
        :label="buttonLabel"
        @click="askToTake"
      />
    </div>
  </div>
  <GiveBackFlow
    ref="flow"
    @done="onGivenBack"
    @failed="loadHandoff"
    @take="takeAsked"
    @busy="busy => (isGivingBack = busy)"
  />
</template>
