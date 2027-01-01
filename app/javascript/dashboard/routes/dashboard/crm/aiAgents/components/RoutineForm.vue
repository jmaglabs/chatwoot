<script setup>
import { computed, reactive } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { hourLabel, weekdayName } from '../deliveryHelpers';

// Creates or changes one routine.
const props = defineProps({
  routine: { type: Object, required: true },
  agents: { type: Array, required: true },
  // The general agent is only for administrators.
  generalAllowed: { type: Boolean, default: false },
  generalAgentOn: { type: Boolean, default: false },
  isSaving: { type: Boolean, default: false },
});
const emit = defineEmits(['save', 'cancel']);

const { t, locale } = useI18n();

const FIELDS = [
  'title',
  'request',
  'agent_id',
  'frequency',
  'weekday',
  'month_day',
  'hour',
  'enabled',
];
const FREQUENCIES = ['daily', 'weekdays', 'weekly', 'monthly'];
const HOURS = Array.from({ length: 24 }, (_, hour) => hour);
const MONTH_DAYS = Array.from({ length: 28 }, (_, index) => index + 1);
const WEEKDAYS = [1, 2, 3, 4, 5, 6, 0];

const form = reactive(
  Object.fromEntries(FIELDS.map(field => [field, props.routine[field]]))
);

const canSave = computed(() => form.title.trim() && form.request.trim());
const frequencyLabel = value =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CRM_AI_ROUTINES.FORM.FREQUENCIES.${value.toUpperCase()}`);

const submit = () => {
  if (!canSave.value) return;
  emit('save', { id: props.routine.id, ...form });
};
</script>

<template>
  <form
    class="flex flex-col min-w-0 gap-3 p-4 m-0 rounded-xl outline outline-1 -outline-offset-1 outline-n-strong bg-n-solid-1"
    data-testid="routine-form"
    @submit.prevent="submit"
  >
    <h2 class="mb-0 text-sm font-medium text-n-slate-12">
      {{
        routine.id
          ? t('CRM_AI_ROUTINES.FORM.EDIT')
          : t('CRM_AI_ROUTINES.FORM.NEW')
      }}
    </h2>
    <label class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11">
      {{ t('CRM_AI_ROUTINES.FORM.TITLE') }}
      <input
        v-model="form.title"
        type="text"
        class="!mb-0"
        maxlength="120"
        :placeholder="t('CRM_AI_ROUTINES.FORM.TITLE_PLACEHOLDER')"
        data-testid="routine-title"
      />
    </label>
    <label class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11">
      {{ t('CRM_AI_ROUTINES.FORM.AGENT') }}
      <select v-model="form.agent_id" class="!mb-0" data-testid="routine-agent">
        <option v-if="generalAllowed" :value="null">
          {{ t('CRM_AI_ROUTINES.GENERAL_AGENT') }}
        </option>
        <option v-for="agent in agents" :key="agent.id" :value="agent.id">
          {{ agent.name }}
        </option>
      </select>
    </label>
    <p
      v-if="form.agent_id === null && !generalAgentOn"
      class="mb-0 text-xs break-words text-n-amber-11"
      data-testid="routine-general-off"
    >
      {{ t('CRM_AI_ROUTINES.GENERAL_OFF') }}
    </p>
    <label class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11">
      {{ t('CRM_AI_ROUTINES.FORM.REQUEST') }}
      <textarea
        v-model="form.request"
        rows="4"
        class="!mb-0"
        maxlength="2000"
        :placeholder="t('CRM_AI_ROUTINES.FORM.REQUEST_PLACEHOLDER')"
        data-testid="routine-request"
      />
    </label>
    <div class="grid grid-cols-1 gap-3 sm:grid-cols-3">
      <label class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11">
        {{ t('CRM_AI_ROUTINES.FORM.FREQUENCY') }}
        <select
          v-model="form.frequency"
          class="!mb-0"
          data-testid="routine-frequency"
        >
          <option v-for="value in FREQUENCIES" :key="value" :value="value">
            {{ frequencyLabel(value) }}
          </option>
        </select>
      </label>
      <label
        v-if="form.frequency === 'weekly'"
        class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11"
      >
        {{ t('CRM_AI_ROUTINES.FORM.WEEKDAY') }}
        <select
          v-model="form.weekday"
          class="!mb-0"
          data-testid="routine-weekday"
        >
          <option v-for="day in WEEKDAYS" :key="day" :value="day">
            {{ weekdayName(day, locale) }}
          </option>
        </select>
      </label>
      <label
        v-if="form.frequency === 'monthly'"
        class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11"
      >
        {{ t('CRM_AI_ROUTINES.FORM.MONTH_DAY') }}
        <select
          v-model="form.month_day"
          class="!mb-0"
          data-testid="routine-month-day"
        >
          <option v-for="day in MONTH_DAYS" :key="day" :value="day">
            {{ day }}
          </option>
        </select>
      </label>
      <label class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11">
        {{ t('CRM_AI_ROUTINES.FORM.HOUR') }}
        <select v-model="form.hour" class="!mb-0" data-testid="routine-hour">
          <option v-for="hour in HOURS" :key="hour" :value="hour">
            {{ hourLabel(hour) }}
          </option>
        </select>
      </label>
    </div>
    <label class="flex items-center gap-2 text-sm text-n-slate-12">
      <input
        v-model="form.enabled"
        type="checkbox"
        class="!m-0"
        data-testid="routine-enabled"
      />
      {{ t('CRM_AI_ROUTINES.FORM.ENABLED') }}
    </label>
    <p class="mb-0 text-xs break-words text-n-slate-11">
      {{ t('CRM_AI_ROUTINES.COST') }}
    </p>
    <div class="flex flex-wrap gap-2">
      <Button
        :label="t('CRM_AI_ROUTINES.FORM.SAVE')"
        size="sm"
        type="submit"
        data-testid="routine-save"
        :is-loading="isSaving"
        :disabled="!canSave || isSaving"
      />
      <Button
        :label="t('CRM_AI_ROUTINES.FORM.CANCEL')"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        @click="emit('cancel')"
      />
    </div>
  </form>
</template>
