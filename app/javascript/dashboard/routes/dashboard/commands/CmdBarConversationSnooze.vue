<script setup>
import { ref, computed } from 'vue';
import { useStore, useStoreGetters } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useI18n } from 'vue-i18n';
import { useAttendanceWindows } from 'dashboard/composables/useAttendanceWindows';
import { useEmitter } from 'dashboard/composables/emitter';
import { getUnixTime } from 'date-fns';
import { findSnoozeTime } from 'dashboard/helper/snoozeHelpers';
import { CMD_SNOOZE_CONVERSATION } from 'dashboard/helper/commandbar/events';
import wootConstants from 'dashboard/constants/globals';
import CustomSnoozeModal from 'dashboard/components/CustomSnoozeModal.vue';

const store = useStore();
const getters = useStoreGetters();
const { t } = useI18n();
const showCustomSnoozeModal = ref(false);

const selectedChat = computed(() => getters.getSelectedChat.value);
const contextMenuChatId = computed(() => getters.getContextMenuChatId.value);

// The right-clicked one wins over the open one. It is only set from the context
// menu until the command bar is closed or the snooze is done.
const conversationId = computed(
  () => contextMenuChatId.value || selectedChat.value?.id
);
const { refusesStatus } = useAttendanceWindows();

const toggleStatus = async (status, snoozedUntil) => {
  const failure = await store.dispatch('toggleStatus', {
    conversationId: conversationId.value,
    status,
    snoozedUntil,
  });
  store.dispatch('setContextMenuChatId', null);
  useAlert(
    failure
      ? failure.error || t('CONVERSATION.CHANGE_STATUS_FAILED')
      : t('CONVERSATION.CHANGE_STATUS')
  );
};

const onCmdSnoozeConversation = snoozeType => {
  const chat = getters.getConversationById.value(conversationId.value);
  if (refusesStatus(chat, wootConstants.STATUS_TYPE.SNOOZED)) {
    store.dispatch('setContextMenuChatId', null);
    return;
  }
  if (snoozeType === wootConstants.SNOOZE_OPTIONS.UNTIL_CUSTOM_TIME) {
    showCustomSnoozeModal.value = true;
  } else if (typeof snoozeType === 'number') {
    toggleStatus(wootConstants.STATUS_TYPE.SNOOZED, snoozeType);
  } else {
    toggleStatus(
      wootConstants.STATUS_TYPE.SNOOZED,
      findSnoozeTime(snoozeType) || null
    );
  }
};

const hideCustomSnoozeModal = () => {
  // if we select custom snooze and the custom snooze modal is open
  // Then if the custom snooze modal is closed then set the context menu chat id to null
  store.dispatch('setContextMenuChatId', null);
  showCustomSnoozeModal.value = false;
};

const chooseSnoozeTime = customSnoozeTime => {
  // "Apply" without a date closes the modal the same way as cancelling it
  if (!customSnoozeTime) {
    hideCustomSnoozeModal();
    return;
  }
  showCustomSnoozeModal.value = false;
  toggleStatus(
    wootConstants.STATUS_TYPE.SNOOZED,
    getUnixTime(customSnoozeTime)
  );
};

useEmitter(CMD_SNOOZE_CONVERSATION, onCmdSnoozeConversation);
</script>

<template>
  <woot-modal
    v-model:show="showCustomSnoozeModal"
    :on-close="hideCustomSnoozeModal"
  >
    <CustomSnoozeModal
      @close="hideCustomSnoozeModal"
      @choose-time="chooseSnoozeTime"
    />
  </woot-modal>
</template>
