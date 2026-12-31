<script setup>
import { computed, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import Input from 'dashboard/components-next/input/Input.vue';
import AiPageTabs from '../components/AiPageTabs.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmCompanyMemory from '../components/CrmCompanyMemory.vue';
import CrmKnowledgeBase from '../components/CrmKnowledgeBase.vue';
import CrmKnowledgeSuggestions from '../components/CrmKnowledgeSuggestions.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { useKnowledgeSubjects } from '../composables/useKnowledgeSubjects';
import {
  KNOWLEDGE_SUBJECTS,
  KNOWLEDGE_TABS,
  NO_SUBJECT,
  ROUTES,
  knowledgeTab,
} from '../helpers';

// Agente de IA > Cérebro: what the AI knows, in one place.
// - Base de conhecimento: articles and files; each agent reads the ones it may.
// - Memória da empresa: short facts every agent reads in every reply.
// - Para aprovar: what the AI suggests from the conversations.
// The search and the subject filter work on the first two.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { subjectName } = useKnowledgeSubjects();

const pending = ref(0);

const tabs = computed(() => [
  {
    key: KNOWLEDGE_TABS.ALL,
    label: t('CRM_AI_KNOWLEDGE.TABS.ALL'),
    help: t('CRM_AI_KNOWLEDGE.HELP.ALL'),
  },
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
  {
    key: KNOWLEDGE_TABS.REVIEW,
    label: pending.value
      ? t('CRM_AI_KNOWLEDGE.TABS.REVIEW_COUNT', { count: pending.value })
      : t('CRM_AI_KNOWLEDGE.TABS.REVIEW'),
    help: t('CRM_AI_KNOWLEDGE.HELP.REVIEW'),
  },
]);

const activeKey = computed(() => knowledgeTab(route.query));
const activeTab = computed(() =>
  tabs.value.find(tab => tab.key === activeKey.value)
);
const isReview = computed(() => activeKey.value === KNOWLEDGE_TABS.REVIEW);
const showBase = computed(() =>
  [KNOWLEDGE_TABS.ALL, KNOWLEDGE_TABS.BASE].includes(activeKey.value)
);
const showMemory = computed(() =>
  [KNOWLEDGE_TABS.ALL, KNOWLEDGE_TABS.MEMORY].includes(activeKey.value)
);
const showBoth = computed(() => activeKey.value === KNOWLEDGE_TABS.ALL);

const search = ref('');
// '' is every subject.
const subject = ref('');
const counts = reactive({ base: {}, memory: {} });

const shownCounts = computed(() => [
  ...(showBase.value ? [counts.base] : []),
  ...(showMemory.value ? [counts.memory] : []),
]);
const countOf = key =>
  shownCounts.value.reduce((sum, section) => sum + (section[key] || 0), 0);
const totalCount = computed(() =>
  [...KNOWLEDGE_SUBJECTS, NO_SUBJECT].reduce(
    (sum, key) => sum + countOf(key),
    0
  )
);
// Every subject in use, and the chosen one even when it has nothing here.
const filters = computed(() => [
  {
    key: '',
    label: t('CRM_AI_KNOWLEDGE.ALL_SUBJECTS'),
    count: totalCount.value,
  },
  ...[...KNOWLEDGE_SUBJECTS, NO_SUBJECT]
    .map(key => ({ key, label: subjectName(key), count: countOf(key) }))
    .filter(filter => filter.count || filter.key === subject.value),
]);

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
    <div v-if="!isReview && (totalCount || search)" class="flex flex-col gap-3">
      <Input
        v-model="search"
        type="search"
        :placeholder="t('CRM_AI_KNOWLEDGE.SEARCH')"
        :aria-label="t('CRM_AI_KNOWLEDGE.SEARCH')"
        data-testid="knowledge-search"
      />
      <div
        role="group"
        :aria-label="t('CRM_AI_KNOWLEDGE.FILTER_BY_SUBJECT')"
        class="flex flex-wrap gap-1.5"
      >
        <button
          v-for="filter in filters"
          :key="filter.key || 'all'"
          type="button"
          :aria-pressed="subject === filter.key"
          :data-testid="`knowledge-filter-${filter.key || 'all'}`"
          class="inline-flex items-center max-w-full gap-1.5 px-2.5 py-1 text-xs rounded-full border-0 outline outline-1 -outline-offset-1 transition-colors focus-visible:outline-2 focus-visible:outline-n-brand"
          :class="
            subject === filter.key
              ? 'bg-n-solid-active text-n-blue-11 outline-n-blue-9'
              : 'bg-transparent text-n-slate-11 outline-n-weak hover:text-n-slate-12'
          "
          @click="subject = filter.key"
        >
          <span class="min-w-0 truncate">{{ filter.label }}</span>
          <span class="tabular-nums text-n-slate-10">{{ filter.count }}</span>
        </button>
      </div>
    </div>
    <CrmKnowledgeBase
      v-if="showBase"
      :search="search"
      :subject="subject"
      :show-heading="showBoth"
      @subjects="value => (counts.base = value)"
    />
    <CrmCompanyMemory
      v-if="showMemory"
      :search="search"
      :subject="subject"
      :show-heading="showBoth"
      @subjects="value => (counts.memory = value)"
    />
    <!-- Always there: the tab says how many wait. -->
    <CrmKnowledgeSuggestions
      v-show="isReview"
      @count="value => (pending = value)"
    />
  </CrmPageLayout>
</template>
