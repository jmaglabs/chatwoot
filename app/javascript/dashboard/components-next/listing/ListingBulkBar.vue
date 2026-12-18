<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useNumberFormatter } from 'shared/composables/useNumberFormatter';

import Button from 'dashboard/components-next/button/Button.vue';

// How many rows are marked, and what can be done with them (default slot).
const props = defineProps({
  count: { type: Number, required: true },
  total: { type: Number, required: true },
  canSelectEverything: { type: Boolean, default: false },
  isEverything: { type: Boolean, default: false },
});

const emit = defineEmits(['selectEverything', 'clear']);

const { t } = useI18n();
const { formatFullNumber } = useNumberFormatter();

const selectedText = computed(() =>
  t(
    'LISTING.BULK.SELECTED',
    { count: formatFullNumber(props.count) },
    props.count
  )
);
</script>

<template>
  <div
    role="region"
    :aria-label="t('LISTING.BULK.LABEL')"
    class="flex flex-wrap items-center px-2 py-1.5 sm:px-3 sm:py-2 gap-x-4 gap-y-1 sm:gap-y-2 rounded-xl bg-n-blue-2 outline outline-1 -outline-offset-1 outline-n-blue-4"
  >
    <div class="flex flex-wrap items-center px-1 sm:px-0 gap-x-3 gap-y-1">
      <span class="text-sm font-medium text-n-slate-12" aria-live="polite">
        {{ selectedText }}
      </span>
      <Button
        :label="t('LISTING.BULK.CLEAR')"
        variant="link"
        color="slate"
        size="sm"
        type="button"
        @click="emit('clear')"
      />
      <span v-if="isEverything" class="text-sm text-n-slate-11">
        {{ t('LISTING.BULK.EVERYTHING_SELECTED') }}
      </span>
      <Button
        v-if="canSelectEverything"
        :label="
          t(
            'LISTING.BULK.SELECT_EVERYTHING',
            { count: formatFullNumber(total) },
            total
          )
        "
        variant="link"
        size="sm"
        type="button"
        class="text-start"
        @click="emit('selectEverything')"
      />
    </div>
    <div class="flex flex-wrap items-center gap-y-0.5 sm:gap-1 sm:ms-auto">
      <slot />
    </div>
  </div>
</template>
