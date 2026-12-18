<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';

import Label from 'dashboard/components-next/label/Label.vue';

// Labels of one row. Only a few are shown, so that a row with many stays short.
const props = defineProps({
  titles: { type: Array, required: true },
});

const MAX_SHOWN = 3;

const { t } = useI18n();
const accountLabels = useMapGetter('labels/getLabels');

const shown = computed(() =>
  props.titles
    .slice(0, MAX_SHOWN)
    .map(
      title =>
        accountLabels.value.find(label => label.title === title) || { title }
    )
);
const hidden = computed(() => props.titles.slice(MAX_SHOWN));
const hiddenText = computed(() =>
  t('LISTING.MORE_LABELS', { labels: hidden.value.join(', ') })
);
</script>

<template>
  <span class="flex flex-wrap gap-1">
    <Label
      v-for="label in shown"
      :key="label.title"
      :label="label"
      compact
      class="!h-auto min-h-6 max-w-full !shrink [&>span:last-child]:min-w-0 [&>span:last-child]:whitespace-normal [&>span:last-child]:break-words"
    />
    <span
      v-if="hidden.length"
      v-tooltip="{ content: hiddenText, triggers: ['hover', 'touch'] }"
      data-keep-row
      class="inline-flex items-center h-6 px-1.5 text-xs rounded-md cursor-help bg-n-alpha-2 text-n-slate-11"
    >
      <span aria-hidden="true">{{ `+${hidden.length}` }}</span>
      <span class="sr-only">{{ hiddenText }}</span>
    </span>
  </span>
</template>
