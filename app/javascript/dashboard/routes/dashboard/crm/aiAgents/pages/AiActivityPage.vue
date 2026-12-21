<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiAuditCriteria from '../components/AiAuditCriteria.vue';
import AiAuditEvolution from '../components/AiAuditEvolution.vue';
import AiAuditMySummary from '../components/AiAuditMySummary.vue';
import AiAuditReport from '../components/AiAuditReport.vue';
import AiAuditSettings from '../components/AiAuditSettings.vue';
import AiBackgroundRunsList from '../components/AiBackgroundRunsList.vue';
import AiPageTabs from '../components/AiPageTabs.vue';
import AiRunsList from '../components/AiRunsList.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmAiCosts from '../../../settings/crmAi/Index.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import AttendanceHistory from '../../attendance/AttendanceHistory.vue';
import {
  ACTIVITY_GROUPS,
  ACTIVITY_TABS,
  GROUP_TABS,
  ROUTES,
  activityTab,
  tabGroup,
} from '../helpers';
import { AUDIT_TABS, HISTORY_TYPES } from '../audit';

// Agente de IA > Uso e auditoria da IA. One page, two blocks of tabs:
// - Uso: Execuções (what the AI did with each customer message and why it
//   failed), Em segundo plano (AI work that is not a customer reply) and
//   Custos e uso (what the AI spent and the optional monthly limit).
// - Auditoria: every day, at the time the administrator picks, the AI rates
//   the conversations and calls of the day by the criteria written here.
//   Relatório do dia, Critérios (with when and how it runs), Evolução and
//   Histórico (what the AI passed to the team and is over; it came from
//   Atendimento, with its Tipo filter and ?conversation=).
// Every tab is for administrators. An attendant sees only their own audit
// summary, when the administrator shares it (otherwise a notice says so).
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const currentRole = useMapGetter('getCurrentRole');

const isAdmin = computed(() => currentRole.value === 'administrator');

const groups = computed(() => [
  {
    key: ACTIVITY_GROUPS.USAGE,
    label: t('CRM_AI_ACTIVITY.GROUPS.USAGE'),
    icon: 'i-lucide-gauge',
  },
  {
    key: ACTIVITY_GROUPS.AUDIT,
    label: t('CRM_AI_ACTIVITY.GROUPS.AUDIT'),
    icon: 'i-lucide-clipboard-check',
  },
]);

// Literal keys, so the i18n checks see every text.
const tabTexts = () => ({
  [ACTIVITY_TABS.RUNS]: {
    label: t('CRM_AI_ACTIVITY.TABS.RUNS'),
    help: t('CRM_AI_ACTIVITY.HELP.RUNS'),
  },
  [ACTIVITY_TABS.BACKGROUND]: {
    label: t('CRM_AI_ACTIVITY.TABS.BACKGROUND'),
    help: t('CRM_AI_ACTIVITY.HELP.BACKGROUND'),
  },
  [ACTIVITY_TABS.COSTS]: {
    label: t('CRM_AI_ACTIVITY.TABS.COSTS'),
    help: t('CRM_AI_ACTIVITY.HELP.COSTS'),
  },
  [AUDIT_TABS.REPORT]: {
    label: t('CRM_AI_AUDIT.TABS.REPORT'),
    help: t('CRM_AI_AUDIT.HELP.REPORT'),
  },
  [AUDIT_TABS.CRITERIA]: {
    label: t('CRM_AI_AUDIT.TABS.CRITERIA'),
    help: t('CRM_AI_AUDIT.HELP.CRITERIA'),
  },
  [AUDIT_TABS.EVOLUTION]: {
    label: t('CRM_AI_AUDIT.TABS.EVOLUTION'),
    help: t('CRM_AI_AUDIT.HELP.EVOLUTION'),
  },
  [AUDIT_TABS.HISTORY]: {
    label: t('CRM_AI_AUDIT.TABS.HISTORY'),
    help: t('CRM_AI_AUDIT.HELP.HISTORY'),
  },
});

