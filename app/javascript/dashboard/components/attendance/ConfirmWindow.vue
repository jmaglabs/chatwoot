<script setup>
import { ref, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import AttendancePoints from './AttendancePoints.vue';
import { attendanceErrorText } from 'dashboard/composables/useAttendanceWindows';

// Confirms one step about who answers a conversation, with the texts and the
// action that useAttendanceWindows gives. Without `run` it only explains.
const { t } = useI18n();
const dialog = useTemplateRef('dialog');
const request = ref({});
const isRunning = ref(false);
const errorText = ref('');

const open = asked => {
  request.value = asked;
  errorText.value = '';
  dialog.value.open();
};

const confirm = async () => {
  if (!request.value.run || isRunning.value) return;
  isRunning.value = true;
  errorText.value = '';
  try {
    await request.value.run();
    dialog.value.close();
  } catch (error) {
    errorText.value = attendanceErrorText(
      error,
      request.value.failed || t('CONVERSATION_ATTENDANCE.ERROR')
    );
  } finally {
    isRunning.value = false;
  }
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    overflow-y-auto
    :type="request.isAlert ? 'alert' : 'edit'"
    :title="request.title || ''"
    :description="request.description || ''"
    :show-confirm-button="!!request.run"
    :confirm-button-label="request.confirmLabel || ''"
    :cancel-button-label="request.cancelLabel || ''"
    :is-loading="isRunning"
    :disable-close="isRunning"
    @confirm="confirm"
  >
    <AttendancePoints v-if="request.points" :points="request.points" />
    <p
      v-if="errorText"
      role="alert"
      data-testid="attendance-error"
      class="mb-0 text-sm break-words text-n-ruby-11"
    >
      {{ errorText }}
    </p>
  </Dialog>
</template>
