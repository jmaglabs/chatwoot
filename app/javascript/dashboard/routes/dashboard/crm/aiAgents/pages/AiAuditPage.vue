<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiAuditCriteria from '../components/AiAuditCriteria.vue';
import AiAuditEvolution from '../components/AiAuditEvolution.vue';
import AiAuditMySummary from '../components/AiAuditMySummary.vue';
import AiAuditReport from '../components/AiAuditReport.vue';
import AiAuditSettings from '../components/AiAuditSettings.vue';
import AiPageTabs from '../components/AiPageTabs.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { ROUTES } from '../helpers';
import { AUDIT_TABS, auditTab } from '../audit';

// Agente de IA > Auditoria da IA. Every day, at the time the administrator
// picks, the AI rates the conversations and calls of the day by the criteria
// written here and suggests what each attendant can do better.
// - Relatório do dia: scores, attendants, low scores and tips.
// - Critérios: what to check, and when and how it runs (with the cost).
// - Evolução: the score day by day.
// An attendant sees only their own summary, when the administrator shares it.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const currentRole = useMapGetter('getCurrentRole');

const isAdmin = computed(() => currentRole.value === 'administrator');

const tabs = computed(() => [
  {
    key: AUDIT_TABS.REPORT,
    label: t('CRM_AI_AUDIT.TABS.REPORT'),
    help: t('CRM_AI_AUDIT.HELP.REPORT'),
  },
  {
    key: AUDIT_TABS.CRITERIA,
    label: t('CRM_AI_AUDIT.TABS.CRITERIA'),
    help: t('CRM_AI_AUDIT.HELP.CRITERIA'),
  },
  {
    key: AUDIT_TABS.EVOLUTION,
    label: t('CRM_AI_AUDIT.TABS.EVOLUTION'),
    help: t('CRM_AI_AUDIT.HELP.EVOLUTION'),
  },
]);
const activeKey = computed(() => auditTab(route.query));
const activeTab = computed(() =>
  tabs.value.find(tab => tab.key === activeKey.value)
);

const openTab = (key, { replace = false } = {}) => {
  if (route.query.aba === key) return;
  const to = { query: { ...route.query, aba: key, dia: undefined } };
  if (replace) router.replace(to);
  else router.push(to);
};
watch(
  () => route.name === ROUTES.AUDIT && route.query.aba,
  aba => {
    if (aba !== false && aba !== activeKey.value) {
      openTab(activeKey.value, { replace: true });
    }
  },
  { immediate: true }
);

// Settings and criteria: loaded once, again after each change.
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
onMounted(() => {
  if (isAdmin.value) loadSetup();
});

const isOff = computed(() => setup.value && !setup.value.setting?.enabled);
</script>

<template>
  <CrmPageLayout
    v-if="isAdmin"
    :title="t('CRM_AI_AUDIT.PAGE_TITLE')"
    :description="t('CRM_AI_AUDIT.INTRO')"
  >
    <template #tabs>
      <AiPageTabs
        :tabs="tabs"
        :active="activeKey"
        testid-prefix="audit-tab"
        @select="openTab"
      />
    </template>
    <AiSetupWarning />
    <p class="m-0 text-sm text-n-slate-11" data-testid="audit-tab-help">
      {{ activeTab.help }}
    </p>
    <p
      v-if="isOff && activeKey !== AUDIT_TABS.CRITERIA"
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

    <AiAuditReport v-if="activeKey === AUDIT_TABS.REPORT" />
    <AiAuditEvolution v-else-if="activeKey === AUDIT_TABS.EVOLUTION" />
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
