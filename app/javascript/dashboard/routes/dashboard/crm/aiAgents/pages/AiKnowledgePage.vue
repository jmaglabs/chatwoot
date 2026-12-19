<script setup>
import { computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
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
      <!-- Not the shared TabBar: its fixed height cuts or pushes the long
           pt-BR names off a 320px screen. Here each name may wrap. -->
      <div
        role="tablist"
        class="grid w-full grid-cols-2 gap-1 p-0.5 rounded-lg sm:w-auto bg-n-alpha-1 dark:bg-n-solid-1"
      >
        <button
          v-for="tab in tabs"
          :key="tab.key"
          type="button"
          role="tab"
          :aria-selected="tab.key === activeKey"
          :data-testid="`knowledge-tab-${tab.key}`"
          class="px-3 py-1.5 text-sm leading-tight text-center break-words rounded-md border-0 outline outline-1 transition-colors duration-200 hover:text-n-brand"
          :class="
            tab.key === activeKey
              ? 'bg-n-solid-active text-n-blue-11 shadow-sm outline-n-container'
              : 'bg-transparent text-n-slate-10 outline-transparent'
          "
          @click="openTab(tab.key)"
        >
          {{ tab.label }}
        </button>
      </div>
    </template>
    <AiSetupWarning />
    <p class="m-0 text-sm text-n-slate-11" data-testid="knowledge-tab-help">
      {{ activeTab.help }}
    </p>
    <CrmKnowledgeBase v-if="activeKey === KNOWLEDGE_TABS.BASE" />
    <CrmCompanyMemory v-else />
  </CrmPageLayout>
</template>
