<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { formatUsd } from '../../../settings/crmAi/helpers';

// "Geral" of the Curador, Auditor e Treinador: its two switches (Aprender and
// Avaliar), what it does with what it learns (ask for approval or save alone,
// the autonomy) and "Leitura das conversas", the one place that says how much it
// reads: when, one limit for everything (all the conversations, the default,
// or at most N in each reading), from what amount a request asks for a
// confirmation and the cost of a day (estimated, and the last daily round).
// It writes in the form of the dialog, whose Salvar saves all the tabs.
const props = defineProps({
  learning: { type: Object, required: true },
  hasPartner: { type: Boolean, default: false },
  // The limit or the amount cannot be saved.
  invalid: { type: Boolean, default: false },
  limitValid: { type: Boolean, default: true },
  // Avaliar is on with no active criterion.
  needsCriteria: { type: Boolean, default: false },
  showsDailyCost: { type: Boolean, default: false },
  autonomies: { type: Array, default: () => [] },
});
const form = defineModel({ type: Object, required: true });

const { t, locale } = useI18n();

// What a day of reading costs: the estimate (the account's average, up to the
// limit) and the last daily round, as the API sends them.
const daily = computed(() => props.learning.daily || null);
// Avaliar rates every day while it is on, even with Aprender only on request.
const onDemandHelp = computed(() =>
  props.hasPartner && form.value.partner_enabled
    ? t('CRM_AI_TEAM.CURATOR.ON_DEMAND_HELP_EVALUATE')
    : t('CRM_AI_TEAM.CURATOR.ON_DEMAND_HELP')
);
const SCHEDULES = {
  resolve: {
    label: 'CRM_AI_TEAM.CURATOR.RESOLVE',
    help: 'CRM_AI_TEAM.CURATOR.RESOLVE_HELP',
  },
  daily: {
    label: 'CRM_AI_TEAM.CURATOR.DAILY',
    help: 'CRM_AI_TEAM.CURATOR.DAILY_HELP',
  },
  on_demand: { label: 'CRM_AI_TEAM.CURATOR.ON_DEMAND' },
};
const scheduleLabel = value =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t((SCHEDULES[value] || SCHEDULES.on_demand).label);
const scheduleHelp = value => {
  const key = (SCHEDULES[value] || SCHEDULES.on_demand).help;
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return key ? t(key) : onDemandHelp.value;
};
// What it does with what it learns, when the agent may also save alone.
const saveModes = computed(() =>
  props.autonomies.includes('auto')
    ? [
        {
          value: 'suggest',
          label: t('CRM_AI_TEAM.CURATOR.SAVE_ASK'),
          help: t('CRM_AI_TEAM.CURATOR.SAVE_ASK_HELP'),
        },
        {
          value: 'auto',
          label: t('CRM_AI_TEAM.CURATOR.SAVE_ALONE'),
          help: t('CRM_AI_TEAM.CURATOR.SAVE_ALONE_HELP'),
        },
      ]
    : []
);
// Learning on resolve costs per conversation, not per day.
const perResolved = computed(() =>
  form.value.learning_schedule === 'resolve'
    ? daily.value?.per_conversation_cents || 0
    : 0
);
// Why the last round left conversations of the day out, or '' when it read all.
const STOPPED_KEYS = {
  unauthorized: 'CRM_AI_TEAM.CURATOR.STOPPED.UNAUTHORIZED',
  payment_required: 'CRM_AI_TEAM.CURATOR.STOPPED.PAYMENT_REQUIRED',
  no_answer: 'CRM_AI_TEAM.CURATOR.STOPPED.NO_ANSWER',
  budget: 'CRM_AI_TEAM.CURATOR.STOPPED.BUDGET',
  disabled: 'CRM_AI_TEAM.CURATOR.STOPPED.DISABLED',
  provider: 'CRM_AI_TEAM.CURATOR.STOPPED.PROVIDER',
  daily_limit: 'CRM_AI_TEAM.CURATOR.STOPPED.DAILY_LIMIT',
  error: 'CRM_AI_TEAM.CURATOR.STOPPED.ERROR',
};
const roundStopped = computed(() => {
  const key = STOPPED_KEYS[daily.value?.last_round?.stopped];
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return key ? t(key) : '';
});
const money = cents => formatUsd(cents, locale.value);
const roundDate = value =>
  value
    ? new Date(value).toLocaleDateString(locale.value.replace('_', '-'))
    : '';
