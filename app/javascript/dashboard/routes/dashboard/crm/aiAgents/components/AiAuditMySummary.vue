<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmEmptyState from '../../components/CrmEmptyState.vue';
import AiAuditAgentCard from './AiAuditAgentCard.vue';
import AiAuditDayPicker from './AiAuditDayPicker.vue';
import AiAuditScore from './AiAuditScore.vue';

// What an attendant sees: only their own score, criteria and tips of a day,
// and only when the administrator turned on "cada atendente vê o próprio
// resumo".
const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const DAY_FORMAT = /^\d{4}-\d{2}-\d{2}$/;
const summary = ref(null);
const isLoading = ref(true);
const hasError = ref(false);

const day = computed(() =>
  DAY_FORMAT.test(route.query?.dia || '') ? route.query.dia : ''
);

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiAuditAPI.mySummary({ date: day.value });
    summary.value = data;
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};
watch(day, load, { immediate: true });

const openDay = value =>
  router.replace({ query: { ...route.query, dia: value || undefined } });

const me = computed(() => summary.value?.agents?.[0] || null);
</script>

<template>
  <div class="flex flex-col min-w-0 gap-4" data-testid="audit-my-summary">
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
      v-else-if="!summary?.shared"
      data-testid="audit-my-not-shared"
      icon="i-lucide-lock"
      :title="t('CRM_AI_AUDIT.MINE.NOT_SHARED')"
      :hint="t('CRM_AI_AUDIT.MINE.NOT_SHARED_HINT')"
    />
    <template v-else>
      <AiAuditDayPicker
        :days="summary.days"
        :model-value="day || summary.date"
        @update:model-value="openDay"
      />
      <CrmEmptyState
        v-if="!me"
        data-testid="audit-my-empty"
        icon="i-lucide-clipboard-check"
        :title="t('CRM_AI_AUDIT.MINE.EMPTY')"
        :hint="t('CRM_AI_AUDIT.MINE.EMPTY_HINT')"
      />
      <template v-else>
        <ul class="flex flex-col m-0 list-none">
          <AiAuditAgentCard :agent="me" />
        </ul>
        <section v-if="summary.criteria.length" class="flex flex-col gap-2">
          <h2 class="mb-0 text-base font-medium text-n-slate-12">
            {{ t('CRM_AI_AUDIT.REPORT.BY_CRITERION') }}
          </h2>
          <ul
            class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
          >
            <li
              v-for="row in summary.criteria"
              :key="row.id"
              class="flex items-start min-w-0 gap-2 px-4 py-3"
            >
              <span
                class="flex-1 min-w-0 text-sm break-words text-n-slate-12"
                >{{ row.name }}</span
              >
              <AiAuditScore :score="row.score" />
            </li>
          </ul>
        </section>
      </template>
    </template>
  </div>
</template>
