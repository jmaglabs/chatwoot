<script setup>
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';

// What is on the screen is still good: only the update from Instagram failed.
defineProps({ error: { type: String, required: true } });
const emit = defineEmits(['retry']);
const { t } = useI18n();
</script>

<template>
  <div
    role="status"
    class="flex flex-col items-start gap-2 p-3 text-sm rounded-xl bg-n-amber-2 text-n-slate-12 outline outline-1 -outline-offset-1 outline-n-amber-4"
  >
    <p class="mb-0 break-words">
      {{ t('INSTAGRAM_COMMENTS.SYNC_ERROR', { error }) }}
    </p>
    <Button
      type="button"
      size="xs"
      variant="faded"
      color="slate"
      :label="t('LISTING.TRY_AGAIN')"
      @click="emit('retry')"
    />
  </div>
</template>
