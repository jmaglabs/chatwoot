<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import AiTeamAgentDialog from '../components/AiTeamAgentDialog.vue';
import AiTeamPageLayout from '../components/AiTeamPageLayout.vue';
import {
  AGENT_KINDS,
  ANALYZE_TAB_QUERY,
  SETUP_QUERIES,
  agentNameKey,
  apiError,
  curatorTabOf,
  keyOf,
} from '../helpers';

// Agentes da Equipe de IA (administrators): a short card per agent, with its
// switch (it saves at once), a summary of its autonomy and of its
// Instruções personalizadas, and "Ver detalhes e editar", which opens the
// agent's dialog: everything else is edited there and waits for Salvar.
// Agents that are not in this version show as "Em breve".
// The Curador, Auditor e Treinador is one card for three agents of the API:
// the Curador (Aprender: knowledge suggestions), the Auditor (Avaliar: the
// daily audit) and the Treinador (the report of what customers repeat, in the
// Central, with no switch of its own: own_switch false), which say
// merged_into: 'curator'. One reading of a conversation does both parts.
// The card has a switch for each part, how often it reads and
// "Analisar um período"; its dialog has them in tabs, with the criteria and the
// instructions of each part. ?configurar=curator opens it in Geral,
// ?configurar=auditor (the old "Configurar auditoria" links) in Avaliar and
// &aba= in any other tab. Only administrators change them.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const agents = ref([]);
const aiReady = ref(true);
const isLoading = ref(true);
const hasError = ref(false);
const saving = ref('');

// The agents shown inside the card of another one have no card.
const sorted = computed(() =>
  AGENT_KINDS.map(kind =>
    agents.value.find(agent => agent.kind === kind)
  ).filter(agent => agent && !agent.merged_into)
);
// The part with its own switch shown inside this card (the Auditor in the
// Curador's), or null.
const partnerOf = agent =>
  agents.value.find(
    item => item.merged_into === agent?.kind && item.own_switch !== false
  ) || null;
// The card that shows an agent: its own or the one it is merged into.
const hostKind = kind =>
  agents.value.find(agent => agent.kind === kind)?.merged_into || kind;

const upper = kind => keyOf(kind, AGENT_KINDS);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const nameOf = kind => t(agentNameKey(kind));
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const descriptionOf = kind =>
  t(`CRM_AI_TEAM.AGENTS.${upper(kind)}.DESCRIPTION`);

const isAuditor = agent => agent.kind === 'auditor';
const isCurator = agent => agent.kind === 'curator';
const opensByAddress = agent => SETUP_QUERIES.includes(agent.kind);
// The Auditor and the Curador are for administrators only (the API says so in allowed).
const canChange = agent => !opensByAddress(agent) || agent.allowed;
const canEdit = agent =>
  canChange(agent) &&
  (agent.acts || agent.instructions || opensByAddress(agent));

// The summary of the card: how far it acts and its instructions.
const autonomySummary = agent => {
  if (isAuditor(agent)) return t('CRM_AI_TEAM.SETTINGS.SUMMARY.AUDITS');
  if (isCurator(agent) && agent.autonomy === 'auto')
    return t('CRM_AI_TEAM.CURATOR.SUMMARY_SAVES_ALONE');
  if (agent.acts)
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    return t(
      `CRM_AI_TEAM.SETTINGS.${(agent.autonomy || 'suggest').toUpperCase()}`
    );
  return agent.suggests
    ? t('CRM_AI_TEAM.SETTINGS.SUGGEST')
    : t('CRM_AI_TEAM.SETTINGS.SUMMARY.READ_ONLY');
};
// The two parts of the Curador e Auditor, on its card.
const partLabel = agent =>
  isAuditor(agent)
    ? t('CRM_AI_TEAM.CURATOR.EVALUATE')
    : t('CRM_AI_TEAM.CURATOR.LEARN');
const partSwitchLabel = agent =>
  isAuditor(agent)
    ? t('CRM_AI_TEAM.CURATOR.EVALUATE_SWITCH')
    : t('CRM_AI_TEAM.CURATOR.LEARN_SWITCH');

