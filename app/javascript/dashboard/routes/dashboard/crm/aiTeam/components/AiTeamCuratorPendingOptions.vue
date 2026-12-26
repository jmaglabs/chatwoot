<script setup>
import { useI18n } from 'vue-i18n';
import { formatUsd } from '../../../settings/crmAi/helpers';
import { FIELD_CLASS } from '../../aiAgents/audit';
import {
  modelLabel,
  optionKey,
  statusLabel,
} from '../../attendance/pendingAnalysis';

// What only "Procurar pendências" asks: which conversations by status, whether
// to read again the ones already analysed, and which AI, with what each costs
// (without total_cents, the cost is the one of the whole reading, shown below).
defineProps({
  options: { type: Array, default: () => [] },
  disabled: { type: Boolean, default: false },
});
const statuses = defineModel('statuses', { type: Array, required: true });
const again = defineModel('again', { type: Boolean, required: true });
const model = defineModel('model', { type: String, required: true });

const STATUSES = ['open', 'pending', 'snoozed'];
const { t, locale } = useI18n();
</script>

<template>
  <fieldset
    class="flex flex-col min-w-0 gap-3 p-3 m-0 border rounded-lg border-n-weak"
    data-testid="ai-team-curator-pending-options"
    :disabled="disabled"
  >
    <legend class="px-1 text-xs text-n-slate-11">
      {{ t('CRM_AI_TEAM.CURATOR.PENDING_READING.OPTIONS') }}
    </legend>
    <div
      class="flex flex-wrap gap-x-4 gap-y-2"
      role="group"
      :aria-label="t('CRM_PENDING_ANALYSIS.DIALOG.STATUSES')"
    >
      <label
        v-for="status in STATUSES"
        :key="status"
        class="flex items-center gap-2 mb-0 text-sm cursor-pointer text-n-slate-12"
      >
        <input
          v-model="statuses"
          type="checkbox"
          class="m-0 shrink-0"
          :value="status"
          :data-testid="`ai-team-curator-status-${status}`"
        />
        {{ statusLabel(t, status) }}
      </label>
    </div>
    <label
      class="flex items-start min-w-0 gap-2 mb-0 text-sm cursor-pointer text-n-slate-12"
    >
      <input
        v-model="again"
        type="checkbox"
        class="mt-0.5 mb-0 mx-0 shrink-0"
        data-testid="ai-team-curator-again"
      />
      <span class="min-w-0 break-words">
        {{ t('CRM_PENDING_ANALYSIS.DIALOG.AGAIN') }}
        <span class="block text-xs text-n-slate-11">
          {{ t('CRM_PENDING_ANALYSIS.DIALOG.AGAIN_HINT') }}
        </span>
      </span>
    </label>
    <label
      v-if="options.length"
      class="flex flex-col min-w-0 gap-1 mb-0 text-xs text-n-slate-11"
    >
      {{
        options[0].total_cents === undefined
          ? t('CRM_AI_TEAM.CURATOR.PENDING_READING.MODEL')
          : t('CRM_PENDING_ANALYSIS.DIALOG.MODEL')
      }}
      <select
        v-model="model"
        class="ltr:pr-6 rtl:pl-6"
        :class="FIELD_CLASS"
        data-testid="ai-team-curator-model"
      >
        <option
          v-for="option in options"
          :key="optionKey(option)"
          :value="optionKey(option)"
        >
          {{
            option.total_cents === undefined
              ? modelLabel(option)
              : t('CRM_PENDING_ANALYSIS.DIALOG.MODEL_OPTION', {
                  model: modelLabel(option),
                  cost: formatUsd(option.total_cents, locale),
                })
          }}
        </option>
      </select>
    </label>
  </fieldset>
</template>
