<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { useConversationVideoCall } from 'dashboard/composables/useConversationVideoCall';

// Camera button in the conversation header: asks for confirmation, then opens the call
// inside the conversation (floating panel) and sends the link to the contact.
const props = defineProps({
  conversationId: { type: [Number, String], required: true },
  contactName: { type: String, default: '' },
  canReply: { type: Boolean, default: true },
});

const { t } = useI18n();
const currentUser = useMapGetter('getCurrentUser');
const accountId = useMapGetter('getCurrentAccountId');
const { state, start, join, findOpen } = useConversationVideoCall();

const dialogRef = ref(null);
const loading = ref(false);
const openCall = ref(null);
const windowOpen = ref(true);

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

const onClick = async () => {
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
  dialogRef.value?.open();
  try {
    const data = await findOpen(props.conversationId);
    openCall.value = data.payload;
    windowOpen.value = data.can_reply;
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
    useAlert(t('CONVERSATION_VIDEO_CALL.PANEL.ERRORS.START'));
  } finally {
    loading.value = false;
  }
};
</script>

<template>
  <NextButton
    v-tooltip.bottom="t('CONVERSATION_VIDEO_CALL.BUTTON')"
    icon="i-ph-video-camera"
    color="slate"
    size="sm"
    variant="faded"
    :aria-label="t('CONVERSATION_VIDEO_CALL.BUTTON')"
    data-test-id="conversation-video-call-button"
    @click="onClick"
  />
  <Dialog
    ref="dialogRef"
    :title="dialogTitle"
    :description="dialogDescription"
    :confirm-button-label="confirmLabel"
    :cancel-button-label="t('CONVERSATION_VIDEO_CALL.CONFIRM.CANCEL')"
    :is-loading="loading"
    width="md"
    @confirm="confirm"
  >
    <p
      v-if="!openCall && !windowOpen"
      class="text-sm text-n-amber-11 mb-0"
      data-test-id="conversation-video-call-window-closed"
    >
      {{ t('CONVERSATION_VIDEO_CALL.CONFIRM.WINDOW_CLOSED') }}
    </p>
  </Dialog>
</template>
