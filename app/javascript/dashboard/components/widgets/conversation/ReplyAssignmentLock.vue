<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { isAIAssigneeType } from 'dashboard/helper/agentHelper';
import { replyLockOf } from 'dashboard/helper/replyRule';
import ConversationApi from 'dashboard/api/inbox/conversation';
import wootConstants from 'dashboard/constants/globals';
import NextButton from 'dashboard/components-next/button/Button.vue';

// "Só o atribuído responde": tells why this person cannot answer the
// customer, with the button that takes the conversation when they may
// (nobody has it, the idle time passed, or an administrator). A new
// conversation that waits as pending opens when it is taken (helper/pendingRule).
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

const isVisible = computed(() => !!lock.value && !isBotHandoff.value);

const message = computed(() => {
  const current = lock.value;
  if (!current) return '';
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
  if (current.isIdle) return t('CONVERSATION.REPLY_RULE.IDLE', params);
  if (current.canTake) return t('CONVERSATION.REPLY_RULE.ADMIN', params);
  if (current.idleMinutes) {
    return t('CONVERSATION.REPLY_RULE.ASSIGNED_WITH_IDLE', params);
  }
  return t('CONVERSATION.REPLY_RULE.ASSIGNED', params);
});

const buttonLabel = computed(() =>
  ['pending', 'unassigned'].includes(lock.value?.reason)
    ? t('CONVERSATION.REPLY_RULE.TAKE')
    : t('CONVERSATION.REPLY_RULE.TAKE_OVER')
);

const isTaking = ref(false);
const onTake = async () => {
  const conversationId = currentChat.value.id;
  const opensIt = lock.value.reason === 'pending';
  isTaking.value = true;
  try {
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
        status: wootConstants.STATUS_TYPE.OPEN,
        snoozedUntil: null,
      });
    }
    useAlert(t('CONVERSATION.REPLY_RULE.TAKEN'));
  } catch (error) {
    useAlert(
      error?.response?.data?.error || t('CONVERSATION.REPLY_RULE.TAKE_FAILED')
    );
  } finally {
    isTaking.value = false;
  }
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
      class="i-lucide-lock size-4 flex-shrink-0 text-n-amber-11"
      aria-hidden="true"
    />
    <p class="mb-0 flex-1 min-w-[12rem] break-words">{{ message }}</p>
    <NextButton
      v-if="lock.canTake"
      xs
      amber
      faded
      icon="i-lucide-user-round-check"
      data-testid="reply-assignment-take"
      :is-loading="isTaking"
      :label="buttonLabel"
      @click="onTake"
    />
  </div>
</template>
