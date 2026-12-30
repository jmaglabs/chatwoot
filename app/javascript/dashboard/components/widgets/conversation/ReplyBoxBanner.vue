<script setup>
import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import { useI18n } from 'vue-i18n';
import { useAttendanceWindows } from 'dashboard/composables/useAttendanceWindows';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { isAIAssigneeType } from 'dashboard/helper/agentHelper';
import { isAiActivityActive } from 'dashboard/helper/conversationLiveStatus';
import wootConstants from 'dashboard/constants/globals';

import Banner from 'dashboard/components/ui/Banner.vue';

const props = defineProps({
  message: {
    type: String,
    default: '',
  },
  isOnPrivateNote: {
    type: Boolean,
    default: false,
  },
});

const { t } = useI18n();
const { can } = usePolicy();

const currentChat = useMapGetter('getSelectedChat');
const currentUser = useMapGetter('getCurrentUser');

const assignedAgent = computed(() => currentChat.value?.meta?.assignee);

// Anyone takes a conversation no person has; taking it from a colleague is
// passing it on.
const canTake = computed(
  () =>
    can('conversation_assign') ||
    !assignedAgent.value ||
    isAIAssigneeType(currentChat.value?.meta?.assignee_type)
);

const wantsSelfAssign = computed(
  () =>
    props.message !== '' &&
    !props.isOnPrivateNote &&
    canTake.value &&
    (!assignedAgent.value || assignedAgent.value.id !== currentUser.value?.id)
);

const showBotHandoffBanner = computed(
  () =>
    currentChat.value?.status === wootConstants.STATUS_TYPE.PENDING &&
    isAIAssigneeType(currentChat.value?.meta?.assignee_type)
);

// A person started writing while the AI works on this conversation: say so,
// without blocking (the send button still asks before a clash).
const aiActivity = useMapGetter('conversationLiveStatus/getAiActivity');
const showAiWorkingHint = computed(
  () =>
    props.message.trim() !== '' &&
    !props.isOnPrivateNote &&
    isAiActivityActive(aiActivity.value(currentChat.value?.id))
);

const botAssigneeName = computed(
  () =>
    assignedAgent.value?.name || t('CONVERSATION.BOT_HANDOFF_FALLBACK_ASSIGNEE')
);

const { askToTake, isRuleOn } = useAttendanceWindows();
// Under the reply rule ReplyAssignmentLock tells who may take it.
const showSelfAssignBanner = computed(
  () => wantsSelfAssign.value && !isRuleOn()
);

const onClickSelfAssign = () =>
  askToTake(currentChat.value, {
    message: t('CONVERSATION.CHANGE_AGENT'),
    failed: t('CONVERSATION.CHANGE_AGENT_FAILED'),
  });

const onClickBotHandoff = () =>
  askToTake(currentChat.value, {
    opens: true,
    message: t('CONVERSATION.BOT_HANDOFF_SUCCESS'),
    failed: t('CONVERSATION.BOT_HANDOFF_ERROR'),
  });
</script>

<template>
  <p
    v-if="showAiWorkingHint"
    role="status"
    class="flex items-start gap-1.5 mx-2 mb-2 px-3 py-2 rounded-lg bg-n-teal-3 text-n-teal-11 text-xs break-words min-w-0"
  >
    <span
      class="i-lucide-bot size-3.5 flex-shrink-0 mt-px"
      aria-hidden="true"
    />
    <span class="min-w-0">{{
      $t('CONVERSATION.LIVE_STATUS.COMPOSING_HINT')
    }}</span>
  </p>
  <Banner
    v-if="showSelfAssignBanner && !showBotHandoffBanner"
    action-button-variant="ghost"
    color-scheme="secondary"
    class="mx-2 mb-2 rounded-lg !py-2"
    :banner-message="$t('CONVERSATION.NOT_ASSIGNED_TO_YOU')"
    has-action-button
    :action-button-label="$t('CONVERSATION.ASSIGN_TO_ME')"
    @primary-action="onClickSelfAssign"
  />
  <Banner
    v-if="showBotHandoffBanner"
    action-button-variant="ghost"
    color-scheme="secondary"
    class="mx-2 mb-2 rounded-lg !py-2"
    :banner-message="
      $t('CONVERSATION.BOT_HANDOFF_MESSAGE', {
        assigneeName: botAssigneeName,
      })
    "
    has-action-button
    :action-button-label="$t('CONVERSATION.BOT_HANDOFF_ACTION')"
    @primary-action="onClickBotHandoff"
  />
</template>
