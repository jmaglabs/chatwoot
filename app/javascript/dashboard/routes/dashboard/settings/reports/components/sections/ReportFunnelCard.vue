<script setup>
// One funnel in the Sales report: its numbers in the period and the cards of
// each stage right now, as bars measured against the fullest stage.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { ROUTES as FUNNEL_ROUTES } from '../../../../crm/funnels/helpers/constants';
import { formatReportDuration } from '../../helpers/reportDurations';
import { formatReportPercent } from '../../helpers/reportNumbers';

const props = defineProps({
  funnel: { type: Object, required: true },
});

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();

const percent = rate => formatReportPercent(rate, locale.value);
const empty = t('REPORT_SECTIONS.DURATION.EMPTY');

const metrics = computed(() => [
  {
    key: 'created',
    label: t('REPORT_SECTIONS.SALES.FUNNELS.CREATED'),
    value: props.funnel.created,
  },
  {
    key: 'open',
    label: t('REPORT_SECTIONS.SALES.FUNNELS.OPEN'),
    value: props.funnel.open,
  },
  {
    key: 'won',
    label: t('REPORT_SECTIONS.SALES.FUNNELS.WON'),
    value: props.funnel.won,
  },
  {
    key: 'lost',
    label: t('REPORT_SECTIONS.SALES.FUNNELS.LOST'),
    value: props.funnel.lost,
  },
  {
    key: 'win_rate',
    label: t('REPORT_SECTIONS.SALES.FUNNELS.WIN_RATE'),
    value: percent(props.funnel.win_rate) ?? empty,
  },
]);

const fullest = computed(() =>
  Math.max(1, ...props.funnel.stages.map(stage => stage.count))
);

const stageNote = stage => {
  const parts = [];
  const rate = percent(stage.conversion_rate);
  if (rate) parts.push(t('REPORT_SECTIONS.SALES.FUNNELS.ADVANCE', { rate }));
  if (stage.avg_time_in_stage) {
    parts.push(
      t('REPORT_SECTIONS.SALES.FUNNELS.AVG_IN_STAGE', {
        time: formatReportDuration(stage.avg_time_in_stage, t),
      })
    );
  }
  return parts.join(' · ');
};

const boardRoute = computed(() =>
  accountScopedRoute(FUNNEL_ROUTES.BOARD, { funnelId: props.funnel.id })
);
</script>

<template>
  <article
    class="flex flex-col min-w-0 gap-4 p-4 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
    data-testid="funnel-card"
  >
    <header
      class="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1"
    >
      <h3 class="mb-0 text-base font-medium break-words text-n-slate-12">
        {{ funnel.name }}
      </h3>
      <RouterLink
        :to="boardRoute"
        class="text-sm font-medium no-underline text-n-blue-11 hover:underline"
      >
        {{ t('REPORT_SECTIONS.SALES.FUNNELS.OPEN_FUNNEL') }}
      </RouterLink>
    </header>

    <dl class="grid grid-cols-2 gap-3 m-0 sm:grid-cols-5">
      <div
        v-for="metric in metrics"
        :key="metric.key"
        class="flex flex-col min-w-0"
      >
        <dt class="text-xs break-words text-n-slate-11">{{ metric.label }}</dt>
        <dd class="m-0 font-medium tabular-nums text-n-slate-12">
          {{ metric.value }}
        </dd>
      </div>
    </dl>

    <div class="flex flex-col gap-2">
      <h4 class="mb-0 text-sm font-medium break-words text-n-slate-11">
        {{ t('REPORT_SECTIONS.SALES.FUNNELS.STAGES') }}
      </h4>
      <ol class="flex flex-col gap-3 p-0 m-0 list-none">
        <li
          v-for="stage in funnel.stages"
          :key="stage.id"
          class="flex flex-col min-w-0 gap-1"
          data-testid="funnel-stage"
        >
          <div class="flex items-start justify-between min-w-0 gap-3">
            <span
              class="flex flex-wrap items-center min-w-0 text-sm gap-x-2 gap-y-0.5 text-n-slate-12"
            >
              <span class="break-words">{{ stage.name }}</span>
              <span
                v-if="stage.id === funnel.bottleneck_stage_id"
                class="px-1.5 text-xs rounded-md whitespace-nowrap bg-n-amber-3 text-n-amber-11"
                data-testid="funnel-bottleneck"
              >
                {{ t('REPORT_SECTIONS.SALES.FUNNELS.BOTTLENECK') }}
              </span>
            </span>
            <span
              class="flex-shrink-0 text-sm font-medium tabular-nums text-n-slate-12"
            >
              {{ stage.count }}
            </span>
          </div>
          <div class="h-2 overflow-hidden rounded-full bg-n-alpha-2">
            <div
              class="h-full rounded-full"
              :style="{
                width: `${(stage.count / fullest) * 100}%`,
                backgroundColor: stage.color,
              }"
            />
          </div>
          <span
            v-if="stageNote(stage)"
            class="text-xs break-words text-n-slate-11"
          >
            {{ stageNote(stage) }}
          </span>
        </li>
      </ol>
    </div>
  </article>
</template>
