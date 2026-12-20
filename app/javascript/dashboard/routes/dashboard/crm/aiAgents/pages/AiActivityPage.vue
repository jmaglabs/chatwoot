<script setup>
import { computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import AiBackgroundRunsList from '../components/AiBackgroundRunsList.vue';
import AiPageTabs from '../components/AiPageTabs.vue';
import AiRunsList from '../components/AiRunsList.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmAiCosts from '../../../settings/crmAi/Index.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { ACTIVITY_TABS, ROUTES, activityTab } from '../helpers';

// Agente de IA > Uso da IA. Two views of the same work, one page:
// - Execuções: what the AI did with each customer message and why it failed.
// - Em segundo plano: AI work that is not a customer reply (daily learning,
//   reviews, classifications), with start, end, items, tokens and cost.
// - Custos e uso: what the AI spent and the optional monthly limit.
// Both tabs are for administrators, like the whole page (route meta).
const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const tabs = computed(() => [
  {
    key: ACTIVITY_TABS.RUNS,
    label: t('CRM_AI_ACTIVITY.TABS.RUNS'),
    help: t('CRM_AI_ACTIVITY.HELP.RUNS'),
  },
  {
    key: ACTIVITY_TABS.BACKGROUND,
    label: t('CRM_AI_ACTIVITY.TABS.BACKGROUND'),
    help: t('CRM_AI_ACTIVITY.HELP.BACKGROUND'),
  },
  {
    key: ACTIVITY_TABS.COSTS,
    label: t('CRM_AI_ACTIVITY.TABS.COSTS'),
    help: t('CRM_AI_ACTIVITY.HELP.COSTS'),
  },
]);

const activeKey = computed(() => activityTab(route.query));
const activeTab = computed(() =>
  tabs.value.find(tab => tab.key === activeKey.value)
);

// A click on a tab is a new step in the history (Back returns to the other
// tab); filling a missing ?aba= only completes the current address.
const openTab = (key, { replace = false } = {}) => {
  if (route.query.aba === key) return;
  const to = { query: { ...route.query, aba: key } };
  if (replace) router.replace(to);
  else router.push(to);
};

// The route guard fills ?aba= on entry; a link to this same page (menu, old
// /ai-runs) does not run it again, so keep the address right here too. Only
// while on this page: when leaving, the route already is the next one.
watch(
  () => route.name === ROUTES.ACTIVITY && route.query.aba,
  aba => {
    if (aba !== false && aba !== activeKey.value) {
      openTab(activeKey.value, { replace: true });
    }
  },
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_ACTIVITY.PAGE_TITLE')"
    :description="t('CRM_AI_ACTIVITY.INTRO')"
  >
    <template #tabs>
      <AiPageTabs
        :tabs="tabs"
        :active="activeKey"
        testid-prefix="activity-tab"
        @select="openTab"
      />
    </template>
    <AiSetupWarning />
    <p class="m-0 text-sm text-n-slate-11" data-testid="activity-tab-help">
      {{ activeTab.help }}
    </p>
    <AiRunsList v-if="activeKey === ACTIVITY_TABS.RUNS" />
    <AiBackgroundRunsList v-else-if="activeKey === ACTIVITY_TABS.BACKGROUND" />
    <CrmAiCosts v-else />
  </CrmPageLayout>
</template>
