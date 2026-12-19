<script setup>
import { computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import AiPageTabs from '../components/AiPageTabs.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmCompanyMemory from '../components/CrmCompanyMemory.vue';
import CrmKnowledgeBase from '../components/CrmKnowledgeBase.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { KNOWLEDGE_TABS, ROUTES, knowledgeTab } from '../helpers';

// Agente de IA > Conhecimento da IA. Two separate things, one page:
// - Base de conhecimento: articles and files; each agent reads the ones it may.
// - Memória da empresa: short facts every agent reads in every reply.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const tabs = computed(() => [
  {
    key: KNOWLEDGE_TABS.BASE,
    label: t('CRM_AI_KNOWLEDGE.TABS.BASE'),
    help: t('CRM_AI_KNOWLEDGE.HELP.BASE'),
  },
  {
    key: KNOWLEDGE_TABS.MEMORY,
    label: t('CRM_AI_KNOWLEDGE.TABS.MEMORY'),
    help: t('CRM_AI_KNOWLEDGE.HELP.MEMORY'),
  },
]);

const activeKey = computed(() => knowledgeTab(route.query));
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
// ?tab=knowledge) does not run it again, so keep the address right here too.
// Only while on this page: when leaving, the route already is the next one.
watch(
  () => route.name === ROUTES.KNOWLEDGE && route.query.aba,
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
    :title="t('CRM_AI_KNOWLEDGE.PAGE_TITLE')"
    :description="t('CRM_AI_KNOWLEDGE.INTRO')"
  >
    <template #tabs>
      <AiPageTabs
        :tabs="tabs"
        :active="activeKey"
        testid-prefix="knowledge-tab"
        @select="openTab"
      />
    </template>
    <AiSetupWarning />
    <p class="m-0 text-sm text-n-slate-11" data-testid="knowledge-tab-help">
      {{ activeTab.help }}
    </p>
    <CrmKnowledgeBase v-if="activeKey === KNOWLEDGE_TABS.BASE" />
    <CrmCompanyMemory v-else />
  </CrmPageLayout>
</template>
