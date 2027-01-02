<script setup>
// When the comments come in: the days of the week by blocks of three hours,
// darker (brighter on the dark theme) where there are more. Eight columns fit
// a phone; the 24 of the reports' heatmap would not.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { HeatmapChart } from '@chatwoot/viz';
import { formatCount } from '../../crm/ads/helpers';
import { HOUR_BLOCK, hoursGrid, weekdayName } from './overview';
import OverviewCard from './OverviewCard.vue';

const props = defineProps({
  hours: { type: Array, required: true }, // [[weekday, hour, comments], ...]
});

const { t, locale } = useI18n();

// One hue, from few to many, in both themes. A block with nothing keeps the
// color of the card, so "a few" never looks like "none".
const NONE = 'rgb(var(--solid-2))';
const SCALE = [
  'rgb(var(--blue-4))',
  'rgb(var(--blue-6))',
  'rgb(var(--blue-8))',
  'rgb(var(--blue-9))',
  'rgb(var(--blue-11))',
];

const found = computed(() => hoursGrid(props.hours));
const hourText = hour => t('SOCIAL_OVERVIEW.SOCIAL.HOURS.HOUR', { hour });

const data = computed(() => ({
  columns: found.value.grid[0].map((_, block) => ({
    id: block,
    label: hourText(block * HOUR_BLOCK),
  })),
  rows: found.value.grid.map((row, weekday) => ({
    id: weekday,
    label: weekdayName(weekday, locale.value),
    data: row,
  })),
}));

const note = computed(() => {
  const { peak } = found.value;
  if (!peak) return '';
  return t('SOCIAL_OVERVIEW.SOCIAL.HOURS.PEAK', {
    weekday: weekdayName(peak.weekday, locale.value, 'long'),
    from: hourText(peak.block * HOUR_BLOCK),
    to: hourText((peak.block + 1) * HOUR_BLOCK),
  });
});

const formatValue = value =>
  t(
    'SOCIAL_OVERVIEW.SOCIAL.HOURS.COMMENTS',
    { count: formatCount(value, locale.value) },
    value
  );
</script>

<template>
  <OverviewCard :title="t('SOCIAL_OVERVIEW.SOCIAL.HOURS.TITLE')" :note="note">
    <HeatmapChart
      :data="data"
      :aria-label="t('SOCIAL_OVERVIEW.SOCIAL.HOURS.TITLE')"
      :colors="SCALE"
      :zero-color="NONE"
      :format-value="formatValue"
      :row-label-width="44"
      :cell-min-width="22"
      :cell-height="24"
      :gap="3"
      class="[--cw-viz-heatmap-cell-border-color:rgb(var(--border-strong))] [--cw-viz-heatmap-label-color:rgb(var(--slate-11))] [--cw-viz-heatmap-label-background:rgb(var(--solid-1))] [--cw-viz-heatmap-row-title-color:rgb(var(--slate-11))] [--cw-viz-heatmap-column-label-color:rgb(var(--slate-11))] [--cw-viz-heatmap-tooltip-border-color:rgb(var(--border-strong))] [--cw-viz-heatmap-tooltip-color:rgb(var(--slate-12))] [--cw-viz-heatmap-tooltip-background:rgb(var(--solid-2))] [--cw-viz-heatmap-tooltip-label-color:rgb(var(--slate-11))] [--cw-viz-heatmap-focus-color:rgb(var(--blue-9))]"
    />
    <p
      class="flex flex-wrap items-center m-0 text-xs gap-x-3 gap-y-1 text-n-slate-11"
    >
      <span class="inline-flex items-center gap-1.5" data-heatmap-scale>
        {{ t('SOCIAL_OVERVIEW.SOCIAL.HOURS.LESS') }}
        <span class="inline-flex gap-0.5" aria-hidden="true">
          <span
            v-for="color in SCALE"
            :key="color"
            class="rounded-sm size-2.5"
            :style="{ backgroundColor: color }"
          />
        </span>
        {{ t('SOCIAL_OVERVIEW.SOCIAL.HOURS.MORE') }}
      </span>
      <span class="break-words">
        {{ t('SOCIAL_OVERVIEW.SOCIAL.HOURS.ZONE', { hours: HOUR_BLOCK }) }}
      </span>
    </p>
  </OverviewCard>
</template>