const activeKey = computed(() => activityTab(route.query));
const activeGroup = computed(() => tabGroup(activeKey.value));
const isAudit = computed(() => activeGroup.value === ACTIVITY_GROUPS.AUDIT);

const tabs = computed(() => {
  const texts = tabTexts();
  return GROUP_TABS[activeGroup.value].map(key => ({
    key,
    label: texts[key].label,
  }));
});
const activeHelp = computed(() => tabTexts()[activeKey.value].help);

// A click on a tab is a new step in the history (Back returns to the other
// tab); filling a missing ?aba= only completes the current address. The day
// of the audit report (?dia=) and the filters of the Histórico (?type=,
// ?conversation=) belong to their tab only.
const openTab = (key, { replace = false } = {}) => {
  if (route.query.aba === key) return;
  const to = {
    query: {
      ...route.query,
      aba: key,
      dia: undefined,
      type: undefined,
      conversation: undefined,
    },
  };
  if (replace) router.replace(to);
  else router.push(to);
};
// A block opens on its first tab.
const openGroup = group => {
  if (group === activeGroup.value) return;
  openTab(GROUP_TABS[group][0]);
};

// The route guard fills ?aba= on entry; a link to this same page (menu, old
// /ai-runs) does not run it again, so keep the address right here too. Only
// while on this page: when leaving, the route already is the next one.
watch(
  () => isAdmin.value && route.name === ROUTES.ACTIVITY && route.query.aba,
  aba => {
    if (aba !== false && aba !== activeKey.value) {
      openTab(activeKey.value, { replace: true });
    }
  },
  { immediate: true }
);

// Audit settings and criteria: loaded the first time the Auditoria block
// opens, again after each change.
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
watch(
  () => isAdmin.value && isAudit.value,
  open => {
    if (open && !setup.value) loadSetup();
  },
  { immediate: true }
);

const isOff = computed(() => setup.value && !setup.value.setting?.enabled);

// Histórico: the Tipo filter and the conversation stay in the address, so a
// link (the bell, a notification) opens the same view.
const isHistory = computed(() => activeKey.value === AUDIT_TABS.HISTORY);
const historyType = computed(() =>
  HISTORY_TYPES.includes(route.query.type) ? route.query.type : 'all'
);
const historyConversation = computed(() => route.query.conversation || null);
const historyTypes = computed(() =>
  HISTORY_TYPES.map(type => ({
    type,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`CRM_ALERTS.FILTER.${type.toUpperCase()}`),
  }))
);
const replaceQuery = changes => {
  const query = { ...route.query, ...changes };
  Object.keys(query).forEach(key => {
    if (query[key] === undefined || query[key] === null) delete query[key];
  });
  router.replace({ query });
};
const selectHistoryType = type =>
  replaceQuery({ type: type === 'all' ? undefined : type });
const clearHistoryConversation = () =>
  replaceQuery({ conversation: undefined });

const historyList = ref(null);
const refreshHistory = () => {
  if (isHistory.value) historyList.value?.refresh();
};
useEmitter(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, refreshHistory);
useEmitter(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, refreshHistory);
useEmitter(BUS_EVENTS.CRM_AI_BUDGET_ALERT_UPDATED, refreshHistory);
</script>

