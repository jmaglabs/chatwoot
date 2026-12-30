<script setup>
import { onBeforeUnmount, useTemplateRef, watch } from 'vue';
import { requestedWindow } from 'dashboard/composables/useAttendanceWindows';
import AttendanceNotices from './AttendanceNotices.vue';
import ConfirmWindow from './ConfirmWindow.vue';
import InviteWindow from './InviteWindow.vue';
import TransferWindow from './TransferWindow.vue';

// One place for the windows about who answers a conversation, whatever the
// screen that asked for them (useAttendanceWindows).
const confirmWindow = useTemplateRef('confirmWindow');
const transferWindow = useTemplateRef('transferWindow');
const inviteWindow = useTemplateRef('inviteWindow');
const notices = useTemplateRef('notices');

watch(requestedWindow, request => {
  if (!request) return;
  if (request.kind === 'transfer') transferWindow.value.open(request);
  else if (request.kind === 'invite') inviteWindow.value.open(request);
  else if (request.kind === 'notices') notices.value.reopen();
  else confirmWindow.value.open(request);
});
onBeforeUnmount(() => {
  requestedWindow.value = null;
});
</script>

<template>
  <ConfirmWindow ref="confirmWindow" />
  <TransferWindow ref="transferWindow" />
  <InviteWindow ref="inviteWindow" />
  <AttendanceNotices ref="notices" />
</template>
