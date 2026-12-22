import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import SharedAttachmentsAPI from 'dashboard/api/sharedAttachments';
import { sendErrorMessage } from './helpers';

const BLOCKED_REASONS = {
  account_paused: 'SHARE_IN_CHAT.BLOCKED_ACCOUNT_PAUSED',
  outside_hours: 'SHARE_IN_CHAT.BLOCKED_OUTSIDE_HOURS',
};

// What the location and the contact modals share: opening, whether the
// conversation can receive the message now, and sending.
export const useShareModal = (props, kind) => {
  const { t } = useI18n();
  const dialogRef = ref(null);
  const isLoading = ref(false);
  const isSending = ref(false);
  const status = ref({
    can_reply: true,
    kinds: [kind],
    contact_extras: [],
    blocked_reason: null,
  });

  const blockedMessage = computed(() => {
    if (!status.value.kinds.includes(kind))
      return t('SHARE_IN_CHAT.NOT_SUPPORTED');
    const key = BLOCKED_REASONS[status.value.blocked_reason];
    return key ? t(key) : '';
  });
  const canSend = computed(
    () =>
      !isLoading.value &&
      !isSending.value &&
      status.value.can_reply &&
      !blockedMessage.value
  );

  const open = async () => {
    dialogRef.value?.open();
    isLoading.value = true;
    try {
      const { data } = await SharedAttachmentsAPI.getStatus(
        props.conversationId
      );
      status.value = data;
    } catch {
      useAlert(t('SHARE_IN_CHAT.LOAD_ERROR'));
    } finally {
      isLoading.value = false;
    }
  };

  const close = () => dialogRef.value?.close();

  const send = async (request, successMessage) => {
    isSending.value = true;
    try {
      await request();
      useAlert(successMessage);
      close();
    } catch (error) {
      useAlert(sendErrorMessage(error) || t('SHARE_IN_CHAT.SEND_ERROR'));
    } finally {
      isSending.value = false;
    }
  };

  return {
    dialogRef,
    isLoading,
    isSending,
    status,
    blockedMessage,
    canSend,
    open,
    close,
    send,
  };
};