// The switches wait for the Salvar, like all the rest.
const parts = computed(() =>
  [
    {
      field: 'enabled',
      label: t('CRM_AI_TEAM.CURATOR.LEARN'),
      help: t('CRM_AI_TEAM.CURATOR.LEARN_SHORT'),
      switchLabel: t('CRM_AI_TEAM.CURATOR.LEARN_SWITCH'),
    },
    props.hasPartner && {
      field: 'partner_enabled',
      label: t('CRM_AI_TEAM.CURATOR.EVALUATE'),
      help: t('CRM_AI_TEAM.CURATOR.EVALUATE_SHORT'),
      switchLabel: t('CRM_AI_TEAM.CURATOR.EVALUATE_SWITCH'),
    },
  ].filter(Boolean)
);
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-4"
    data-testid="ai-team-curator-setup"
  >
    <ul class="flex flex-col min-w-0 gap-3 p-0 m-0 list-none">
      <li
        v-for="part in parts"
        :key="part.field"
        class="flex items-start min-w-0 gap-3"
      >
        <Switch
          v-model="form[part.field]"
          class="mt-0.5 shrink-0"
          :aria-label="part.switchLabel"
          :data-testid="`ai-team-curator-switch-${part.field}`"
        />
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="text-sm font-medium break-words text-n-slate-12">
            {{ part.label }}
          </span>
          <span class="text-xs break-words text-n-slate-11">
            {{ part.help }}
          </span>
          <span
            v-if="part.field === 'partner_enabled' && needsCriteria"
            role="alert"
            class="text-xs break-words text-n-ruby-11"
            data-testid="ai-team-curator-needs-criteria"
          >
            {{ t('CRM_AI_TEAM.CURATOR.NEEDS_CRITERIA') }}
          </span>
        </span>
      </li>
    </ul>
    <fieldset
      v-if="saveModes.length"
      class="flex flex-col min-w-0 gap-3 p-0 m-0 border-0"
      data-testid="ai-team-curator-save-mode"
    >
      <legend class="mb-1 text-sm font-medium break-words text-n-slate-12">
        {{ t('CRM_AI_TEAM.CURATOR.SAVE_MODE') }}
      </legend>
      <label
        v-for="mode in saveModes"
        :key="mode.value"
        class="flex items-start gap-2 text-sm text-n-slate-12"
      >
        <input
          v-model="form.autonomy"
          type="radio"
          class="mt-1"
          name="curator-save-mode"
          :value="mode.value"
          :data-testid="`ai-team-curator-save-mode-${mode.value}`"
        />
        <span class="flex flex-col min-w-0 break-words">
          {{ mode.label }}
          <span class="text-xs text-n-slate-11">{{ mode.help }}</span>
        </span>
      </label>
    </fieldset>
    <div class="border-t border-n-weak" aria-hidden="true" />
    <div class="flex flex-col gap-1" data-testid="ai-team-curator-reading">
      <h4 class="m-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_TEAM.CURATOR.READING') }}
      </h4>
      <p class="m-0 text-xs break-words text-n-slate-11">
        {{
          hasPartner
            ? t('CRM_AI_TEAM.CURATOR.READING_HELP')
            : t('CRM_AI_TEAM.CURATOR.READING_HELP_LEARN')
        }}
      </p>
    </div>
    <fieldset class="flex flex-col min-w-0 gap-3 p-0 m-0 border-0">
      <legend class="mb-1 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_TEAM.CURATOR.SCHEDULE') }}
      </legend>
      <label
        v-for="value in learning.schedules"
        :key="value"
        class="flex items-start gap-2 text-sm text-n-slate-12"
      >
        <input
          v-model="form.learning_schedule"
          type="radio"
          class="mt-1"
          name="learning-schedule"
          :value="value"
          :data-testid="`ai-team-curator-schedule-${value}`"
        />
        <span class="flex flex-col min-w-0 break-words">
          {{ scheduleLabel(value) }}
          <span class="text-xs text-n-slate-11">
            {{ scheduleHelp(value) }}
          </span>
        </span>
      </label>
      <fieldset
        class="flex flex-col min-w-0 gap-2 p-0 m-0 border-0"
        data-testid="ai-team-curator-daily-mode"
      >
        <legend class="mb-1 text-sm font-medium break-words text-n-slate-12">
          {{ t('CRM_AI_TEAM.CURATOR.DAILY_LIMIT') }}
        </legend>
        <label class="flex items-start gap-2 text-sm text-n-slate-12">
          <input
            v-model="form.learning_all"
            type="radio"
            class="mt-1"
            name="learning-daily-mode"
            :value="true"
            data-testid="ai-team-curator-daily-all"
          />
          <span class="min-w-0 break-words">
            {{ t('CRM_AI_TEAM.CURATOR.DAILY_ALL') }}
          </span>
        </label>
        <label
          class="flex flex-wrap items-center gap-2 text-sm text-n-slate-12"
        >
          <input
            v-model="form.learning_all"
            type="radio"
            name="learning-daily-mode"
            :value="false"
            data-testid="ai-team-curator-daily-max"
          />
          <span class="break-words">
            {{ t('CRM_AI_TEAM.CURATOR.DAILY_MAX') }}
          </span>
          <span class="inline-flex items-center gap-2">
            <input
              v-model.number="form.learning_daily_limit"
              type="number"
              min="1"
              :max="learning.max_daily_limit"
              class="!mb-0 !w-20"
              :aria-label="t('CRM_AI_TEAM.CURATOR.DAILY_MAX_FIELD')"
              :disabled="form.learning_all"
              :aria-invalid="!limitValid"
              data-testid="ai-team-curator-daily-limit"
            />
            <span class="break-words">
              {{
                t(
                  form.learning_schedule === 'resolve'
                    ? 'CRM_AI_TEAM.CURATOR.DAILY_MAX_SUFFIX_RESOLVE'
                    : 'CRM_AI_TEAM.CURATOR.DAILY_MAX_SUFFIX'
                )
              }}
            </span>
          </span>
        </label>
        <span
          class="text-xs break-words text-n-slate-11"
          data-testid="ai-team-curator-limit-help"
        >
          {{
            t(
              form.learning_schedule === 'resolve'
                ? 'CRM_AI_TEAM.CURATOR.DAILY_SHARED_RESOLVE'
                : 'CRM_AI_TEAM.CURATOR.DAILY_SHARED'
            )
          }}
        </span>
      </fieldset>
      <div class="grid grid-cols-1 gap-3 xs:grid-cols-2">
        <label class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11">
          {{ t('CRM_AI_TEAM.CURATOR.CONFIRM_ABOVE') }}
          <input
            v-model="form.learning_confirm"
            type="text"
            inputmode="decimal"
            class="!mb-0"
            :aria-invalid="invalid && limitValid"
            data-testid="ai-team-curator-confirm-cents"
          />
        </label>
      </div>
      <p
        v-if="invalid"
        role="alert"
        class="m-0 text-xs break-words text-n-ruby-11"
        data-testid="ai-team-curator-invalid"
      >
        {{
          t('CRM_AI_TEAM.CURATOR.INVALID', {
            max: learning.max_daily_limit,
          })
        }}
      </p>
      <p
        v-if="perResolved"
        class="p-3 m-0 text-sm break-words rounded-lg bg-n-alpha-2 text-n-slate-12"
        data-testid="ai-team-curator-resolve-cost"
      >
        {{ t('CRM_AI_TEAM.CURATOR.RESOLVE_COST', { per: money(perResolved) }) }}
      </p>
      <div
        v-if="showsDailyCost || daily?.last_round"
        class="flex flex-col min-w-0 gap-1 p-3 rounded-lg bg-n-alpha-2"
        data-testid="ai-team-curator-daily-cost"
      >
        <p
          v-if="showsDailyCost"
          class="m-0 text-sm font-medium break-words text-n-slate-12"
        >
          {{
            t('CRM_AI_TEAM.CURATOR.DAILY_COST', {
              amount: money(daily.daily_cents),
              month: money(daily.monthly_cents),
            })
          }}
        </p>
        <p
          v-if="showsDailyCost"
          class="m-0 text-xs break-words text-n-slate-11"
        >
          {{
            t(
              'CRM_AI_TEAM.CURATOR.DAILY_COST_BASIS',
              {
                count: daily.conversations_per_day,
                per: money(daily.per_conversation_cents),
              },
              daily.conversations_per_day
            )
          }}
        </p>
        <p
          v-if="showsDailyCost && daily.calls_per_day"
          class="m-0 text-xs break-words text-n-slate-11"
          data-testid="ai-team-curator-daily-calls"
        >
          {{
            t(
              'CRM_AI_TEAM.CURATOR.DAILY_COST_CALLS',
              { count: daily.calls_per_day },
              daily.calls_per_day
            )
          }}
        </p>
        <p
          class="m-0 text-xs break-words text-n-slate-11"
          data-testid="ai-team-curator-last-round"
        >
          {{
            daily.last_round
              ? t(
                  'CRM_AI_TEAM.CURATOR.LAST_ROUND',
                  {
                    amount: money(daily.last_round.cost_cents),
                    count: daily.last_round.conversations,
                    date: roundDate(daily.last_round.finished_at),
                  },
                  daily.last_round.conversations
                )
              : t('CRM_AI_TEAM.CURATOR.NO_ROUND')
          }}
        </p>
        <p
          v-if="roundStopped"
          role="status"
          class="px-2 py-1.5 m-0 text-xs break-words rounded-md bg-n-amber-2 text-n-amber-11"
          data-testid="ai-team-curator-round-stopped"
        >
          {{ roundStopped }}
        </p>
      </div>
    </fieldset>
  </section>
</template>
