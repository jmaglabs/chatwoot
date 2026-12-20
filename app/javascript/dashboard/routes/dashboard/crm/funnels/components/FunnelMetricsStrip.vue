<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { METRIC_PERIODS } from '../helpers/constants';
import { useFunnelFormat } from '../composables/useFunnelFormat';

const props = defineProps({
  metrics: { type: Object, default: null },
  stages: { type: Array, default: () => [] },
  hasError: { type: Boolean, default: false },
});

const period = defineModel('period', { type: Number, required: true });

const { t } = useI18n();
const { duration } = useFunnelFormat();

// On phones the numbers start folded so the columns keep their height; one
// tap opens them. From the md breakpoint up they are always shown.
const isOpen = ref(false);

const noData = computed(() => t('CRM_FUNNELS.METRICS.NO_DATA'));

const bottleneck = computed(() =>
  props.stages.find(stage => stage.id === props.metrics?.bottleneck_stage_id)
);

const stats = computed(() => {
  const metrics = props.metrics || {};
  const hasWinRate =
    metrics.win_rate !== null && metrics.win_rate !== undefined;
  const hasTimeToWin =
    metrics.avg_time_to_win !== null && metrics.avg_time_to_win !== undefined;
  return [
    {
      key: 'open',
      icon: 'i-lucide-layers',
      label: t('CRM_FUNNELS.METRICS.OPEN_TASKS'),
      value: String(metrics.open_tasks ?? 0),
    },
    {
      key: 'win-rate',
      icon: 'i-lucide-trophy',
      label: t('CRM_FUNNELS.METRICS.WIN_RATE'),
      hint: t('CRM_FUNNELS.METRICS.WIN_RATE_HINT'),
      value: hasWinRate ? `${Math.round(metrics.win_rate)}%` : noData.value,
      muted: !hasWinRate,
    },
    {
      key: 'time-to-win',
      icon: 'i-lucide-timer',
      label: t('CRM_FUNNELS.METRICS.AVG_TIME_TO_WIN'),
      hint: t('CRM_FUNNELS.METRICS.AVG_TIME_TO_WIN_HINT'),
      value: hasTimeToWin ? duration(metrics.avg_time_to_win) : noData.value,
      muted: !hasTimeToWin,
    },
  ];
});
</script>

<template>
  <section
    class="flex flex-wrap items-center gap-x-6 gap-y-3 px-4 py-2.5 md:py-3 rounded-xl bg-n-alpha-1 outline outline-1 -outline-offset-1 outline-n-weak"
    :aria-label="t('CRM_FUNNELS.METRICS.TITLE')"
  >
    <h2 class="w-full mb-0 md:w-auto">
      <button
        type="button"
        class="flex items-center w-full gap-2 -my-1 py-1 text-sm font-medium text-start rounded-lg text-n-slate-12 md:hidden focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-9"
        :aria-expanded="isOpen ? 'true' : 'false'"
        data-test="metrics-toggle"
        @click="isOpen = !isOpen"
      >
        <Icon icon="i-lucide-gauge" class="size-4 text-n-slate-11" />
        {{ t('CRM_FUNNELS.METRICS.TITLE') }}
        <Icon
          icon="i-lucide-chevron-down"
          class="size-4 ms-auto text-n-slate-11 transition-transform"
          :class="{ 'rotate-180': isOpen }"
        />
      </button>
      <span
        class="items-center hidden gap-2 text-sm font-medium text-n-slate-12 md:flex"
      >
        <Icon icon="i-lucide-gauge" class="size-4 text-n-slate-11" />
        {{ t('CRM_FUNNELS.METRICS.TITLE') }}
      </span>
    </h2>
    <p
      v-if="hasError"
      class="text-sm text-n-slate-11 mb-0 md:block"
      :class="isOpen ? 'block' : 'hidden'"
      data-test="metrics-body"
    >
      {{ t('CRM_FUNNELS.METRICS.ERROR') }}
    </p>
    <dl
      v-else
      class="flex-wrap items-center gap-x-6 gap-y-2 mb-0 md:flex"
      :class="isOpen ? 'flex' : 'hidden'"
      data-test="metrics-body"
    >
      <div
        v-for="stat in stats"
        :key="stat.key"
        class="flex items-center gap-2"
        :title="stat.hint"
      >
        <Icon :icon="stat.icon" class="size-4 text-n-slate-10" />
        <dt class="text-xs text-n-slate-11">{{ stat.label }}</dt>
        <dd
          class="text-sm font-medium tabular-nums mb-0"
          :class="stat.muted ? 'text-n-slate-10' : 'text-n-slate-12'"
        >
          {{ stat.value }}
        </dd>
      </div>
      <div
        class="flex items-center gap-2"
        :title="t('CRM_FUNNELS.METRICS.BOTTLENECK_HINT')"
      >
        <Icon icon="i-lucide-hourglass" class="size-4 text-n-slate-10" />
        <dt class="text-xs text-n-slate-11">
          {{ t('CRM_FUNNELS.METRICS.BOTTLENECK') }}
        </dt>
        <dd
          v-if="bottleneck"
          class="flex items-center gap-1.5 text-sm font-medium text-n-slate-12 mb-0"
        >
          <span
            class="size-2 rounded-full flex-shrink-0"
            :style="{ backgroundColor: bottleneck.color }"
          />
          {{ bottleneck.name }}
        </dd>
        <dd v-else class="text-sm text-n-slate-10 mb-0">{{ noData }}</dd>
      </div>
    </dl>
    <div
      role="group"
      class="items-center gap-1 ms-auto md:flex"
      :class="isOpen ? 'flex' : 'hidden'"
      data-test="metrics-period"
      :aria-label="t('CRM_FUNNELS.METRICS.PERIOD_LABEL')"
    >
      <button
        v-for="days in METRIC_PERIODS"
        :key="days"
        type="button"
        class="h-7 px-2.5 text-xs rounded-lg transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-9"
        :class="
          period === days
            ? 'bg-n-alpha-2 text-n-slate-12 font-medium'
            : 'text-n-slate-11 hover:bg-n-alpha-2'
        "
        :aria-pressed="period === days ? 'true' : 'false'"
        @click="period = days"
      >
        {{ t('CRM_FUNNELS.METRICS.PERIOD', { days }) }}
      </button>
    </div>
  </section>
</template>
