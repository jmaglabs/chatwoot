<script setup>
import { computed, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiAuditCriteria from '../../aiAgents/components/AiAuditCriteria.vue';
import AiAuditSettings from '../../aiAgents/components/AiAuditSettings.vue';
import AiTeamInstructions from './AiTeamInstructions.vue';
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
const props = defineProps({
  agent: { type: Object, default: null },
});
const emit = defineEmits(['saved', 'setupSaved', 'close']);

const { t, te } = useI18n();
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

const kind = computed(() => props.agent?.kind || '');
const upper = computed(() => keyOf(kind.value, AGENT_KINDS));
const isAuditor = computed(() => kind.value === 'auditor');
// The Auditor is for administrators only (the API says so in allowed).
const canChange = computed(
  () => Boolean(props.agent) && (!isAuditor.value || props.agent.allowed)
);
const acts = computed(() => Boolean(props.agent?.acts));
const hasInstructions = computed(() => Boolean(props.agent?.instructions));
const editable = computed(
  () => canChange.value && (acts.value || hasInstructions.value)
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
const isDirty = computed(() => Object.keys(changes.value).length > 0);
const tooLong = computed(
  () =>
    hasInstructions.value &&
    Array.from(String(form.custom_instructions || '').trim()).length > max.value
);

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
  if (!editable.value || !isDirty.value || tooLong.value || isSaving.value)
    return;
  isSaving.value = true;
  try {
    const { data } = await AiTeamAgentsAPI.update(kind.value, changes.value);
    emit('saved', data);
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
    if (isAuditor.value && canChange.value) loadSetup();
    dialog.value?.open();
  },
  close: () => dialog.value?.close(),
});
</script>

<template>
  <Dialog
    ref="dialog"
    :width="isAuditor ? '3xl' : '2xl'"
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
    :disable-confirm-button="!isDirty || tooLong"
    :is-loading="isSaving"
    @confirm="save"
    @close="emit('close')"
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
      <AiTeamInstructions
        v-if="hasInstructions"
        v-model="form.custom_instructions"
        :kind="agent.kind"
        :max="max"
        :disabled="!canChange"
      />
      <p
        v-else
        class="m-0 text-sm break-words text-n-slate-11"
        :data-testid="`ai-team-instructions-fixed-${agent.kind}`"
      >
        {{ t('CRM_AI_TEAM.SETTINGS.INSTRUCTIONS_FIXED') }}
      </p>
      <section
        v-if="isAuditor && canChange"
        class="flex flex-col min-w-0 gap-4 pt-5 border-t border-n-weak"
        data-testid="ai-team-auditor-setup"
        @keydown.enter="keepEnterInSetup"
        @submit.stop
      >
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
          <AiAuditSettings :data="setup" @saved="onSetupSaved" />
        </template>
      </section>
    </div>
  </Dialog>
</template>
