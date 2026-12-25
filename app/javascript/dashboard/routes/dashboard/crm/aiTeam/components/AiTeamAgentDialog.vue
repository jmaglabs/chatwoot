<script setup>
import { computed, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiAuditCriteria from '../../aiAgents/components/AiAuditCriteria.vue';
import AiAuditSettings from '../../aiAgents/components/AiAuditSettings.vue';
import AiTeamInstructions from './AiTeamInstructions.vue';
import AiTeamCuratorAnalyze from './AiTeamCuratorAnalyze.vue';
import {
  centsToInput,
  formatUsd,
  parseMoneyToCents,
} from '../../../settings/crmAi/helpers';
import {
  AGENT_KINDS,
  AUTONOMIES,
  agentNameKey,
  apiError,
  keyOf,
  whoKey,
} from '../helpers';

// Details of one agent of the Equipe de IA, over Agentes: what it does, who
// may ask it, its autonomy and limits and its Instruções personalizadas.
// Nothing changes until Salvar, which sends only what changed in one request
// (the API puts each saved change in the Registro de atividades); Cancelar
// drops the changes. The Auditor also has its Critérios e horário here: the
// criteria are a list with their own buttons, so they save on their own.
// The Curador e Auditor (the Curador, with the Auditor as its partner) starts
// with "Leitura das conversas", the one place that says how much it reads:
// when, one limit for everything (all the conversations, the default, or at
// most N in each reading), from what amount a request asks for a confirmation,
// the cost of a day (estimated, and the last daily round) and "Analisar um
// período", with its own button and the same limit. Each conversation is read
// once and used by the two parts below. Aprender: its instructions. Avaliar:
// the instructions of the Auditor and its Critérios e horário. Salvar sends
// the changes of each agent to its own row.
const props = defineProps({
  agent: { type: Object, default: null },
  // The agent shown inside this one (the Auditor in the Curador), or null.
  partner: { type: Object, default: null },
});
const emit = defineEmits(['saved', 'setupSaved', 'close']);

const { t, te, locale } = useI18n();
const { accountScopedRoute } = useAccount();
const dialog = ref(null);

const FIELDS = [
  'autonomy',
  'daily_limit',
  'monthly_limit',
  'business_hours_only',
  'custom_instructions',
];
const form = reactive({});
const isSaving = ref(false);
// "Analisar um período" reads its estimate each time the dialog opens
// and stops reading its progress when it closes.
const isOpen = ref(false);

const kind = computed(() => props.agent?.kind || '');
const upper = computed(() => keyOf(kind.value, AGENT_KINDS));
const isAuditor = computed(() => kind.value === 'auditor');
const isCurator = computed(() => kind.value === 'curator');
// The Auditor and the Curador are for administrators only (the API says so in allowed).
const canChange = computed(
  () =>
    Boolean(props.agent) &&
    (!(isAuditor.value || isCurator.value) || props.agent.allowed)
);
const hasPartner = computed(() => isCurator.value && Boolean(props.partner));
const partnerInstructions = computed(
  () => hasPartner.value && Boolean(props.partner.instructions)
);
// The Critérios e horário of the audit: the Auditor's, or the Avaliar part.
const showsSetup = computed(
  () => (isAuditor.value || hasPartner.value) && canChange.value
);
const learning = computed(() => props.agent?.learning || null);
const hasLearning = computed(() => isCurator.value && Boolean(learning.value));
const acts = computed(() => Boolean(props.agent?.acts));
const hasInstructions = computed(() => Boolean(props.agent?.instructions));
const editable = computed(
  () =>
    canChange.value &&
    (acts.value || hasInstructions.value || hasLearning.value)
);
const max = computed(() => props.agent?.max_instructions || 2000);

// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const name = computed(() => (kind.value ? t(agentNameKey(kind.value)) : ''));
const description = computed(() =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  upper.value ? t(`CRM_AI_TEAM.AGENTS.${upper.value}.DESCRIPTION`) : ''
);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const who = computed(() => t(whoKey(props.agent?.permission)));
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const autonomyLabel = value => t(`CRM_AI_TEAM.SETTINGS.${value.toUpperCase()}`);
// The Criador de agentes, when it acts alone, only saves drafts of AI agents.
const autonomyHelp = value =>
  value === 'limited' && kind.value === 'builder'
    ? t('CRM_AI_TEAM.SETTINGS.LIMITED_HELP_BUILDER')
    : // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`CRM_AI_TEAM.SETTINGS.${value.toUpperCase()}_HELP`);
// Some agents never act on their own (e.g. the Criador de agentes).
const autonomies = computed(() =>
  Array.isArray(props.agent?.autonomies) && props.agent.autonomies.length
    ? AUTONOMIES.filter(value => props.agent.autonomies.includes(value))
    : AUTONOMIES
);

// The "Regras fixas" come from the API (Crm::AiTeam::Catalog.rules), one key
// per rule; a rule without a text here is left out instead of showing its key.
const ruleKey = rule => `CRM_AI_TEAM.RULES.${rule.toUpperCase()}`;
const rules = computed(() =>
  (props.agent?.rules || []).filter(rule => te(ruleKey(rule)))
);
const ruleText = rule => {
  const params = {
    who: who.value,
    list: autonomies.value.map(autonomyLabel).join(', '),
  };
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(ruleKey(rule), params);
};

const reset = () => {
  const agent = props.agent || {};
  Object.assign(form, {
    autonomy: agent.autonomy || 'suggest',
    daily_limit: agent.daily_limit ?? null,
    monthly_limit: agent.monthly_limit ?? null,
    business_hours_only: Boolean(agent.business_hours_only),
    custom_instructions: agent.custom_instructions || '',
    partner_instructions: props.partner?.custom_instructions || '',
    learning_schedule: agent.learning?.schedule || 'daily',
    // No saved limit reads all the conversations.
    learning_all: agent.learning?.daily_limit == null,
    learning_daily_limit: agent.learning?.daily_limit ?? 100,
    learning_confirm: centsToInput(
      agent.learning?.confirm_cents ?? 100,
      locale.value
    ),
  });
};

reset();

const differs = field => {
  const saved = props.agent?.[field];
  if (field === 'custom_instructions') {
    return String(form[field] || '').trim() !== (saved || '');
  }
  if (field === 'business_hours_only') return form[field] !== Boolean(saved);
  return form[field] !== (saved ?? null);
};
// Only the fields this agent has: the API refuses instructions on the others.
const changes = computed(() => {
  if (!props.agent) return {};
  const fields = FIELDS.filter(field =>
    field === 'custom_instructions' ? hasInstructions.value : acts.value
  );
  return Object.fromEntries(
    fields.filter(differs).map(field => [field, form[field]])
  );
});
// The Curador: its reading settings, in the names of the API.
const confirmCents = computed(() => parseMoneyToCents(form.learning_confirm));
// The one limit of the readings, as the form has it now (null: no limit).
const readingLimit = computed(() =>
  form.learning_all ? null : Number(form.learning_daily_limit)
);
const limitValid = computed(
  () =>
    readingLimit.value === null ||
    (Number.isInteger(readingLimit.value) &&
      readingLimit.value >= 1 &&
      readingLimit.value <= (learning.value?.max_daily_limit || 100000))
);
const learningInvalid = computed(() => {
  if (!hasLearning.value) return false;
  const cents = confirmCents.value;
  return (
    !limitValid.value || cents === null || !Number.isFinite(cents) || cents < 0
  );
});
const learningChanges = computed(() => {
  if (!hasLearning.value || learningInvalid.value) return {};
  const saved = learning.value;
  return Object.fromEntries(
    [
      ['learning_schedule', form.learning_schedule, saved.schedule],
      ['learning_daily_limit', readingLimit.value, saved.daily_limit ?? null],
      ['learning_confirm_cents', confirmCents.value, saved.confirm_cents],
    ]
      .filter(([, value, before]) => value !== before)
      .map(([field, value]) => [field, value])
  );
});
const allChanges = computed(() => ({
  ...changes.value,
  ...learningChanges.value,
}));
// The instructions of the Avaliar part, saved on the Auditor.
const partnerText = computed(() =>
  String(form.partner_instructions || '').trim()
);
const partnerChanged = computed(
  () =>
    partnerInstructions.value &&
    partnerText.value !== (props.partner.custom_instructions || '')
);
const partnerMax = computed(() => props.partner?.max_instructions || 2000);
const isDirty = computed(
  () => Object.keys(allChanges.value).length > 0 || partnerChanged.value
);
const longer = (text, limit) =>
  Array.from(String(text || '').trim()).length > limit;
const tooLong = computed(
  () =>
    (hasInstructions.value && longer(form.custom_instructions, max.value)) ||
    (partnerInstructions.value &&
      longer(form.partner_instructions, partnerMax.value))
);

// What a day of reading costs: the estimate (the account's average, up to the
// limit) and the last daily round, as the API sends them.
const daily = computed(() => learning.value?.daily || null);
const showsDailyCost = computed(
  () =>
    hasLearning.value &&
    Boolean(daily.value) &&
    form.learning_schedule === 'daily'
);
// Avaliar rates every day while it is on, even with Aprender only on request.
const onDemandHelp = computed(() =>
  hasPartner.value && props.partner.enabled
    ? t('CRM_AI_TEAM.CURATOR.ON_DEMAND_HELP_EVALUATE')
    : t('CRM_AI_TEAM.CURATOR.ON_DEMAND_HELP')
);
// Why the last round left conversations of the day out, or '' when it read all.
const STOPPED_KEYS = {
  unauthorized: 'CRM_AI_TEAM.CURATOR.STOPPED.UNAUTHORIZED',
  payment_required: 'CRM_AI_TEAM.CURATOR.STOPPED.PAYMENT_REQUIRED',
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

const limitValue = value => {
  if (value === '' || value === null || value === undefined) return null;
  const number = Number(value);
  return Number.isFinite(number) && number >= 0 ? Math.floor(number) : null;
};

// Critérios e horário of the Auditor.
const setup = ref(null);
const setupError = ref(false);
const loadSetup = async () => {
  setupError.value = false;
  try {
    const { data } = await CrmAiAuditAPI.show();
    setup.value = data;
  } catch (error) {
    setupError.value = true;
  }
};
const onSetupSaved = data => {
  setup.value = data;
  emit('setupSaved', data);
};

// The dialog is one form whose Salvar saves the instructions. The Critérios e
// horário have their own buttons, so they must not send it: Enter in one of
// their fields does nothing (a criterion being written is its own form and
// still takes Enter), and the submit of that criterion form stops here.
const keepEnterInSetup = event => {
  const field = event.target;
  if (field?.tagName !== 'INPUT') return;
  if (field.form && field.form.contains(event.currentTarget)) {
    event.preventDefault();
  }
};

const save = async () => {
  if (
    !editable.value ||
    !isDirty.value ||
    tooLong.value ||
    learningInvalid.value ||
    isSaving.value
  )
    return;
  isSaving.value = true;
  try {
    if (Object.keys(allChanges.value).length) {
      const { data } = await AiTeamAgentsAPI.update(
        kind.value,
        allChanges.value
      );
      emit('saved', data);
    }
    if (partnerChanged.value) {
      const { data } = await AiTeamAgentsAPI.update(props.partner.kind, {
        custom_instructions: partnerText.value,
      });
      emit('saved', data);
    }
    useAlert(t('CRM_AI_TEAM.SETTINGS.SAVED'));
    dialog.value?.close();
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR')));
  } finally {
    isSaving.value = false;
  }
};

defineExpose({
  // Opens with the saved values: what was typed and not saved is gone.
  open: () => {
    reset();
    setup.value = null;
    if (showsSetup.value) loadSetup();
    isOpen.value = true;
    dialog.value?.open();
  },
  close: () => dialog.value?.close(),
});
</script>

<template>
  <Dialog
    ref="dialog"
    :width="isAuditor || hasPartner ? '3xl' : '2xl'"
    overflow-y-auto
    :title="name"
    :description="description"
    :show-confirm-button="editable"
    :confirm-button-label="t('CRM_AI_TEAM.SETTINGS.SAVE')"
    :cancel-button-label="
      editable
        ? t('CRM_AI_TEAM.SETTINGS.CANCEL')
        : t('CRM_AI_TEAM.SETTINGS.CLOSE')
    "
    :disable-confirm-button="!isDirty || tooLong || learningInvalid"
    :is-loading="isSaving"
    @confirm="save"
    @close="
      isOpen = false;
      emit('close');
    "
  >
    <div
      v-if="agent"
      class="flex flex-col min-w-0 gap-5"
      :data-testid="`ai-team-agent-dialog-${agent.kind}`"
    >
      <section
        v-if="rules.length"
        class="flex flex-col min-w-0 gap-2"
        data-testid="ai-team-rules"
      >
        <div class="flex flex-col gap-0.5">
          <h4 class="m-0 text-sm font-medium text-n-slate-12">
            {{ t('CRM_AI_TEAM.RULES.TITLE') }}
          </h4>
          <p class="m-0 text-xs break-words text-n-slate-11">
            {{ t('CRM_AI_TEAM.RULES.HELP') }}
          </p>
        </div>
        <ul class="flex flex-col min-w-0 gap-1.5 m-0 ps-5 list-disc">
          <li
            v-for="rule in rules"
            :key="rule"
            class="text-sm break-words text-n-slate-12"
            :data-testid="`ai-team-rule-${rule}`"
          >
            {{ ruleText(rule) }}
          </li>
        </ul>
      </section>
      <fieldset
        v-if="acts"
        class="flex flex-col min-w-0 gap-3 p-0 m-0 border-0"
        :disabled="!agent.enabled || !canChange"
      >
        <legend class="mb-1 text-sm font-medium text-n-slate-12">
          {{ t('CRM_AI_TEAM.SETTINGS.AUTONOMY') }}
        </legend>
        <p
          v-if="!agent.enabled"
          class="m-0 text-xs break-words text-n-slate-11"
          data-testid="ai-team-autonomy-off"
        >
          {{ t('CRM_AI_TEAM.SETTINGS.AUTONOMY_OFF') }}
        </p>
        <label
          v-for="value in autonomies"
          :key="value"
          class="flex items-start gap-2 text-sm text-n-slate-12"
        >
          <input
            v-model="form.autonomy"
            type="radio"
            class="mt-1"
            :name="`autonomy-${agent.kind}`"
            :value="value"
          />
          <span class="flex flex-col min-w-0 break-words">
            {{ autonomyLabel(value) }}
            <span class="text-xs text-n-slate-11">
              {{ autonomyHelp(value) }}
            </span>
          </span>
        </label>
        <template v-if="form.autonomy !== 'suggest'">
          <div class="grid grid-cols-1 gap-3 xs:grid-cols-2">
            <label class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11">
              {{ t('CRM_AI_TEAM.SETTINGS.DAILY_LIMIT') }}
              <input
                type="number"
                min="0"
                class="!mb-0"
                data-testid="ai-team-daily-limit"
                :value="form.daily_limit"
                @input="form.daily_limit = limitValue($event.target.value)"
              />
            </label>
            <label class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11">
              {{ t('CRM_AI_TEAM.SETTINGS.MONTHLY_LIMIT') }}
              <input
                type="number"
                min="0"
                class="!mb-0"
                data-testid="ai-team-monthly-limit"
                :value="form.monthly_limit"
                @input="form.monthly_limit = limitValue($event.target.value)"
              />
            </label>
          </div>
          <label class="flex items-start gap-2 text-sm text-n-slate-12">
            <input
              v-model="form.business_hours_only"
              type="checkbox"
              class="mt-1"
            />
            <span class="min-w-0 break-words">
              {{ t('CRM_AI_TEAM.SETTINGS.BUSINESS_HOURS') }}
            </span>
          </label>
        </template>
      </fieldset>
      <section
        v-if="hasLearning && canChange"
        class="flex flex-col min-w-0 gap-4"
        data-testid="ai-team-curator-setup"
      >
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
              {{
                value === 'daily'
                  ? t('CRM_AI_TEAM.CURATOR.DAILY')
                  : t('CRM_AI_TEAM.CURATOR.ON_DEMAND')
              }}
              <span class="text-xs text-n-slate-11">
                {{
                  value === 'daily'
                    ? t('CRM_AI_TEAM.CURATOR.DAILY_HELP')
                    : onDemandHelp
                }}
              </span>
            </span>
          </label>
          <fieldset
            class="flex flex-col min-w-0 gap-2 p-0 m-0 border-0"
            data-testid="ai-team-curator-daily-mode"
          >
            <legend
              class="mb-1 text-sm font-medium break-words text-n-slate-12"
            >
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
                  data-testid="ai-team-curator-daily-limit"
                />
                <span class="break-words">
                  {{ t('CRM_AI_TEAM.CURATOR.DAILY_MAX_SUFFIX') }}
                </span>
              </span>
            </label>
            <span
              class="text-xs break-words text-n-slate-11"
              data-testid="ai-team-curator-limit-help"
            >
              {{ t('CRM_AI_TEAM.CURATOR.DAILY_SHARED') }}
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
                data-testid="ai-team-curator-confirm-cents"
              />
            </label>
          </div>
          <p
            v-if="learningInvalid"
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
          <div
            v-if="showsDailyCost"
            class="flex flex-col min-w-0 gap-1 p-3 rounded-lg bg-n-alpha-2"
            data-testid="ai-team-curator-daily-cost"
          >
            <p class="m-0 text-sm font-medium break-words text-n-slate-12">
              {{
                t('CRM_AI_TEAM.CURATOR.DAILY_COST', {
                  amount: money(daily.daily_cents),
                  month: money(daily.monthly_cents),
                })
              }}
            </p>
            <p class="m-0 text-xs break-words text-n-slate-11">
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
          <p
            class="flex flex-wrap gap-x-2 gap-y-1 m-0 text-xs break-words text-n-slate-11"
            data-testid="ai-team-curator-pending"
          >
            <span>
              {{
                t(
                  'CRM_AI_TEAM.CURATOR.PENDING',
                  { count: learning.pending },
                  learning.pending
                )
              }}
            </span>
            <router-link
              v-if="learning.pending"
              :to="accountScopedRoute('crm_ai_knowledge')"
              class="text-n-blue-11 hover:underline"
            >
              {{ t('CRM_AI_TEAM.CURATOR.SEE_SUGGESTIONS') }}
            </router-link>
          </p>
        </fieldset>
        <div class="border-t border-n-weak" aria-hidden="true" />
        <AiTeamCuratorAnalyze
          v-if="isOpen"
          :enabled="agent.enabled"
          :limit="readingLimit"
          :limit-valid="limitValid"
        />
      </section>
      <section
        v-if="hasLearning && canChange && (hasPartner || !agent.enabled)"
        class="flex flex-col min-w-0 gap-4"
        :class="hasPartner ? 'pt-5 border-t border-n-weak' : ''"
        data-testid="ai-team-learn"
      >
        <div v-if="hasPartner" class="flex flex-col gap-1">
          <h4 class="m-0 text-sm font-medium text-n-slate-12">
            {{ t('CRM_AI_TEAM.CURATOR.LEARN') }}
          </h4>
          <p class="m-0 text-xs break-words text-n-slate-11">
            {{ t('CRM_AI_TEAM.CURATOR.LEARN_HELP') }}
          </p>
        </div>
        <p
          v-if="!agent.enabled"
          class="m-0 p-3 text-sm break-words rounded-lg bg-n-amber-2 text-n-amber-11"
          data-testid="ai-team-curator-off"
        >
          {{ t('CRM_AI_TEAM.CURATOR.OFF') }}
        </p>
      </section>
      <AiTeamInstructions
        v-if="hasInstructions"
        v-model="form.custom_instructions"
        :kind="agent.kind"
        :max="max"
        :disabled="!canChange"
        :label="hasPartner ? t('CRM_AI_TEAM.CURATOR.LEARN_INSTRUCTIONS') : ''"
      />
      <p
        v-else
        class="m-0 text-sm break-words text-n-slate-11"
        :data-testid="`ai-team-instructions-fixed-${agent.kind}`"
      >
        {{ t('CRM_AI_TEAM.SETTINGS.INSTRUCTIONS_FIXED') }}
      </p>
      <section
        v-if="showsSetup"
        class="flex flex-col min-w-0 gap-4 pt-5 border-t border-n-weak"
        data-testid="ai-team-auditor-setup"
        @keydown.enter="keepEnterInSetup"
        @submit.stop
      >
        <template v-if="hasPartner">
          <div class="flex flex-col gap-1" data-testid="ai-team-evaluate">
            <h4 class="m-0 text-sm font-medium text-n-slate-12">
              {{ t('CRM_AI_TEAM.CURATOR.EVALUATE') }}
            </h4>
            <p class="m-0 text-xs break-words text-n-slate-11">
              {{ t('CRM_AI_TEAM.CURATOR.EVALUATE_HELP') }}
            </p>
          </div>
          <p
            v-if="!partner.enabled"
            class="m-0 p-3 text-sm break-words rounded-lg bg-n-amber-2 text-n-amber-11"
            data-testid="ai-team-evaluate-off"
          >
            {{ t('CRM_AI_TEAM.CURATOR.EVALUATE_OFF') }}
          </p>
          <AiTeamInstructions
            v-if="partnerInstructions"
            v-model="form.partner_instructions"
            :kind="partner.kind"
            :max="partnerMax"
            :label="t('CRM_AI_TEAM.CURATOR.EVALUATE_INSTRUCTIONS')"
          />
        </template>
        <div class="flex flex-col gap-1">
          <h4 class="m-0 text-sm font-medium text-n-slate-12">
            {{ t('CRM_AI_TEAM.SETTINGS.AUDITOR_SETUP') }}
          </h4>
          <p class="m-0 text-xs break-words text-n-slate-11">
            {{ t('CRM_AI_TEAM.SETTINGS.AUDITOR_SETUP_HELP') }}
          </p>
        </div>
        <div v-if="setupError" class="flex flex-col items-start gap-2">
          <p role="alert" class="m-0 text-sm break-words text-n-ruby-11">
            {{ t('CRM_AI_AUDIT.LOAD_ERROR') }}
          </p>
          <Button
            :label="t('CRM_AI_AUDIT.RETRY')"
            variant="faded"
            size="sm"
            type="button"
            @click="loadSetup"
          />
        </div>
        <div v-else-if="!setup" class="flex justify-center py-6">
          <Spinner />
        </div>
        <template v-else>
          <AiAuditCriteria :criteria="setup.criteria" @changed="loadSetup" />
          <AiAuditSettings
            :data="setup"
            :show-estimate="!showsDailyCost"
            @saved="onSetupSaved"
          />
        </template>
      </section>
    </div>
  </Dialog>
</template>
