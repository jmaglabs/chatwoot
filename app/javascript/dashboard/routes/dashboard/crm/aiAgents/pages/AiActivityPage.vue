<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import AiAuditConversations from '../components/AiAuditConversations.vue';
import AiAuditEvolution from '../components/AiAuditEvolution.vue';
import AiAuditMySummary from '../components/AiAuditMySummary.vue';
import AiAuditReport from '../components/AiAuditReport.vue';
import AiAuditSetupDialog from '../components/AiAuditSetupDialog.vue';
import AiBackgroundRunsList from '../components/AiBackgroundRunsList.vue';
import AiPageTabs from '../components/AiPageTabs.vue';
import AiRunsList from '../components/AiRunsList.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmAiCosts from '../../../settings/crmAi/Index.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import AttendanceHistory from '../../attendance/AttendanceHistory.vue';
import {
  ACTIVITY_TABS,
  ROUTES,
  RUN_VIEWS,
  activityQuery,
  activityTab,
  runView,
} from '../helpers';
import { HISTORY_TYPES } from '../audit';

// Agente de IA > Uso e auditoria da IA. One page, one row of tabs:
// - Resumo do dia: the audit report of a day (?dia=) and the evolution of
//   the scores.
// - Conversas: the conversations from a day on and their audit; the ones
//   without one are audited by hand from here.
// - Execuções: what the AI did with each customer message and why it failed
//   or, with the Tipo filter (?ver=segundo-plano), the AI work that is not a
//   customer reply (learning, reviews, the audits...).
// - Histórico: what the AI passed to the team and is over (it came from
//   Atendimento, with its Tipo filter and ?conversation=).
// - Custos: what the AI spent and the optional monthly limit.
// "Configurar auditoria" opens the criteria and how the daily audit runs in a
// dialog (?configurar=1, so a link opens it too).
// Every tab is for administrators. An attendant sees only their own audit
// summary, when the administrator shares it (otherwise a notice says so).
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const currentRole = useMapGetter('getCurrentRole');

const isAdmin = computed(() => currentRole.value === 'administrator');

// Literal keys, so the i18n checks see every text.
const tabTexts = () => ({
  [ACTIVITY_TABS.SUMMARY]: {
    label: t('CRM_AI_ACTIVITY.TABS.SUMMARY'),
    help: t('CRM_AI_ACTIVITY.HELP.SUMMARY'),
  },
  [ACTIVITY_TABS.CONVERSATIONS]: {
    label: t('CRM_AI_ACTIVITY.TABS.CONVERSATIONS'),
    help: t('CRM_AI_ACTIVITY.HELP.CONVERSATIONS'),
  },
  [ACTIVITY_TABS.RUNS]: {
    label: t('CRM_AI_ACTIVITY.TABS.RUNS'),
    help: t('CRM_AI_ACTIVITY.HELP.RUNS'),
  },
  [ACTIVITY_TABS.HISTORY]: {
    label: t('CRM_AI_ACTIVITY.TABS.HISTORY'),
    help: t('CRM_AI_ACTIVITY.HELP.HISTORY'),
  },
  [ACTIVITY_TABS.COSTS]: {
    label: t('CRM_AI_ACTIVITY.TABS.COSTS'),
    help: t('CRM_AI_ACTIVITY.HELP.COSTS'),
  },
});

const activeKey = computed(() => activityTab(route.query));
const tabs = computed(() => {
  const texts = tabTexts();
  return Object.values(ACTIVITY_TABS).map(key => ({
    key,
    label: texts[key].label,
  }));
});

// Execuções: Mensagens (the runs of each customer message) or Em segundo
// plano (the background work).
const view = computed(() => runView(route.query));
const isBackground = computed(
  () =>
    activeKey.value === ACTIVITY_TABS.RUNS &&
    view.value === RUN_VIEWS.BACKGROUND
);
const views = computed(() => [
  { key: RUN_VIEWS.MESSAGES, label: t('CRM_AI_ACTIVITY.RUN_VIEWS.MESSAGES') },
  {
    key: RUN_VIEWS.BACKGROUND,
    label: t('CRM_AI_ACTIVITY.RUN_VIEWS.BACKGROUND'),
  },
]);
const activeHelp = computed(() =>
  isBackground.value
    ? t('CRM_AI_ACTIVITY.HELP.BACKGROUND')
    : tabTexts()[activeKey.value].help
);

// Filters that belong to one tab (or one view of Execuções) only.
const TAB_FILTERS = {
  dia: undefined,
  type: undefined,
  conversation: undefined,
  de: undefined,
  ate: undefined,
  situacao: undefined,
  pagina: undefined,
  ver: undefined,
  tipo: undefined,
  periodo: undefined,
  failures: undefined,
  agent: undefined,
  days: undefined,
};

// A click on a tab is a new step in the history (Back returns to the other
// tab); fixing the address (an old tab, a missing ?aba=) only replaces it.
const openTab = key => {
  if (route.query.aba === key) return;
  router.push({
    query: { ...route.query, ...TAB_FILTERS, aba: key, configurar: undefined },
  });
};
const selectView = key => {
  if (key === view.value) return;
  router.push({
    query: {
      ...route.query,
      ...TAB_FILTERS,
      aba: ACTIVITY_TABS.RUNS,
      ver: key === RUN_VIEWS.BACKGROUND ? key : undefined,
    },
  });
};

