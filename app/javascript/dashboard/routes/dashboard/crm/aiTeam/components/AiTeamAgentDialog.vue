<script setup>
import { computed, nextTick, reactive, ref } from 'vue';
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
import AiPageTabs from '../../aiAgents/components/AiPageTabs.vue';
import AiTeamInstructions from './AiTeamInstructions.vue';
import AiTeamCuratorAnalyze from './AiTeamCuratorAnalyze.vue';
import AiTeamCuratorGeneral from './AiTeamCuratorGeneral.vue';
import AiTeamSaveStatus from './AiTeamSaveStatus.vue';
import {
  centsToInput,
  parseMoneyToCents,
} from '../../../settings/crmAi/helpers';
import {
  AGENT_KINDS,
  AUTONOMIES,
  CURATOR_TABS,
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
// The Curador, Auditor e Treinador (the Curador, with the Auditor as its
// partner) has a lot to set, so an administrator sees it in tabs: Geral (the
// two switches, when and how much it reads, the cost), Analisar período (with
// its own button and the limit of Geral), Aprender and Avaliar (what is only of
// each part, with its instructions) and Como funciona (the fixed rules). The
// tabs stay on the screen hidden, so changing tab loses nothing, and one
// Salvar saves them all, each change on its own agent: the footer says which
// tabs are not saved and which one has something to fix.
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
const tabbed = computed(() => hasLearning.value && canChange.value);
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
    enabled: Boolean(agent.enabled),
    partner_enabled: Boolean(props.partner?.enabled),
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
  if (field === 'autonomy') return form[field] !== (saved || 'suggest');
  return form[field] !== (saved ?? null);
};
// Only the fields this agent has: the API refuses instructions on the others.
const changes = computed(() => {
  if (!props.agent) return {};
  // The Curador does not act, but chooses whether it saves alone.
  const fields = FIELDS.filter(field => {
    if (field === 'custom_instructions') return hasInstructions.value;
    if (field === 'autonomy') return acts.value || hasLearning.value;
    return acts.value;
  });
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
// The switches of Geral, only in the tabs (the other agents have theirs on
// the card).
const allChanges = computed(() => ({
  ...changes.value,
  ...learningChanges.value,
  ...(tabbed.value && form.enabled !== Boolean(props.agent.enabled)
    ? { enabled: form.enabled }
    : {}),
}));
// The switch and the instructions of the Avaliar part, saved on the Auditor.
const partnerText = computed(() =>
  String(form.partner_instructions || '').trim()
);
const partnerSwitched = computed(
  () =>
    tabbed.value &&
    hasPartner.value &&
    form.partner_enabled !== Boolean(props.partner.enabled)
);
const partnerTextChanged = computed(
  () =>
    partnerInstructions.value &&
    partnerText.value !== (props.partner.custom_instructions || '')
);
const partnerChanges = computed(() => ({
  ...(partnerSwitched.value ? { enabled: form.partner_enabled } : {}),
  ...(partnerTextChanged.value
    ? { custom_instructions: partnerText.value }
    : {}),
}));
const partnerMax = computed(() => props.partner?.max_instructions || 2000);
const longer = (text, limit) =>
  Array.from(String(text || '').trim()).length > limit;
const textTooLong = computed(
  () => hasInstructions.value && longer(form.custom_instructions, max.value)
);
const partnerTextTooLong = computed(
  () =>
    partnerInstructions.value &&
    longer(form.partner_instructions, partnerMax.value)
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
    // What is already on the screen stays, with what was typed in it.
    if (setup.value) useAlert(t('CRM_AI_AUDIT.LOAD_ERROR'));
    else setupError.value = true;
  }
};
const onSetupSaved = data => {
  setup.value = data;
  emit('setupSaved', data);
};

// In the tabs, "Quando e como avaliar" is saved by the Salvar of the dialog.
const criteriaList = ref(null);
const auditSettings = ref(null);
const auditChanged = computed(
  () => tabbed.value && Boolean(auditSettings.value?.isDirty)
);
const auditInvalid = computed(
  () => auditChanged.value && !auditSettings.value.isValid
);
const isWriting = computed(() => Boolean(criteriaList.value?.isWriting));
const needsCriteria = computed(
  () =>
    tabbed.value &&
    hasPartner.value &&
    form.partner_enabled &&
    Boolean(setup.value) &&
    !(setup.value.criteria || []).some(criterion => criterion.active)
);
// It stops the saving only when Avaliar is what changes.
const criteriaMissing = computed(
  () => needsCriteria.value && (partnerSwitched.value || auditChanged.value)
);

// What a day of reading costs is in Geral; Avaliar then leaves its own out.
const showsDailyCost = computed(
  () =>
    hasLearning.value &&
    Boolean(learning.value.daily) &&
    form.learning_schedule === 'daily'
);

const TABS_ID = 'ai-team-curator';
const tab = ref('general');
// "Analisar um período" counts the conversations when its tab first opens.
const analyzeSeen = ref(false);
const content = ref(null);
const tabState = computed(() => ({
  general: {
    changed:
      Object.keys(learningChanges.value).length > 0 ||
      'autonomy' in changes.value ||
      'enabled' in allChanges.value ||
      partnerSwitched.value,
    problem: learningInvalid.value,
  },
  learn: {
    changed: 'custom_instructions' in changes.value,
    problem: textTooLong.value,
  },
  evaluate: {
    changed: partnerTextChanged.value || auditChanged.value,
    problem:
      partnerTextTooLong.value || auditInvalid.value || criteriaMissing.value,
  },
}));
const tabs = computed(() => {
  const labels = {
    general: t('CRM_AI_TEAM.CURATOR.TABS.GENERAL'),
    analyze: t('CRM_AI_TEAM.CURATOR.TABS.ANALYZE'),
    learn: t('CRM_AI_TEAM.CURATOR.LEARN'),
    evaluate: t('CRM_AI_TEAM.CURATOR.EVALUATE'),
    about: t('CRM_AI_TEAM.CURATOR.TABS.ABOUT'),
  };
  const missing = {
    evaluate: !hasPartner.value,
    about: !rules.value.length,
  };
  return CURATOR_TABS.filter(key => !missing[key]).map(key => ({
    key,
    label: labels[key],
    changed: Boolean(tabState.value[key]?.changed),
    problem: tabState.value[key]?.problem
      ? t('CRM_AI_TEAM.CURATOR.TABS.PROBLEM')
      : '',
  }));
});
const problemTabs = computed(() => tabs.value.filter(item => item.problem));
const changedTabs = computed(() => tabs.value.filter(item => item.changed));
const isOnScreen = key => !tabbed.value || tab.value === key;
const panel = key =>
  tabbed.value
    ? {
        id: `${TABS_ID}-panel-${key}`,
        role: 'tabpanel',
        'aria-labelledby': `${TABS_ID}-tab-${key}`,
        // The only panel with nothing to focus in it.
        tabindex: key === 'about' ? 0 : null,
      }
    : {};
const selectTab = async key => {
  tab.value = tabs.value.some(item => item.key === key) ? key : 'general';
  if (tab.value === 'analyze') analyzeSeen.value = true;
  await nextTick();
  const box = content.value?.closest('dialog');
  if (box) box.scrollTop = 0;
};
// From the footer: the tab and the field to fix.
const goTo = async key => {
  await selectTab(key);
  const field = content.value?.querySelector(
    `#${TABS_ID}-panel-${key} [aria-invalid="true"]`
  );
  (field || document.getElementById(`${TABS_ID}-tab-${key}`))?.focus();
};

const isDirty = computed(
  () =>
    Object.keys(allChanges.value).length > 0 ||
    Object.keys(partnerChanges.value).length > 0 ||
    auditChanged.value
);
const canSave = computed(
  () =>
    editable.value &&
    isDirty.value &&
    !textTooLong.value &&
    !partnerTextTooLong.value &&
    !learningInvalid.value &&
    !auditInvalid.value &&
    !criteriaMissing.value &&
    !isSaving.value
);

// The dialog is one form. The Critérios e horário of the Auditor and
// "Analisar um período" have their own buttons, so they must not send it:
// Enter in one of their fields does nothing (a criterion being written is its
// own form and still takes Enter), and the submit of that form stops here.
const keepEnterInSetup = event => {
  const field = event.target;
  if (field?.tagName !== 'INPUT') return;
  if (field.form && field.form.contains(event.currentTarget)) {
    event.preventDefault();
  }
};

const save = async () => {
  if (!canSave.value) return;
  isSaving.value = true;
  try {
    if (Object.keys(allChanges.value).length) {
      const { data } = await AiTeamAgentsAPI.update(
        kind.value,
        allChanges.value
      );
      emit('saved', data);
    }
    if (Object.keys(partnerChanges.value).length) {
      const { data } = await AiTeamAgentsAPI.update(
        props.partner.kind,
        partnerChanges.value
      );
      emit('saved', data);
    }
    if (auditChanged.value) {
      const { data } = await CrmAiAuditAPI.update(auditSettings.value.params());
      setup.value = data;
    }
    useAlert(t('CRM_AI_TEAM.SETTINGS.SAVED'));
    // A criterion being written is not saved here: the dialog waits for it.
    if (isWriting.value) selectTab('evaluate');
    else dialog.value?.close();
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR')));
  } finally {
    isSaving.value = false;
  }
};

defineExpose({
  // Opens with the saved values: what was typed and not saved is gone.
  // key: the tab of the Curador it opens in (Geral when there is none).
  open: key => {
    reset();
    setup.value = null;
    analyzeSeen.value = false;
    selectTab(key);
    if (showsSetup.value) loadSetup();
    isOpen.value = true;
    dialog.value?.open();
  },
  // Another link while it is open: what was typed stays.
  showTab: selectTab,
  close: () => dialog.value?.close(),
});
</script>

<template>
  <Dialog
    ref="dialog"
    :width="isAuditor || tabbed ? '3xl' : '2xl'"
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
    :disable-confirm-button="!canSave"
    :is-loading="isSaving"
    @confirm="save"
    @close="
      isOpen = false;
      emit('close');
    "
  >
    <div
      v-if="agent"
      ref="content"
      class="flex flex-col min-w-0 gap-5"
      :class="tabbed ? 'min-h-[55dvh]' : ''"
      :data-testid="`ai-team-agent-dialog-${agent.kind}`"
    >
      <AiPageTabs
        v-if="tabbed"
        :tabs="tabs"
        :active="tab"
        :id-prefix="TABS_ID"
        :testid-prefix="`${TABS_ID}-tab`"
        :label="t('CRM_AI_TEAM.CURATOR.TABS.LABEL')"
        @select="selectTab"
      />
      <template v-if="tabbed">
        <AiTeamCuratorGeneral
          v-show="isOnScreen('general')"
          v-bind="panel('general')"
          :model-value="form"
          :learning="learning"
          :has-partner="hasPartner"
          :invalid="learningInvalid"
          :limit-valid="limitValid"
          :needs-criteria="needsCriteria"
          :shows-daily-cost="showsDailyCost"
          :autonomies="autonomies"
        />
        <div
          v-show="isOnScreen('analyze')"
          v-bind="panel('analyze')"
          class="min-w-0"
          @keydown.enter="keepEnterInSetup"
        >
          <AiTeamCuratorAnalyze
            v-if="isOpen && analyzeSeen"
            :enabled="agent.enabled"
            :evaluates="Boolean(partner?.enabled)"
            :can-evaluate="hasPartner"
            :limit="readingLimit"
            :limit-valid="limitValid"
          />
        </div>
      </template>
      <div
        v-if="rules.length"
        v-show="isOnScreen('about')"
        v-bind="panel('about')"
      >
        <section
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
      </div>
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
      <div
        v-show="isOnScreen('learn')"
        v-bind="panel('learn')"
        class="flex flex-col min-w-0 gap-4"
      >
        <template v-if="tabbed">
          <p
            class="m-0 text-sm break-words text-n-slate-11"
            data-testid="ai-team-learn"
          >
            {{ t('CRM_AI_TEAM.CURATOR.LEARN_HELP') }}
          </p>
          <p
            v-if="!form.enabled"
            class="m-0 p-3 text-sm break-words rounded-lg bg-n-amber-2 text-n-amber-11"
            data-testid="ai-team-curator-off"
          >
            {{ t('CRM_AI_TEAM.CURATOR.LEARN_OFF') }}
          </p>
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
              :to="
                accountScopedRoute('crm_ai_knowledge', {}, { aba: 'aprovar' })
              "
              class="text-n-blue-11 hover:underline"
            >
              {{ t('CRM_AI_TEAM.CURATOR.SEE_SUGGESTIONS') }}
            </router-link>
          </p>
        </template>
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
      </div>
      <section
        v-if="showsSetup"
        v-show="isOnScreen('evaluate')"
        v-bind="panel('evaluate')"
        class="flex flex-col min-w-0 gap-4"
        :class="tabbed ? '' : 'pt-5 border-t border-n-weak'"
        data-testid="ai-team-auditor-setup"
        @keydown.enter="keepEnterInSetup"
        @submit.stop
      >
        <template v-if="hasPartner">
          <p
            class="m-0 text-sm break-words text-n-slate-11"
            data-testid="ai-team-evaluate"
          >
            {{ t('CRM_AI_TEAM.CURATOR.EVALUATE_HELP') }}
          </p>
          <p
            v-if="!form.partner_enabled"
            class="m-0 p-3 text-sm break-words rounded-lg bg-n-amber-2 text-n-amber-11"
            data-testid="ai-team-evaluate-off"
          >
            {{ t('CRM_AI_TEAM.CURATOR.EVALUATE_OFF') }}
          </p>
          <p
            v-if="needsCriteria"
            role="alert"
            class="m-0 text-sm break-words text-n-ruby-11"
            data-testid="ai-team-evaluate-needs-criteria"
          >
            {{ t('CRM_AI_TEAM.CURATOR.NEEDS_CRITERIA') }}
          </p>
        </template>
        <div v-else class="flex flex-col gap-1">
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
          <AiAuditCriteria
            ref="criteriaList"
            :criteria="setup.criteria"
            @changed="loadSetup"
          />
          <AiAuditSettings
            ref="auditSettings"
            :data="setup"
            :embedded="tabbed"
            :show-estimate="!showsDailyCost"
            @saved="onSetupSaved"
          />
        </template>
        <AiTeamInstructions
          v-if="partnerInstructions"
          v-model="form.partner_instructions"
          :kind="partner.kind"
          :max="partnerMax"
          :label="t('CRM_AI_TEAM.CURATOR.EVALUATE_INSTRUCTIONS')"
        />
      </section>
    </div>
    <template v-if="tabbed" #footer>
      <!-- formnovalidate: the browser cannot point at a field of a hidden tab;
      the status above says which tab to fix. -->
      <div
        class="sticky z-10 flex flex-col gap-3 px-6 py-4 -mx-6 -mb-6 border-t bottom-[var(--call-space,0px)] rounded-b-xl border-n-weak bg-n-solid-2"
        data-testid="ai-team-curator-footer"
      >
        <AiTeamSaveStatus
          :problems="problemTabs"
          :pending="changedTabs"
          :writing="isWriting"
          @go="goTo"
        />
        <div class="flex items-center justify-between w-full gap-3">
          <Button
            variant="faded"
            color="slate"
            class="w-full"
            type="button"
            data-testid="ai-team-curator-cancel"
            :label="t('CRM_AI_TEAM.SETTINGS.CANCEL')"
            @click="dialog.close()"
          />
          <Button
            class="w-full"
            type="submit"
            formnovalidate
            data-testid="ai-team-curator-save"
            :label="t('CRM_AI_TEAM.SETTINGS.SAVE_ALL')"
            :is-loading="isSaving"
            :disabled="!canSave"
          />
        </div>
      </div>
    </template>
  </Dialog>
</template>