const instructionsSummary = agent => {
  // The Curador: how often it reads instead of its (fixed) instructions.
  if (isCurator(agent) && agent.learning) {
    if (agent.learning.schedule === 'on_demand') {
      return t('CRM_AI_TEAM.CURATOR.SUMMARY_ON_DEMAND');
    }
    if (agent.learning.schedule === 'resolve') {
      return t('CRM_AI_TEAM.CURATOR.SUMMARY_RESOLVE');
    }
    return agent.learning.daily_limit == null
      ? t('CRM_AI_TEAM.CURATOR.SUMMARY_DAILY_ALL')
      : t(
          'CRM_AI_TEAM.CURATOR.SUMMARY_DAILY',
          { count: agent.learning.daily_limit },
          agent.learning.daily_limit
        );
  }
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
const currentPartner = computed(() => partnerOf(currentAgent.value));
const openDialog = async (kind, tab) => {
  current.value = hostKind(kind);
  await nextTick();
  isOpen.value = true;
  dialog.value?.open(tab);
};

// The agent whose dialog the address asks for (?configurar=auditor|curator).
const configuring = computed(() =>
  SETUP_QUERIES.includes(route.query?.configurar) ? route.query.configurar : ''
);
const configured = computed(() =>
  agents.value.find(agent => agent.kind === configuring.value)
);
// The Auditor and the Curador of an administrator open through the address.
const openAgent = (agent, aba) => {
  if (opensByAddress(agent) && agent.allowed) {
    if (hostKind(configuring.value) !== agent.kind) {
      router.push({ query: { ...route.query, configurar: agent.kind, aba } });
    }
    return;
  }
  openDialog(agent.kind);
};
watch(
  () => (configured.value?.allowed ? configuring.value : ''),
  (kind, wasKind) => {
    const tab = curatorTabOf(route.query);
    // From one part to the other of the same card: the dialog is already open.
    if (kind && isOpen.value && hostKind(kind) === current.value) {
      dialog.value?.showTab(tab);
    } else if (kind) openDialog(kind, tab);
    else if (wasKind && isOpen.value) dialog.value?.close();
  },
  { immediate: true }
);
// Another tab in the address while the dialog is open: what was typed stays.
watch(
  () => route.query?.aba,
  aba => {
    if (aba && configuring.value && isOpen.value) {
      dialog.value?.showTab(curatorTabOf(route.query));
    }
  }
);

// Closing (Cancelar, Esc, a click outside, after Salvar) takes ?configurar=
// and &aba= off; the Auditor and the Curador are read again (the audit setup may change
// the switch, a reading the last run).
const onClosed = () => {
  isOpen.value = false;
  if (SETUP_QUERIES.includes(current.value) || currentPartner.value) {
    if (configuring.value) {
      router.replace({
        query: { ...route.query, configurar: undefined, aba: undefined },
      });
    }
    load({ quiet: true });
  }
};

onMounted(load);
</script>

<template>
  <AiTeamPageLayout :intro="t('CRM_AI_TEAM.SETTINGS.DESCRIPTION')">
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
            v-if="agent.available && !partnerOf(agent)"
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
            v-if="partnerOf(agent)"
            class="flex flex-wrap min-w-0 gap-x-6 gap-y-2 p-0 m-0 list-none"
            :data-testid="`ai-team-parts-${agent.kind}`"
          >
            <li
              v-for="part in [agent, partnerOf(agent)]"
              :key="part.kind"
              class="flex items-center min-w-0 gap-2"
              :data-testid="`ai-team-part-${part.kind}`"
            >
              <Switch
                :model-value="part.enabled"
                :disabled="saving === part.kind || !canChange(part)"
                :aria-label="partSwitchLabel(part)"
                @update:model-value="toggle(part)"
              />
              <span class="text-sm break-words text-n-slate-12">
                {{ partLabel(part) }}
              </span>
            </li>
          </ul>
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
          <div class="flex flex-wrap min-w-0 gap-2">
            <Button
              size="sm"
              variant="faded"
              color="slate"
              type="button"
              class="max-w-full"
              icon="i-lucide-sliders-horizontal"
              :data-testid="`ai-team-open-${agent.kind}`"
              :label="
                canEdit(agent)
                  ? t('CRM_AI_TEAM.SETTINGS.DETAILS_EDIT')
                  : t('CRM_AI_TEAM.SETTINGS.DETAILS')
              "
              @click="openAgent(agent)"
            />
            <Button
              v-if="isCurator(agent) && agent.allowed"
              size="sm"
              variant="faded"
              type="button"
              class="max-w-full"
              icon="i-lucide-book-open-check"
              data-testid="ai-team-curator-analyze-open"
              :label="t('CRM_AI_TEAM.CURATOR.ANALYZE')"
              @click="openAgent(agent, ANALYZE_TAB_QUERY)"
            />
          </div>
        </template>
      </li>
    </ul>
    <AiTeamAgentDialog
      ref="dialog"
      :agent="currentAgent"
      :partner="currentPartner"
      @saved="replace"
      @setup-saved="load({ quiet: true })"
      @close="onClosed"
    />
  </AiTeamPageLayout>
</template>
