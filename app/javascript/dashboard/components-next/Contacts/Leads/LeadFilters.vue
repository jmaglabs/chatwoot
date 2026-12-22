<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import { LEAD_NEXT_STEPS, LEAD_ORIGINS } from './lead';

// Origin and next step of the leads list, and a shortcut to the leads whose
// next step is late.
defineProps({
  overdue: { type: Number, default: 0 },
});

const origin = defineModel('origin', { type: String, default: '' });
const nextStep = defineModel('nextStep', { type: String, default: '' });

const { t } = useI18n();

const options = (values, key) => [
  { value: '', label: t(`CRM_LEADS.FILTERS.${key}.ALL`) },
  ...values.map(value => ({
    value,
    label: t(`CRM_LEADS.FILTERS.${key}.${value.toUpperCase()}`),
  })),
];
const originOptions = computed(() => options(LEAD_ORIGINS, 'ORIGIN'));
const nextStepOptions = computed(() => options(LEAD_NEXT_STEPS, 'NEXT_STEP'));
</script>

<template>
  <div class="flex flex-wrap items-center gap-2">
    <Select
      v-model="origin"
      :options="originOptions"
      :aria-label="t('CRM_LEADS.FILTERS.ORIGIN.LABEL')"
      data-testid="lead-filter-origin"
    />
    <Select
      v-model="nextStep"
      :options="nextStepOptions"
      :aria-label="t('CRM_LEADS.FILTERS.NEXT_STEP.LABEL')"
      data-testid="lead-filter-next-step"
    />
    <Button
      v-if="overdue && !nextStep"
      :label="t('CRM_LEADS.FILTERS.OVERDUE_CHIP', { count: overdue }, overdue)"
      icon="i-lucide-alarm-clock"
      size="sm"
      color="amber"
      variant="faded"
      type="button"
      data-testid="lead-filter-overdue"
      @click="nextStep = 'overdue'"
    />
  </div>
</template>
