<script setup>
import { computed, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import {
  centsToInput,
  monthLabel,
  parseCount,
  parseMoneyToCents,
} from '../helpers';

// Create or edit one monthly goal (administrators). A new goal comes with the
// month and funnel on screen, or with the row the user clicked. Editing only
// changes the target: seller, funnel and metric define which goal it is.
const props = defineProps({
  month: { type: String, required: true },
  funnels: { type: Array, default: () => [] },
  agents: { type: Array, default: () => [] },
  // { id, user_id, funnel_id, metric, target } when editing.
  goal: { type: Object, default: null },
  // Prefill of a new goal: { user_id, funnel_id, metric }.
  defaults: { type: Object, default: () => ({}) },
  isSaving: { type: Boolean, default: false },
  errorMessage: { type: String, default: '' },
});

const emit = defineEmits(['submit', 'cancel']);

const { t, locale } = useI18n();

// Select values are strings; '' is "Equipe toda" / "Todos os funis".
const TEAM = 'team';
const ALL = 'all';
const source = props.goal || props.defaults;
const initialMetric = source.metric || 'won_count';

const form = reactive({
  userId: source.user_id ? String(source.user_id) : TEAM,
  funnelId: source.funnel_id ? String(source.funnel_id) : ALL,
  metric: initialMetric,
  target:
    props.goal && initialMetric === 'won_value'
      ? centsToInput(props.goal.target, locale.value)
      : String(props.goal?.target ?? ''),
});

const submitted = ref(false);
const isEditing = computed(() => Boolean(props.goal));
const isValue = computed(() => form.metric === 'won_value');

const targetNumber = computed(() =>
  isValue.value ? parseMoneyToCents(form.target) : parseCount(form.target)
);

const targetError = computed(() => {
  if (!submitted.value) return '';
  const value = targetNumber.value;
  return Number.isNaN(value) || !value || value <= 0
    ? t('CRM_GOALS.FORM.TARGET_INVALID')
    : '';
});

const sellerOptions = computed(() => {
  const options = props.agents.map(agent => ({
    value: String(agent.id),
    label: agent.available_name || agent.name,
  }));
  return [{ value: TEAM, label: t('CRM_GOALS.TEAM') }, ...options];
});

const funnelOptions = computed(() => [
  { value: ALL, label: t('CRM_GOALS.ALL_FUNNELS') },
  ...props.funnels.map(funnel => ({
    value: String(funnel.id),
    label: funnel.name,
  })),
]);

const metricOptions = computed(() => [
  { value: 'won_count', label: t('CRM_GOALS.METRICS.WON_COUNT') },
  { value: 'won_value', label: t('CRM_GOALS.METRICS.WON_VALUE') },
]);

const heading = computed(() => {
  const month = monthLabel(props.month, locale.value);
  return isEditing.value
    ? t('CRM_GOALS.FORM.TITLE_EDIT', { month })
    : t('CRM_GOALS.FORM.TITLE_NEW', { month });
});

const onSubmit = () => {
  submitted.value = true;
  if (targetError.value) return;
  if (isEditing.value) {
    emit('submit', { target: targetNumber.value });
    return;
  }
  emit('submit', {
    month: props.month,
    user_id: form.userId === TEAM ? null : Number(form.userId),
    funnel_id: form.funnelId === ALL ? null : Number(form.funnelId),
    metric: form.metric,
    target: targetNumber.value,
  });
};
</script>

<template>
  <form
    data-testid="crm-goal-form"
    class="flex flex-col gap-4 p-4 border rounded-xl border-n-weak bg-n-solid-1"
    novalidate
    @submit.prevent="onSubmit"
  >
    <h3 class="m-0 text-base font-medium break-words text-n-slate-12">
      {{ heading }}
    </h3>

    <div class="grid gap-4 sm:grid-cols-3">
      <label class="flex flex-col min-w-0 gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_GOALS.FORM.SELLER_LABEL') }}
        </span>
        <Select
          v-model="form.userId"
          data-testid="crm-goal-seller"
          class="!w-full [&>select]:w-full"
          :options="sellerOptions"
          :disabled="isSaving || isEditing"
        />
      </label>
      <label class="flex flex-col min-w-0 gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_GOALS.FORM.FUNNEL_LABEL') }}
        </span>
        <Select
          v-model="form.funnelId"
          data-testid="crm-goal-funnel"
          class="!w-full [&>select]:w-full"
          :options="funnelOptions"
          :disabled="isSaving || isEditing"
        />
      </label>
      <label class="flex flex-col min-w-0 gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_GOALS.FORM.METRIC_LABEL') }}
        </span>
        <Select
          v-model="form.metric"
          data-testid="crm-goal-metric"
          class="!w-full [&>select]:w-full"
          :options="metricOptions"
          :disabled="isSaving || isEditing"
        />
      </label>
    </div>

    <p v-if="isEditing" class="m-0 text-xs text-n-slate-11">
      {{ t('CRM_GOALS.FORM.LOCKED_HINT') }}
    </p>

    <Input
      id="crm-goal-target"
      v-model="form.target"
      class="sm:max-w-xs"
      inputmode="decimal"
      :label="
        isValue
          ? t('CRM_GOALS.FORM.TARGET_VALUE_LABEL')
          : t('CRM_GOALS.FORM.TARGET_COUNT_LABEL')
      "
      :placeholder="
        isValue
          ? t('CRM_GOALS.FORM.TARGET_VALUE_PLACEHOLDER')
          : t('CRM_GOALS.FORM.TARGET_COUNT_PLACEHOLDER')
      "
      :message="targetError"
      :message-type="targetError ? 'error' : 'info'"
      :disabled="isSaving"
    />

    <p v-if="errorMessage" role="alert" class="mb-0 text-sm text-n-ruby-11">
      {{ errorMessage }}
    </p>

    <div class="flex flex-wrap items-center gap-2">
      <Button
        type="submit"
        :label="
          isEditing
            ? t('CRM_GOALS.FORM.SUBMIT_SAVE')
            : t('CRM_GOALS.FORM.SUBMIT_CREATE')
        "
        :is-loading="isSaving"
        :disabled="isSaving"
      />
      <Button
        type="button"
        color="slate"
        variant="faded"
        :label="t('CRM_GOALS.FORM.CANCEL')"
        :disabled="isSaving"
        @click="emit('cancel')"
      />
    </div>
  </form>
</template>
