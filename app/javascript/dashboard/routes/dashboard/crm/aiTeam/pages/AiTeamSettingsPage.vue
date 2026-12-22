<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import AiTeamAgentDialog from '../components/AiTeamAgentDialog.vue';
import AiTeamTabs from '../components/AiTeamTabs.vue';
import {
  AGENT_KINDS,
  AUDITOR_SETUP_QUERY,
  agentNameKey,
  apiError,
  keyOf,
} from '../helpers';

// Agentes da Equipe de IA (administrators): a short card per agent, with its
// switch (it saves at once), a summary of its autonomy and of its
// Instruções personalizadas, and "Ver detalhes e editar", which opens the
// agent's dialog: everything else is edited there and waits for Salvar.
// Agents that are not in this version show as "Em breve".
// The Auditor's switch is the daily audit's; its dialog has the criteria and
// the schedule too (?configurar=auditor, so the old "Configurar auditoria"
// links open it). Only administrators change it.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const agents = ref([]);
const aiReady = ref(true);
const isLoading = ref(true);
const hasError = ref(false);
const saving = ref('');

const sorted = computed(() =>
  AGENT_KINDS.map(kind =>
    agents.value.find(agent => agent.kind === kind)
  ).filter(Boolean)
);

const upper = kind => keyOf(kind, AGENT_KINDS);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const nameOf = kind => t(agentNameKey(kind));
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const descriptionOf = kind =>
  t(`CRM_AI_TEAM.AGENTS.${upper(kind)}.DESCRIPTION`);

const isAuditor = agent => agent.kind === 'auditor';
// The Auditor is for administrators only (the API says so in allowed).
const canChange = agent => !isAuditor(agent) || agent.allowed;
const canEdit = agent =>
  canChange(agent) && (agent.acts || agent.instructions || isAuditor(agent));

// The summary of the card: how far it acts and its instructions.
const autonomySummary = agent => {
  if (isAuditor(agent)) return t('CRM_AI_TEAM.SETTINGS.SUMMARY.AUDITS');
  if (agent.acts)
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    return t(
      `CRM_AI_TEAM.SETTINGS.${(agent.autonomy || 'suggest').toUpperCase()}`
    );
  return agent.suggests
    ? t('CRM_AI_TEAM.SETTINGS.SUGGEST')
    : t('CRM_AI_TEAM.SETTINGS.SUMMARY.READ_ONLY');
};
const instructionsSummary = agent => {
  if (!agent.instructions) return t('CRM_AI_TEAM.SETTINGS.SUMMARY.FIXED');
  return agent.custom_instructions
    ? t('CRM_AI_TEAM.SETTINGS.SUMMARY.CUSTOM')
    : t('CRM_AI_TEAM.SETTINGS.SUMMARY.NO_CUSTOM');
};

// quiet: refresh the cards without the spinner (after the audit setup).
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

const replace = agent => {
  agents.value = agents.value.map(item =>
    item.kind === agent.kind ? agent : item
  );
};

// The switch saves at once.
const toggle = async agent => {
  saving.value = agent.kind;
  try {
    const { data } = await AiTeamAgentsAPI.update(agent.kind, {
      enabled: !agent.enabled,
    });
    replace(data);
    useAlert(t('CRM_AI_TEAM.SETTINGS.SAVED'));
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR')));
  } finally {
    saving.value = '';
  }
};

// The agent's dialog.
const dialog = ref(null);
const current = ref('');
const isOpen = ref(false);
const currentAgent = computed(() =>
  agents.value.find(agent => agent.kind === current.value)
);
const openDialog = async kind => {
  current.value = kind;
  await nextTick();
  isOpen.value = true;
  dialog.value?.open();
};

const isConfiguring = computed(
  () => route.query?.configurar === AUDITOR_SETUP_QUERY
);
const auditor = computed(() =>
  agents.value.find(agent => agent.kind === 'auditor')
);
// The Auditor of an administrator opens through the address (old links).
const openAgent = agent => {
  if (isAuditor(agent) && agent.allowed) {
    if (!isConfiguring.value) {
      router.push({
        query: { ...route.query, configurar: AUDITOR_SETUP_QUERY },
      });
    }
    return;
  }
  openDialog(agent.kind);
};
watch(
  () => isConfiguring.value && Boolean(auditor.value?.allowed),
  (open, wasOpen) => {
    if (open) openDialog('auditor');
    else if (wasOpen && isOpen.value) dialog.value?.close();
  },
  { immediate: true }
);

// Closing (Cancelar, Esc, a click outside, after Salvar) takes ?configurar=
// off; the Auditor is read again, since its switch may change in the setup.
const onClosed = () => {
  isOpen.value = false;
  if (current.value === 'auditor') {
    if (isConfiguring.value) {
      router.replace({ query: { ...route.query, configurar: undefined } });
    }
    load({ quiet: true });
  }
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
        <template v-if="agent.available">
          <ul
            class="flex flex-wrap min-w-0 gap-2 p-0 m-0 list-none"
            :data-testid="`ai-team-summary-${agent.kind}`"
          >
            <li
              class="px-2 py-0.5 text-xs break-words rounded-md bg-n-alpha-2 text-n-slate-12"
              :data-testid="`ai-team-autonomy-${agent.kind}`"
            >
              {{ autonomySummary(agent) }}
            </li>
            <li
              class="px-2 py-0.5 text-xs break-words rounded-md bg-n-alpha-2 text-n-slate-11"
              :data-testid="`ai-team-instructions-summary-${agent.kind}`"
            >
              {{ instructionsSummary(agent) }}
            </li>
          </ul>
          <Button
            size="sm"
            variant="faded"
            color="slate"
            type="button"
            class="self-start max-w-full"
            icon="i-lucide-sliders-horizontal"
            :data-testid="`ai-team-open-${agent.kind}`"
            :label="
              canEdit(agent)
                ? t('CRM_AI_TEAM.SETTINGS.DETAILS_EDIT')
                : t('CRM_AI_TEAM.SETTINGS.DETAILS')
            "
            @click="openAgent(agent)"
          />
        </template>
      </li>
    </ul>
    <AiTeamAgentDialog
      ref="dialog"
      :agent="currentAgent"
      @saved="replace"
      @setup-saved="load({ quiet: true })"
      @close="onClosed"
    />
  </CrmPageLayout>
</template>
