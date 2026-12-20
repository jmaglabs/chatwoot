<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmEmptyState from '../../components/CrmEmptyState.vue';
import ReportDailyChart from '../../../settings/reports/components/sections/ReportDailyChart.vue';
import AiAuditScore from './AiAuditScore.vue';
import { EVOLUTION_PERIODS, dayText, scoreText } from '../audit';

// Evolução: the score of each day of the period, overall and split into
// people and AI, so the team sees if the service gets better.
const { t, locale } = useI18n();

const days = ref(30);
const rows = ref([]);
const isLoading = ref(true);
const hasError = ref(false);

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiAuditAPI.evolution(days.value);
    rows.value = data.days || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};
watch(days, load, { immediate: true });

const series = computed(() => [
  {
    id: 'overall',
    label: t('CRM_AI_AUDIT.EVOLUTION.OVERALL'),
    color: 'rgb(var(--teal-9))',
  },
  {
    id: 'human',
    label: t('CRM_AI_AUDIT.EVOLUTION.HUMAN'),
    color: 'rgb(var(--blue-9))',
  },
  {
    id: 'ai',
    label: t('CRM_AI_AUDIT.EVOLUTION.AI'),
    color: 'rgb(var(--violet-9))',
  },
]);
const formatValue = value => scoreText(value, locale.value);
const periodLabel = period => t('CRM_AI_AUDIT.EVOLUTION.PERIOD', { n: period });
const recentFirst = computed(() => [...rows.value].reverse());
</script>

<template>
  <div class="flex flex-col min-w-0 gap-4" data-testid="audit-evolution">
    <div class="flex flex-wrap gap-2" role="group">
      <Button
        v-for="period in EVOLUTION_PERIODS"
        :key="period"
        :data-testid="`audit-period-${period}`"
        :label="periodLabel(period)"
        :variant="days === period ? 'solid' : 'faded'"
        :color="days === period ? 'blue' : 'slate'"
        size="sm"
        type="button"
        :aria-pressed="days === period"
        @click="days = period"
      />
    </div>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_AUDIT.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_AUDIT.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <CrmEmptyState
      v-else-if="!rows.length"
      data-testid="audit-evolution-empty"
      icon="i-lucide-chart-line"
      :title="t('CRM_AI_AUDIT.EVOLUTION.EMPTY')"
      :hint="t('CRM_AI_AUDIT.EVOLUTION.EMPTY_HINT')"
    />
    <template v-else>
      <ReportDailyChart
        :title="t('CRM_AI_AUDIT.EVOLUTION.CHART')"
        :series="series"
        :daily="rows"
        :format-value="formatValue"
      />
      <div class="overflow-x-auto border rounded-xl border-n-weak">
        <table class="w-full text-sm min-w-[18rem]">
          <thead>
            <tr class="text-xs text-start text-n-slate-11">
              <th class="px-3 py-2 font-normal text-start">
                {{ t('CRM_AI_AUDIT.EVOLUTION.DAY') }}
              </th>
              <th class="px-3 py-2 font-normal text-start">
                {{ t('CRM_AI_AUDIT.EVOLUTION.OVERALL') }}
              </th>
              <th class="px-3 py-2 font-normal text-start">
                {{ t('CRM_AI_AUDIT.EVOLUTION.HUMAN') }}
              </th>
              <th class="px-3 py-2 font-normal text-start">
                {{ t('CRM_AI_AUDIT.EVOLUTION.AI') }}
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="row in recentFirst"
              :key="row.date"
              data-testid="audit-evolution-row"
              class="border-t border-n-weak"
            >
              <td class="px-3 py-2 whitespace-nowrap text-n-slate-12">
                {{ dayText(row.date, locale) }}
              </td>
              <td class="px-3 py-2"><AiAuditScore :score="row.overall" /></td>
              <td class="px-3 py-2"><AiAuditScore :score="row.human" /></td>
              <td class="px-3 py-2"><AiAuditScore :score="row.ai" /></td>
            </tr>
          </tbody>
        </table>
      </div>
    </template>
  </div>
</template>
