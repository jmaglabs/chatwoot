<script setup>
// Days (or weeks) of the period as bars, with the same numbers in a table.
// The panel's own daily chart keeps a fixed width and has no table; this one
// fits a phone and reads `timeChart` of overview.js.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import BarChart from 'shared/components/charts/BarChart.vue';
import { formatCount } from '../../crm/ads/helpers';
import OverviewCard from './OverviewCard.vue';

const props = defineProps({
  title: { type: String, required: true },
  note: { type: String, default: '' },
  chart: { type: Object, required: true },
  stacked: { type: Boolean, default: false },
  // How a number reads in the table and over a bar (counts by default) and,
  // when that is too long for the axis, its short form.
  format: { type: Function, default: null },
  shortFormat: { type: Function, default: null },
});

const { t, locale } = useI18n();

const HEIGHT = 192;

const full = value =>
  props.format ? props.format(value) : formatCount(value, locale.value);
const short = value =>
  props.shortFormat ? props.shortFormat(value) : full(value);
// The axis asks with the number alone; the box over a bar sends its point too.
const formatValue = (value, point) =>
  point === undefined ? short(value) : full(value);

// Counts never show half a unit on the axis.
const wholeSteps = ({ max, min, tickCount }) =>
  (max - min) / Math.max(tickCount - 1, 1) < 1 ? 1 : undefined;

const series = computed(() => props.chart.data.series);
const hasLegend = computed(() => series.value.length > 1);
</script>

<template>
  <OverviewCard :title="title" :note="note">
    <ul
      v-if="hasLegend"
      class="flex flex-wrap p-0 m-0 list-none gap-x-4 gap-y-1"
      data-chart-legend
    >
      <li
        v-for="serie in series"
        :key="serie.id"
        class="flex items-center gap-1.5 text-xs text-n-slate-11"
      >
        <span
          class="inline-block flex-shrink-0 rounded-sm size-2.5"
          :style="{ backgroundColor: serie.color }"
        />
        {{ serie.label }}
      </li>
    </ul>
    <!-- Up to the edges of the card: the drawing is made for 280px or more and
         a phone of 320px gives 288; narrower than that, it shrinks as a whole.
         It keeps an empty margin above and below, and part of it goes under
         the gap of the card. Nothing around it may clip: the box over a bar
         opens past the top of the drawing. -->
    <div class="-mx-4 -my-3 [--cw-viz-bar-axis-font-size:11px]">
      <BarChart
        :data="chart.data"
        :aria-label="title"
        :height="HEIGHT"
        :stacked="stacked"
        :max-bar-width="20"
        :bar-gap="2"
        :y-tick-count="3"
        :y-step-size="format ? undefined : wholeSteps"
        :format-value="formatValue"
        timeseries
      />
    </div>
    <details class="text-xs text-n-slate-11" data-chart-table>
      <summary class="cursor-pointer w-fit hover:text-n-slate-12">
        {{ t('SOCIAL_OVERVIEW.CHART.TABLE') }}
      </summary>
      <div class="mt-2 overflow-auto max-h-64">
        <table class="w-full text-xs border-collapse tabular-nums">
          <thead>
            <tr class="border-b border-n-weak">
              <th scope="col" class="py-1 font-medium text-start pe-3">
                {{
                  chart.weekly
                    ? t('SOCIAL_OVERVIEW.CHART.WEEK')
                    : t('SOCIAL_OVERVIEW.CHART.DAY')
                }}
              </th>
              <th
                v-for="serie in series"
                :key="serie.id"
                scope="col"
                class="py-1 font-medium text-end ps-3"
              >
                {{ serie.label }}
              </th>
              <th
                v-if="hasLegend"
                scope="col"
                class="py-1 font-medium text-end ps-3"
              >
                {{ t('SOCIAL_OVERVIEW.CHART.TOTAL') }}
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="row in chart.rows"
              :key="row.key"
              class="border-b border-n-weak last:border-b-0"
            >
              <th
                scope="row"
                class="py-1 font-normal whitespace-nowrap text-start pe-3"
              >
                {{ row.label }}
              </th>
              <td
                v-for="(value, index) in row.values"
                :key="series[index].id"
                class="py-1 text-end ps-3"
              >
                {{ full(value) }}
              </td>
              <td v-if="hasLegend" class="py-1 text-end ps-3">
                {{ full(row.total) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </details>
  </OverviewCard>
</template>
