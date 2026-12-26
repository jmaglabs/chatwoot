<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { useConversationVideoCall } from 'dashboard/composables/useConversationVideoCall';

// Video call of the header call menu (ConversationCallMenu): asks for confirmation, then opens the call
// inside the conversation (floating panel) and sends the link to the contact.
const props = defineProps({
  conversationId: { type: [Number, String], required: true },
  contactName: { type: String, default: '' },
  canReply: { type: Boolean, default: true },
  // Pending until a person takes it (helper/pendingRule): no link is sent before that.
  mustTake: { type: Boolean, default: false },
});

const { t } = useI18n();
const currentUser = useMapGetter('getCurrentUser');
const accountId = useMapGetter('getCurrentAccountId');
const { state, start, join, findOpen } = useConversationVideoCall();

const dialogRef = ref(null);
const loading = ref(false);
const openCall = ref(null);
const windowOpen = ref(true);
// In the blacklist nobody is called and no link is sent.
const isBlacklisted = ref(false);

const inThisConversation = computed(
  () =>
    state.active &&
    String(state.conversationId) === String(props.conversationId)
);

const dialogTitle = computed(() =>
  openCall.value
    ? t('CONVERSATION_VIDEO_CALL.CONFIRM.REJOIN_TITLE')
    : t('CONVERSATION_VIDEO_CALL.CONFIRM.TITLE')
);

const dialogDescription = computed(() =>
  openCall.value
    ? t('CONVERSATION_VIDEO_CALL.CONFIRM.REJOIN_DESCRIPTION')
    : t('CONVERSATION_VIDEO_CALL.CONFIRM.DESCRIPTION', {
        name: props.contactName,
      })
);

const confirmLabel = computed(() =>
  openCall.value
    ? t('CONVERSATION_VIDEO_CALL.CONFIRM.REJOIN')
    : t('CONVERSATION_VIDEO_CALL.CONFIRM.CONFIRM')
);

const callContext = () => ({
  conversationId: props.conversationId,
  accountId: accountId.value,
  contactName: props.contactName,
  user: currentUser.value,
});

const open = async () => {
  if (inThisConversation.value) {
    state.minimized = false;
    return;
  }
  if (state.active) {
    useAlert(t('CONVERSATION_VIDEO_CALL.CONFIRM.BUSY'));
    return;
  }
  openCall.value = null;
  windowOpen.value = props.canReply;
  isBlacklisted.value = false;
  dialogRef.value?.open();
  try {
    const data = await findOpen(props.conversationId);
    openCall.value = data.payload;
    windowOpen.value = data.can_reply;
    isBlacklisted.value = data.blocked_reason === 'contact_blacklisted';
  } catch (error) {
    // Keeps the default dialog: starting will report any real problem.
  }
};

const confirm = async () => {
  if (loading.value) return;
  loading.value = true;
  try {
    if (openCall.value) {
      await join({ ...callContext(), call: openCall.value });
    } else {
      await start(callContext());
    }
    dialogRef.value?.close();
  } catch (error) {
    const { blocked_reason: blocked, reason } = error?.response?.data || {};
    if (blocked === 'contact_blacklisted') {
      useAlert(t('CONVERSATION_VIDEO_CALL.CONFIRM.BLACKLISTED'));
    } else if (reason === 'pending') {
      useAlert(t('CONVERSATION_VIDEO_CALL.CONFIRM.MUST_TAKE'));
    } else {
      useAlert(t('CONVERSATION_VIDEO_CALL.PANEL.ERRORS.START'));
    }
  } finally {
    loading.value = false;
  }
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="dialogTitle"
    :description="dialogDescription"
    :confirm-button-label="confirmLabel"
    :cancel-button-label="t('CONVERSATION_VIDEO_CALL.CONFIRM.CANCEL')"
    :is-loading="loading"
    :disable-confirm-button="(isBlacklisted || mustTake) && !openCall"
    width="md"
    @confirm="confirm"
  >
    <p
      v-if="!openCall && isBlacklisted"
      class="text-sm text-n-ruby-11 mb-0"
      data-test-id="conversation-video-call-blacklisted"
    >
      {{ t('CONVERSATION_VIDEO_CALL.CONFIRM.BLACKLISTED') }}
    </p>
    <p
      v-else-if="!openCall && mustTake"
      class="text-sm text-n-amber-11 mb-0"
      data-test-id="conversation-video-call-must-take"
    >
      {{ t('CONVERSATION_VIDEO_CALL.CONFIRM.MUST_TAKE') }}
    </p>
    <p
      v-else-if="!openCall && !windowOpen"
      class="text-sm text-n-amber-11 mb-0"
      data-test-id="conversation-video-call-window-closed"
    >
      {{ t('CONVERSATION_VIDEO_CALL.CONFIRM.WINDOW_CLOSED') }}
    </p>
  </Dialog>
</template>
