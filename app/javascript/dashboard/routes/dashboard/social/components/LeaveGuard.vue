<script setup>
// What was typed and not saved is not lost without asking.
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { onBeforeRouteLeave, onBeforeRouteUpdate } from 'vue-router';
import { useEventListener } from '@vueuse/core';

import Dialog from 'dashboard/components-next/dialog/Dialog.vue';

const props = defineProps({
  isDirty: { type: Boolean, required: true },
  hint: { type: String, required: true },
});

const { t } = useI18n();
const dialog = ref(null);
let answer = null;

const ask = () => {
  if (!props.isDirty) return true;
  dialog.value.open();
  return new Promise(resolve => {
    answer = resolve;
  });
};
onBeforeRouteLeave(ask);
// A page of Google Business starts again for another profile.
onBeforeRouteUpdate((to, from) =>
  to.query.profile === from.query.profile ? true : ask()
);
const leave = () => {
  answer(true);
  dialog.value.close();
};
useEventListener(window, 'beforeunload', event => {
  if (props.isDirty) event.preventDefault();
});
</script>

<template>
  <Dialog
    ref="dialog"
    type="alert"
    width="md"
    :title="t('SOCIAL_MEDIA.COMPOSE.LEAVE.TITLE')"
    :description="hint"
    :cancel-button-label="t('SOCIAL_MEDIA.COMPOSE.LEAVE.STAY')"
    :confirm-button-label="t('SOCIAL_MEDIA.COMPOSE.LEAVE.ACTION')"
    @confirm="leave"
    @close="answer?.(false)"
  />
</template>
