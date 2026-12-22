<script setup>
import { computed, nextTick, onMounted, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import AiAuditSetupDialog from '../../aiAgents/components/AiAuditSetupDialog.vue';
import AiTeamInstructions from '../components/AiTeamInstructions.vue';
import AiTeamTabs from '../components/AiTeamTabs.vue';
import {
  AGENT_KINDS,
  AUDITOR_SETUP_QUERY,
  AUTONOMIES,
  agentNameKey,
  apiError,
  keyOf,
  whoKey,
} from '../helpers';

// Agentes da Equipe de IA (administrators): switch each agent on or off and
// choose how far it may act alone. Everything starts on "Só sugere". Agents
// that are not in this version show as "Em breve".
// The Auditor is the daily audit: its switch is the audit's and its button
// opens the criteria and the schedule (?configurar=auditor, so the old
// "Configurar auditoria" links open it too). Only administrators change it.
// The agents that use the AI have Instruções personalizadas.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const agents = ref([]);
const aiReady = ref(true);
const isLoading = ref(true);
const hasError = ref(false);
const saving = ref('');
// Unsaved changes of each agent (kind → fields).
const drafts = reactive({});

const sorted = computed(() =>
  AGENT_KINDS.map(kind => agents.value.find(agent => agent.kind === kind))
    .filter(Boolean)
    .map(agent => ({ ...agent, ...(drafts[agent.kind] || {}) }))
);

const upper = kind => keyOf(kind, AGENT_KINDS);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const nameOf = kind => t(agentNameKey(kind));
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const descriptionOf = kind =>
  t(`CRM_AI_TEAM.AGENTS.${upper(kind)}.DESCRIPTION`);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const autonomyLabel = value => t(`CRM_AI_TEAM.SETTINGS.${value.toUpperCase()}`);
const autonomyHelp = value =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CRM_AI_TEAM.SETTINGS.${value.toUpperCase()}_HELP`);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const whoOf = agent => t(whoKey(agent.permission));

const isDirty = kind => Object.keys(drafts[kind] || {}).length > 0;

// quiet: refresh the cards without the spinner (after the audit dialog).
const load = async ({ quiet = false } = {}) => {
  if (!quiet) isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await AiTeamAgentsAPI.get();
    agents.value = data.payload || [];
    aiReady.value = data.ai_ready !== false;
  } catch (error) {
    if (!quiet) hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const isAuditor = agent => agent.kind === 'auditor';
// The Auditor is for administrators only (the API says so in allowed).
const canChange = agent => !isAuditor(agent) || agent.allowed;

const replace = agent => {
  agents.value = agents.value.map(item =>
    item.kind === agent.kind ? agent : item
  );
};

const save = async (kind, fields) => {
  saving.value = kind;
  try {
    const { data } = await AiTeamAgentsAPI.update(kind, fields);
    replace(data);
    delete drafts[kind];
    useAlert(t('CRM_AI_TEAM.SETTINGS.SAVED'));
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR')));
  } finally {
    saving.value = '';
  }
};

// The switch saves at once; the other fields wait for Salvar.
const toggle = agent => save(agent.kind, { enabled: !agent.enabled });

const change = (kind, field, value) => {
  drafts[kind] = { ...(drafts[kind] || {}), [field]: value };
};

// Critérios e horário of the Auditor: the dialog of the audit.
const setup = ref(null);
const setupError = ref(false);
const setupDialog = ref(null);
const loadSetup = async () => {
  setupError.value = false;
  try {
    const { data } = await CrmAiAuditAPI.show();
    setup.value = data;
  } catch (error) {
    setupError.value = true;
  }
};
const isConfiguring = computed(
  () => route.query?.configurar === AUDITOR_SETUP_QUERY
);
const openSetup = () => {
  if (!isConfiguring.value) {
    router.push({ query: { ...route.query, configurar: AUDITOR_SETUP_QUERY } });
  }
};
// Closing it (Fechar, Esc, a click outside) takes ?configurar= off and reads
// the Auditor again: its switch may have changed in the dialog.
const onSetupClosed = () => {
  if (isConfiguring.value) {
    router.replace({ query: { ...route.query, configurar: undefined } });
  }
  load({ quiet: true });
};
const auditor = computed(() =>
  agents.value.find(agent => agent.kind === 'auditor')
);
watch(
  () => isConfiguring.value && Boolean(auditor.value?.allowed),
  async (open, wasOpen) => {
    if (open) loadSetup();
    await nextTick();
    if (open) setupDialog.value?.open();
    else if (wasOpen) setupDialog.value?.close();
  },
  { immediate: true }
);
const onSetupSaved = data => {
  setup.value = data;
  load({ quiet: true });
};

const limitValue = value => {
  if (value === '' || value === null || value === undefined) return null;
  const number = Number(value);
  return Number.isFinite(number) && number >= 0 ? Math.floor(number) : null;
};

onMounted(load);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_TEAM.SETTINGS.TITLE')"
    :description="t('CRM_AI_TEAM.SETTINGS.DESCRIPTION')"
  >
    <template #tabs>
      <AiTeamTabs />
    </template>
    <p class="m-0 text-sm text-n-slate-11">
      {{ t('CRM_AI_TEAM.SETTINGS.COST') }}
    </p>
    <p
      v-if="!isLoading && !aiReady"
      class="m-0 p-3 text-sm rounded-lg bg-n-amber-2 text-n-amber-11"
    >
      {{ t('CRM_AI_TEAM.AI_NOT_READY') }}
    </p>
    <div v-if="isLoading" class="flex justify-center py-10"><Spinner /></div>
    <div v-else-if="hasError" class="flex flex-col items-start gap-2">
      <p class="m-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_TEAM.LOAD_ERROR') }}
      </p>
      <Button
        size="sm"
        variant="faded"
        color="slate"
        :label="t('CRM_AI_TEAM.RETRY')"
        @click="load"
      />
    </div>
    <ul v-else class="grid gap-3 p-0 m-0 list-none md:grid-cols-2">
      <li
        v-for="agent in sorted"
        :key="agent.kind"
        class="flex flex-col min-w-0 gap-3 p-4 rounded-xl outline outline-1 outline-n-weak bg-n-solid-1"
        :data-testid="`ai-team-agent-${agent.kind}`"
      >
        <div class="flex items-start justify-between min-w-0 gap-3">
          <div class="flex flex-col min-w-0 gap-1">
            <h3
              class="flex flex-wrap items-center gap-2 m-0 text-sm font-medium break-words text-n-slate-12"
            >
              {{ nameOf(agent.kind) }}
              <span
                v-if="!agent.available"
                class="px-1.5 py-0.5 text-xs font-normal rounded bg-n-alpha-2 text-n-slate-11"
              >
                {{ t('CRM_AI_TEAM.SETTINGS.COMING_SOON') }}
              </span>
            </h3>
            <p class="m-0 text-sm break-words text-n-slate-11">
              {{ descriptionOf(agent.kind) }}
            </p>
          </div>
          <Switch
            v-if="agent.available"
            :model-value="agent.enabled"
            :disabled="saving === agent.kind || !canChange(agent)"
            :aria-label="
              t('CRM_AI_TEAM.SETTINGS.SWITCH', { name: nameOf(agent.kind) })
            "
            class="mt-0.5"
            @update:model-value="toggle(agent)"
          />
        </div>
        <p
          v-if="agent.chat !== false"
          class="m-0 text-xs break-words text-n-slate-11"
        >
          {{ t('CRM_AI_TEAM.SETTINGS.WHO', { who: whoOf(agent) }) }}
        </p>
        <template v-if="agent.available">
          <div
            v-if="isAuditor(agent)"
            class="flex flex-col items-start min-w-0 gap-2"
          >
            <p
              class="m-0 text-xs break-words text-n-slate-11"
              data-testid="ai-team-auditor-note"
            >
              {{ t('CRM_AI_TEAM.SETTINGS.AUDITOR_NOTE') }}
            </p>
            <Button
              v-if="canChange(agent)"
              size="sm"
              variant="faded"
              type="button"
              icon="i-lucide-settings-2"
              data-testid="ai-team-auditor-setup"
              :label="t('CRM_AI_TEAM.SETTINGS.AUDITOR_SETUP')"
              @click="openSetup"
            />
          </div>
          <p
            v-else-if="!agent.acts"
            class="m-0 text-xs break-words text-n-slate-11"
            :data-testid="`ai-team-read-only-${agent.kind}`"
          >
            {{
              agent.suggests
                ? t('CRM_AI_TEAM.SETTINGS.SUGGEST_ONLY')
                : t('CRM_AI_TEAM.SETTINGS.READ_ONLY')
            }}
          </p>
          <fieldset
            v-else
            class="flex flex-col min-w-0 gap-3 p-0 m-0 border-0"
            :disabled="!agent.enabled"
          >
            <legend class="mb-1 text-xs font-medium text-n-slate-12">
              {{ t('CRM_AI_TEAM.SETTINGS.AUTONOMY') }}
            </legend>
            <label
              v-for="value in AUTONOMIES"
              :key="value"
              class="flex items-start gap-2 text-sm text-n-slate-12"
            >
              <input
                type="radio"
                class="mt-1"
                :name="`autonomy-${agent.kind}`"
                :value="value"
                :checked="agent.autonomy === value"
                @change="change(agent.kind, 'autonomy', value)"
              />
              <span class="flex flex-col min-w-0">
                {{ autonomyLabel(value) }}
                <span class="text-xs text-n-slate-11">
                  {{ autonomyHelp(value) }}
                </span>
              </span>
            </label>
            <div
              v-if="agent.autonomy !== 'suggest'"
              class="grid gap-3 grid-cols-1 xs:grid-cols-2"
            >
              <label class="flex flex-col gap-1 text-xs text-n-slate-11">
                {{ t('CRM_AI_TEAM.SETTINGS.DAILY_LIMIT') }}
                <input
                  type="number"
                  min="0"
                  class="!mb-0"
                  :value="agent.daily_limit"
                  @input="
                    change(
                      agent.kind,
                      'daily_limit',
                      limitValue($event.target.value)
                    )
                  "
                />
              </label>
              <label class="flex flex-col gap-1 text-xs text-n-slate-11">
                {{ t('CRM_AI_TEAM.SETTINGS.MONTHLY_LIMIT') }}
                <input
                  type="number"
                  min="0"
                  class="!mb-0"
                  :value="agent.monthly_limit"
                  @input="
                    change(
                      agent.kind,
                      'monthly_limit',
                      limitValue($event.target.value)
                    )
                  "
                />
              </label>
            </div>
            <label
              v-if="agent.autonomy !== 'suggest'"
              class="flex items-start gap-2 text-sm text-n-slate-12"
            >
              <input
                type="checkbox"
                class="mt-1"
                :checked="agent.business_hours_only"
                @change="
                  change(
                    agent.kind,
                    'business_hours_only',
                    $event.target.checked
                  )
                "
              />
              {{ t('CRM_AI_TEAM.SETTINGS.BUSINESS_HOURS') }}
            </label>
            <Button
              v-if="isDirty(agent.kind)"
              size="sm"
              class="self-start"
              :label="t('CRM_AI_TEAM.SETTINGS.SAVE')"
              :is-loading="saving === agent.kind"
              @click="save(agent.kind, drafts[agent.kind])"
            />
          </fieldset>
          <AiTeamInstructions
            v-if="agent.instructions"
            :agent="agent"
            :disabled="!canChange(agent)"
            @saved="replace"
          />
          <p
            v-else
            class="m-0 text-xs break-words text-n-slate-11"
            :data-testid="`ai-team-instructions-fixed-${agent.kind}`"
          >
            {{ t('CRM_AI_TEAM.SETTINGS.INSTRUCTIONS_FIXED') }}
          </p>
        </template>
      </li>
    </ul>
    <AiAuditSetupDialog
      ref="setupDialog"
      :setup="setup"
      :error="setupError"
      @retry="loadSetup"
      @changed="loadSetup"
      @saved="onSetupSaved"
      @close="onSetupClosed"
    />
  </CrmPageLayout>
</template>