// The route guard fixes the address on entry; a link to this same page (menu,
// old /ai-runs) does not run it again, so keep the address right here too.
// Only while on this page: when leaving, the route already is the next one.
watch(
  () => isAdmin.value && route.name === ROUTES.ACTIVITY && route.query,
  query => {
    if (!query) return;
    const fixed = activityQuery(query);
    const same = Object.keys(fixed).every(key => fixed[key] === query[key]);
    if (!same) router.replace({ query: fixed });
  },
  { immediate: true }
);

// Audit settings and criteria: loaded when a tab of the audit opens (or the
// dialog), again after each change.
const AUDIT_KEYS = [ACTIVITY_TABS.SUMMARY, ACTIVITY_TABS.CONVERSATIONS];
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

const setupDialog = ref(null);
const isConfiguring = computed(() => route.query.configurar === '1');
const openSetup = () => {
  if (!isConfiguring.value) {
    router.push({ query: { ...route.query, configurar: '1' } });
  }
};
// Closing the dialog (Fechar, Esc, a click outside) takes ?configurar= off.
const onSetupClosed = () => {
  if (isConfiguring.value) {
    router.replace({ query: { ...route.query, configurar: undefined } });
  }
};
watch(
  () => isAdmin.value && isConfiguring.value,
  async (open, wasOpen) => {
    await nextTick();
    if (open) setupDialog.value?.open();
    // Only a dialog that was open closes (a closed one has nothing to close).
    else if (wasOpen) setupDialog.value?.close();
  },
  { immediate: true }
);
watch(
  () =>
    isAdmin.value &&
    (AUDIT_KEYS.includes(activeKey.value) || isConfiguring.value),
  open => {
    if (open && !setup.value) loadSetup();
  },
  { immediate: true }
);

const isOff = computed(() => setup.value && !setup.value.setting?.enabled);

// Histórico: the Tipo filter and the conversation stay in the address, so a
// link (the bell, a notification) opens the same view.
const isHistory = computed(() => activeKey.value === ACTIVITY_TABS.HISTORY);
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
    <template #actions>
      <Button
        data-testid="audit-configure"
        :label="t('CRM_AI_ACTIVITY.CONFIGURE')"
        icon="i-lucide-settings-2"
        variant="faded"
        size="sm"
        type="button"
        @click="openSetup"
      />
    </template>
    <template #tabs>
      <div class="w-full min-w-0 sm:w-auto">
        <AiPageTabs
          :tabs="tabs"
          :active="activeKey"
          testid-prefix="activity-tab"
          @select="openTab"
        />
      </div>
    </template>
    <AiSetupWarning />
    <p class="m-0 text-sm text-n-slate-11" data-testid="activity-tab-help">
      {{ activeHelp }}
    </p>
    <p
      v-if="isOff && AUDIT_KEYS.includes(activeKey)"
      data-testid="audit-off-notice"
      class="flex flex-wrap items-center m-0 text-sm gap-x-2 gap-y-1 text-n-amber-11"
    >
      <span class="break-words">{{ t('CRM_AI_AUDIT.OFF_NOTICE') }}</span>
      <button
        type="button"
        class="p-0 font-medium bg-transparent border-0 text-n-blue-11 hover:underline"
        @click="openSetup"
      >
        {{ t('CRM_AI_AUDIT.OPEN_SETUP') }}
      </button>
    </p>

    <template v-if="activeKey === ACTIVITY_TABS.SUMMARY">
      <AiAuditReport />
      <AiAuditEvolution />
    </template>
    <AiAuditConversations
      v-else-if="activeKey === ACTIVITY_TABS.CONVERSATIONS"
      @configure="openSetup"
    />
    <template v-else-if="activeKey === ACTIVITY_TABS.RUNS">
      <div class="flex flex-wrap items-center min-w-0 gap-2">
        <span class="text-sm break-words text-n-slate-11">
          {{ t('CRM_AI_ACTIVITY.RUN_VIEWS.LABEL') }}
        </span>
        <div class="w-full min-w-0 sm:w-auto">
          <AiPageTabs
            :tabs="views"
            :active="view"
            testid-prefix="runs-view"
            @select="selectView"
          />
        </div>
      </div>
      <AiBackgroundRunsList v-if="isBackground" />
      <AiRunsList v-else />
    </template>
    <CrmAiCosts v-else-if="activeKey === ACTIVITY_TABS.COSTS" />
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
    <AiAuditSetupDialog
      ref="setupDialog"
      :setup="setup"
      :error="setupError"
      @retry="loadSetup"
      @changed="loadSetup"
      @saved="data => (setup = data)"
      @close="onSetupClosed"
    />
  </CrmPageLayout>
  <CrmPageLayout
    v-else
    :title="t('CRM_AI_AUDIT.MINE.TITLE')"
    :description="t('CRM_AI_AUDIT.MINE.INTRO')"
  >
    <AiAuditMySummary />
  </CrmPageLayout>
</template>
