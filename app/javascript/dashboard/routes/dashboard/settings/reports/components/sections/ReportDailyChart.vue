<script setup>
// "Por dia" block of a report: a legend with the colors and a bar chart that
// scrolls sideways inside its card on a phone. Hidden when every day is zero.
// serie: { id, label, color }; daily: [{ date: 'YYYY-MM-DD', [id]: number }].
// formatValue(value, point): the axis has no point, and has room for about 9
// characters; the box over a bar sends its point.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import BarChart from 'shared/components/charts/BarChart.vue';
import { formatReportDate } from '../../helpers/reportDates';

const props = defineProps({
  title: { type: String, required: true },
  series: { type: Array, required: true },
  daily: { type: Array, default: () => [] },
  formatValue: { type: Function, default: undefined },
});

const { locale } = useI18n();

const chart = computed(() => {
  const ids = props.series.map(serie => serie.id);
  if (!props.daily.some(day => ids.some(id => day[id]))) return null;
  return {
    categories: props.daily.map(day =>
      formatReportDate(
        new Date(`${day.date}T12:00:00`),
        locale.value,
        'dayMonthNumeric'
      )
    ),
    series: props.series.map(serie => ({
      ...serie,
      data: props.daily.map(day => day[serie.id] || 0),
    })),
  };
});
</script>

<template>
  <section
    v-if="chart"
    class="flex flex-col min-w-0 gap-2 p-4 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
    data-testid="report-daily"
  >
    <h3 class="mb-0 text-base font-medium text-n-slate-12">{{ title }}</h3>
    <ul
      class="flex flex-wrap p-0 m-0 list-none gap-x-4 gap-y-1"
      data-testid="report-daily-legend"
    >
      <li
        v-for="serie in series"
        :key="serie.id"
        class="flex items-center gap-1.5 text-xs text-n-slate-11"
      >
        <span
          class="inline-block rounded-sm size-2.5 flex-shrink-0"
          :style="{ backgroundColor: serie.color }"
        />
        {{ serie.label }}
      </li>
    </ul>
    <div class="w-full min-w-0 overflow-x-auto">
      <div
        class="h-64 min-w-[32rem]"
        :class="{ 'ps-5 [&_svg]:overflow-visible': formatValue }"
      >
        <BarChart
          :data="chart"
          :aria-label="title"
          :height="256"
          :format-value="formatValue"
          timeseries
        />
      </div>
    </div>
  </section>
</template>
