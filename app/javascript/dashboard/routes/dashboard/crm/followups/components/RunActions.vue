<script setup>
import { useI18n } from 'vue-i18n';
import { usePolicy } from 'dashboard/composables/usePolicy';
import Button from 'dashboard/components-next/button/Button.vue';

// Pause or resume, and cancel, for one follow-up in progress.
defineProps({
  run: { type: Object, required: true },
  isBusy: { type: Boolean, default: false },
});

const emit = defineEmits(['change']);

const { t } = useI18n();
// Resuming sends messages to the customer again; pausing and cancelling do not.
const { can } = usePolicy();
</script>

<template>
  <div class="flex flex-wrap items-center gap-2">
    <Button
      v-if="run.paused_at && can('conversation_reply')"
      :label="t('CRM_FOLLOWUPS.RUN_ACTIONS.RESUME')"
      icon="i-lucide-play"
      size="xs"
      color="slate"
      variant="faded"
      type="button"
      :disabled="isBusy"
      data-test="resume-run"
      @click="emit('change', 'resume')"
    />
    <Button
      v-else-if="!run.paused_at"
      :label="t('CRM_FOLLOWUPS.RUN_ACTIONS.PAUSE')"
      icon="i-lucide-pause"
      size="xs"
      color="slate"
      variant="faded"
      type="button"
      :disabled="isBusy"
      data-test="pause-run"
      @click="emit('change', 'pause')"
    />
    <Button
      :label="t('CRM_FOLLOWUPS.RUN_ACTIONS.CANCEL')"
      icon="i-lucide-x"
      size="xs"
      color="slate"
      variant="ghost"
      type="button"
      :disabled="isBusy"
      data-test="cancel-run"
      @click="emit('change', 'cancel')"
    />
  </div>
</template>
