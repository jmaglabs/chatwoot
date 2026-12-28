<script setup>
// Now, or on a day and at a time of the account.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLocale } from 'shared/composables/useLocale';

import Input from 'dashboard/components-next/input/Input.vue';
import RadioOptions from '../../instagramComments/automations/RadioOptions.vue';
import { clockIn, timezoneName } from '../calendar';

defineProps({
  timezone: { type: String, required: true },
});
const isScheduled = defineModel('isScheduled', {
  type: Boolean,
  required: true,
});
const scheduledAt = defineModel('scheduledAt', {
  type: String,
  required: true,
});

const { t } = useI18n();
const { resolvedLocale } = useLocale();

const times = computed(() => [
  { value: false, label: t('SOCIAL_MEDIA.COMPOSE.WHEN.NOW') },
  { value: true, label: t('SOCIAL_MEDIA.COMPOSE.WHEN.LATER') },
]);
</script>

<template>
  <div class="flex flex-col gap-3">
    <RadioOptions
      v-model="isScheduled"
      :label="t('SOCIAL_MEDIA.COMPOSE.WHEN.LABEL')"
      :options="times"
    />
    <div v-if="isScheduled" class="flex flex-col gap-1">
      <Input
        v-model="scheduledAt"
        type="datetime-local"
        class="sm:max-w-64"
        :label="t('SOCIAL_MEDIA.COMPOSE.WHEN.TIME')"
        :min="clockIn(Date.now() / 1000, timezone)"
        required
        data-testid="scheduled-at"
      />
      <p class="mb-0 text-xs text-n-slate-11">
        {{ timezoneName(timezone, resolvedLocale) }}
      </p>
    </div>
  </div>
</template>