<template>
  <CrmPageLayout
    v-if="isAdmin"
    :title="t('CRM_AI_ACTIVITY.PAGE_TITLE')"
    :description="t('CRM_AI_ACTIVITY.INTRO')"
  >
    <template #tabs>
      <!-- On a phone both rows keep one width (fits 320 px), so the bar does
           not jump when switching between Uso and Auditoria. -->
      <div class="flex flex-col w-[17.5rem] min-w-0 gap-2 sm:w-auto">
        <AiPageTabs
          :tabs="groups"
          :active="activeGroup"
          testid-prefix="activity-group"
          @select="openGroup"
        />
        <AiPageTabs
          :tabs="tabs"
          :active="activeKey"
          :testid-prefix="isAudit ? 'audit-tab' : 'activity-tab'"
          @select="openTab"
        />
      </div>
    </template>
    <AiSetupWarning />
    <p class="m-0 text-sm text-n-slate-11" data-testid="activity-tab-help">
      {{ activeHelp }}
    </p>
    <p
      v-if="
        isAudit &&
        isOff &&
        [AUDIT_TABS.REPORT, AUDIT_TABS.EVOLUTION].includes(activeKey)
      "
      data-testid="audit-off-notice"
      class="flex flex-wrap items-center m-0 text-sm gap-x-2 gap-y-1 text-n-amber-11"
    >
      <span class="break-words">{{ t('CRM_AI_AUDIT.OFF_NOTICE') }}</span>
      <button
        type="button"
        class="p-0 font-medium bg-transparent border-0 text-n-blue-11 hover:underline"
        @click="openTab(AUDIT_TABS.CRITERIA)"
      >
        {{ t('CRM_AI_AUDIT.OPEN_SETUP') }}
      </button>
    </p>

    <AiRunsList v-if="activeKey === ACTIVITY_TABS.RUNS" />
    <AiBackgroundRunsList v-else-if="activeKey === ACTIVITY_TABS.BACKGROUND" />
    <CrmAiCosts v-else-if="activeKey === ACTIVITY_TABS.COSTS" />
    <AiAuditReport v-else-if="activeKey === AUDIT_TABS.REPORT" />
    <AiAuditEvolution v-else-if="activeKey === AUDIT_TABS.EVOLUTION" />
    <template v-else-if="isHistory">
      <div class="flex flex-wrap items-center min-w-0 gap-2">
        <!-- One compact picker, as on Atendimento: it never wraps on a 320px
             phone. -->
        <label
          class="relative inline-flex items-center h-8 max-w-full min-w-0 gap-1 mb-0 text-sm rounded-lg ps-3 bg-n-alpha-2 text-n-slate-11 hover:bg-n-alpha-3 focus-within:outline focus-within:outline-1 focus-within:outline-n-brand"
        >
          <span class="shrink-0">{{ t('CRM_ALERTS.FILTER.TYPE') }}</span>
          <select
            data-testid="history-type-filter"
            :value="historyType"
            :aria-label="t('CRM_ALERTS.FILTER.LABEL')"
            class="!w-auto min-w-0 !h-8 !p-0 ltr:!pr-8 rtl:!pl-8 !m-0 !border-0 !rounded-lg !bg-transparent !bg-none !shadow-none !outline-none appearance-none text-sm font-medium text-n-slate-12 cursor-pointer"
            @change="selectHistoryType($event.target.value)"
          >
            <option
              v-for="option in historyTypes"
              :key="option.type"
              :value="option.type"
            >
              {{ option.label }}
            </option>
          </select>
          <span
            aria-hidden="true"
            class="absolute pointer-events-none i-lucide-chevron-down size-4 end-2.5 text-n-slate-11"
          />
        </label>
        <Button
          v-if="historyConversation"
          data-testid="history-conversation-filter"
          :label="
            t('CRM_ALERTS.FILTER.CONVERSATION', { id: historyConversation })
          "
          icon="i-lucide-x"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          @click="clearHistoryConversation"
        />
      </div>
      <AttendanceHistory
        ref="historyList"
        :type="historyType"
        :conversation-id="historyConversation"
        is-admin
      />
    </template>
    <template v-else>
      <div v-if="setupError" class="flex flex-col items-center gap-3 py-10">
        <p role="alert" class="mb-0 text-sm text-n-ruby-11">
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
      <div v-else-if="!setup" class="flex justify-center py-10">
        <Spinner />
      </div>
      <template v-else>
        <AiAuditCriteria :criteria="setup.criteria" @changed="loadSetup" />
        <AiAuditSettings :data="setup" @saved="data => (setup = data)" />
      </template>
    </template>
  </CrmPageLayout>
  <CrmPageLayout
    v-else
    :title="t('CRM_AI_AUDIT.MINE.TITLE')"
    :description="t('CRM_AI_AUDIT.MINE.INTRO')"
  >
    <AiAuditMySummary />
  </CrmPageLayout>
</template>
