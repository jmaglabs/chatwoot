<script setup>
import { computed, nextTick, reactive, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { LocalStorage } from 'shared/helpers/localStorage';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiPageTabs from '../components/AiPageTabs.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmCompanyMemory from '../components/CrmCompanyMemory.vue';
import CrmKnowledgeBase from '../components/CrmKnowledgeBase.vue';
import CrmKnowledgeMap from '../components/CrmKnowledgeMap.vue';
import CrmKnowledgeSuggestions from '../components/CrmKnowledgeSuggestions.vue';
import AiTeamBrainSetup from '../../aiTeam/components/AiTeamBrainSetup.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { useKnowledgeSubjects } from '../composables/useKnowledgeSubjects';
import {
  KNOWLEDGE_SUBJECTS,
  KNOWLEDGE_TABS,
  KNOWLEDGE_VIEWS,
  KNOWLEDGE_VIEW_STORAGE_KEY,
  NO_SUBJECT,
  ROUTES,
  knowledgeTab,
  knowledgeView,
} from '../helpers';

// Agente de IA > Cérebro: what the AI knows, in one place.
// - Base de conhecimento: articles and files; each agent reads the ones it may.
// - Memória da empresa: short facts every agent reads in every reply.
// - Para aprovar: what the AI suggests from the conversations.
// The AI that learns and sorts is set up at the top (AiTeamBrainSetup).
// The search and the subject filter work on the first two.
// All of it can be seen as a map (the first view) or as that list.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { subjectName } = useKnowledgeSubjects();

const pending = ref(0);
// What it saves or asks about depends on the setup of the Brain.
const suggestions = useTemplateRef('suggestions');
const onSetupChanged = () => suggestions.value?.load({ quiet: true });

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
// tab). Tabs are on the list only: the address keeps it open.
const openTab = key => {
  if (route.query.aba === key) return;
  router.push({
    query: { ...route.query, aba: key, visao: KNOWLEDGE_VIEWS.LIST },
  });
};

const chosenView = ref(LocalStorage.get(KNOWLEDGE_VIEW_STORAGE_KEY));
const view = computed(() => knowledgeView(route.query, chosenView.value));
const isMap = computed(() => view.value === KNOWLEDGE_VIEWS.MAP);
const views = computed(() => [
  {
    key: KNOWLEDGE_VIEWS.LIST,
    label: t('CRM_AI_KNOWLEDGE.MAP.LIST'),
    icon: 'i-lucide-list',
  },
  {
    key: KNOWLEDGE_VIEWS.MAP,
    label: t('CRM_AI_KNOWLEDGE.MAP.MAP'),
    icon: 'i-lucide-network',
  },
]);
// Only the person's own choice is kept, not where a link led.
const openView = key => {
  const isOpen = view.value === key;
  LocalStorage.set(KNOWLEDGE_VIEW_STORAGE_KEY, key);
  chosenView.value = key;
  if (!isOpen) router.push({ query: { ...route.query, visao: key } });
};

// From the map (a branch or a card) to the matching part of the list.
const openList = (aba, chosenSubject = '') => {
  search.value = '';
  subject.value = chosenSubject;
  router.push({
    query: { ...route.query, aba, visao: KNOWLEDGE_VIEWS.LIST },
  });
};

const base = useTemplateRef('base');
const memory = useTemplateRef('memory');
const summaries = reactive({ base: null, memory: null });
const isMapLoading = computed(
  () =>
    !summaries.base ||
    !summaries.memory ||
    summaries.base.loading ||
    summaries.memory.loading
);
const hasMapError = computed(
  () => summaries.base?.error || summaries.memory?.error
);
const retry = () => {
  base.value?.load();
  memory.value?.load();
};

const sum = record =>
  Object.values(record).reduce((total, count) => total + count, 0);
const factCount = computed(() => sum(counts.memory));
const mapTotal = computed(
  () =>
    sum(summaries.base?.texts || {}) +
    sum(summaries.base?.files || {}) +
    factCount.value
);

// Items nobody filed yet are told apart by what they are, so the map does not
// grow a single "no subject" branch. Each one opens its part of the list.
const UNFILED = {
  texts: KNOWLEDGE_TABS.BASE,
  files: KNOWLEDGE_TABS.BASE,
  facts: KNOWLEDGE_TABS.MEMORY,
};
const REVIEW_BRANCH = 'review';
const branches = computed(() => {
  const texts = summaries.base?.texts || {};
  const files = summaries.base?.files || {};
  const facts = counts.memory;
  return [
    ...KNOWLEDGE_SUBJECTS.map(key => ({
      id: key,
      label: subjectName(key),
      count: (texts[key] || 0) + (files[key] || 0) + (facts[key] || 0),
    })),
    {
      id: 'texts',
      label: t('CRM_AI_KNOWLEDGE.MAP.TEXTS'),
      count: texts[NO_SUBJECT],
    },
    {
      id: 'files',
      label: t('CRM_AI_KNOWLEDGE.MAP.FILES'),
      count: files[NO_SUBJECT],
    },
    {
      id: 'facts',
      label: t('CRM_AI_KNOWLEDGE.TABS.MEMORY'),
      count: facts[NO_SUBJECT],
    },
    {
      id: REVIEW_BRANCH,
      label: t('CRM_AI_KNOWLEDGE.TABS.REVIEW'),
      count: pending.value,
      attention: true,
    },
  ].filter(branch => branch.count);
});

// One neuron per piece, in the region of its branch.
const UNFILED_BRANCH = { text: 'texts', file: 'files', fact: 'facts' };
const mapItems = computed(() =>
  [...(summaries.base?.items || []), ...(summaries.memory?.items || [])].map(
    item => ({
      ...item,
      key: `${item.kind}-${item.id}`,
      branch: item.subject || UNFILED_BRANCH[item.kind],
    })
  )
);
// The list, searched down to the piece picked on the map.
const openItem = item => {
  openList(item.kind === 'fact' ? KNOWLEDGE_TABS.MEMORY : KNOWLEDGE_TABS.BASE);
  search.value = item.title || item.content.slice(0, 80);
};

const openBranch = id => {
  if (id === REVIEW_BRANCH) openList(KNOWLEDGE_TABS.REVIEW);
  else if (UNFILED[id]) openList(UNFILED[id], NO_SUBJECT);
  else openList(KNOWLEDGE_TABS.ALL, id);
};

// The new article form is on the list; a file is picked right from the card
// (phones only open the picker on the tap itself) and the list opens once it
// is chosen.
const writeText = async () => {
  openList(KNOWLEDGE_TABS.BASE);
  await nextTick();
  base.value?.openForm();
};
const sendFile = () => base.value?.chooseFile();
const onFilesAdded = () => {
  if (isMap.value) openList(KNOWLEDGE_TABS.BASE);
};

// The upload of the map has no subject: what was chosen on the list stays there.
watch(isMap, map => {
  if (!map) return;
  search.value = '';
  subject.value = '';
});

// The address always says the tab (?aba=) and the view (?visao=): the route
// guard fills ?aba= on entry, but a link to this same page (menu, old
// ?tab=knowledge) does not run it again, and Back must return to the view that
// was on screen, not to the one remembered since.
// Only while on this page: when leaving, the route already is the next one.
watch(
  () => route.name === ROUTES.KNOWLEDGE && [route.query.aba, route.query.visao],
  address => {
    if (!address) return;
    const [aba, visao] = address;
    if (aba === activeKey.value && visao === view.value) return;
    router.replace({
      query: { ...route.query, aba: activeKey.value, visao: view.value },
    });
  },
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_KNOWLEDGE.PAGE_TITLE')"
    :description="t('CRM_AI_KNOWLEDGE.INTRO')"
  >
    <template v-if="!isMap" #tabs>
      <AiPageTabs
        :tabs="tabs"
        :active="activeKey"
        testid-prefix="knowledge-tab"
        @select="openTab"
      />
    </template>
    <AiSetupWarning />
    <AiTeamBrainSetup @changed="onSetupChanged" />
    <div
      role="group"
      :aria-label="t('CRM_AI_KNOWLEDGE.MAP.VIEW')"
      class="flex self-start gap-1 p-0.5 rounded-lg bg-n-alpha-1 dark:bg-n-solid-1"
    >
      <button
        v-for="option in views"
        :key="option.key"
        type="button"
        :aria-pressed="view === option.key"
        :data-testid="`knowledge-view-${option.key}`"
        class="inline-flex items-center gap-1.5 px-3 py-1.5 text-sm leading-tight rounded-md border-0 outline outline-1 transition-colors hover:text-n-brand focus-visible:outline-2 focus-visible:outline-n-brand"
        :class="
          view === option.key
            ? 'bg-n-solid-active text-n-blue-11 shadow-sm outline-n-container'
            : 'bg-transparent text-n-slate-10 outline-transparent'
        "
        @click="openView(option.key)"
      >
        <span :class="option.icon" class="size-4" aria-hidden="true" />
        {{ option.label }}
      </button>
    </div>

    <template v-if="isMap">
      <div class="grid gap-3 sm:grid-cols-2">
        <section
          class="flex flex-col items-start gap-2 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-solid-1"
          data-testid="knowledge-card-memory"
        >
          <h2 class="flex gap-2 m-0 text-sm font-medium text-n-slate-12">
            <span
              class="mt-0.5 i-lucide-brain size-4 shrink-0 text-n-teal-11"
              aria-hidden="true"
            />
            {{ t('CRM_AI_KNOWLEDGE.MAP.REMEMBER_TITLE') }}
          </h2>
          <p class="flex-1 m-0 text-sm text-n-slate-11">
            <template v-if="!isMapLoading && !hasMapError">
              {{
                t(
                  'CRM_AI_KNOWLEDGE.MAP.FACT_COUNT',
                  { count: factCount },
                  factCount
                )
              }}
            </template>
          </p>
          <Button
            type="button"
            icon="i-lucide-eye"
            variant="faded"
            color="slate"
            size="sm"
            :label="t('CRM_AI_KNOWLEDGE.MAP.REMEMBER_ACTION')"
            data-testid="knowledge-card-memory-open"
            @click="openList(KNOWLEDGE_TABS.MEMORY)"
          />
        </section>
        <section
          class="flex flex-col items-start gap-2 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-solid-1"
          data-testid="knowledge-card-teach"
        >
          <h2 class="flex gap-2 m-0 text-sm font-medium text-n-slate-12">
            <span
              class="mt-0.5 i-lucide-sparkles size-4 shrink-0 text-n-iris-11"
              aria-hidden="true"
            />
            {{ t('CRM_AI_KNOWLEDGE.MAP.TEACH_TITLE') }}
          </h2>
          <p class="flex-1 m-0 text-sm text-n-slate-11">
            {{ t('CRM_AI_KNOWLEDGE.MAP.TEACH_HELP') }}
            <span
              v-if="summaries.base?.aiBlocked"
              class="block mt-1 text-n-amber-11"
              data-testid="knowledge-card-file-blocked"
            >
              {{ t('CRM_AI_KNOWLEDGE.MAP.FILE_NEEDS_AI') }}
            </span>
          </p>
          <div class="flex flex-wrap gap-2">
            <Button
              type="button"
              icon="i-lucide-pen-line"
              size="sm"
              :label="t('CRM_AI_KNOWLEDGE.MAP.TEACH_TEXT')"
              :disabled="isMapLoading || hasMapError"
              data-testid="knowledge-card-teach-text"
              @click="writeText"
            />
            <Button
              type="button"
              icon="i-lucide-upload"
              variant="faded"
              color="slate"
              size="sm"
              :label="t('CRM_KNOWLEDGE.FILES.SEND')"
              :disabled="
                isMapLoading || hasMapError || !!summaries.base?.aiBlocked
              "
              data-testid="knowledge-card-teach-file"
              @click="sendFile"
            />
          </div>
        </section>
      </div>

      <div v-if="isMapLoading" class="flex justify-center py-10">
        <Spinner />
      </div>
      <div
        v-else-if="hasMapError"
        class="flex flex-col items-center gap-3 py-10 text-sm text-center text-n-slate-11"
        data-testid="knowledge-map-error"
      >
        {{ t('CRM_AI_KNOWLEDGE.MAP.LOAD_ERROR') }}
        <Button
          type="button"
          variant="faded"
          color="slate"
          size="sm"
          :label="t('CRM_AI_KNOWLEDGE.MAP.RETRY')"
          data-testid="knowledge-map-retry"
          @click="retry"
        />
      </div>
      <template v-else>
        <p
          v-if="!branches.length"
          class="m-0 text-sm text-n-slate-11"
          data-testid="knowledge-map-empty"
        >
          {{ t('CRM_AI_KNOWLEDGE.MAP.EMPTY') }}
        </p>
        <CrmKnowledgeMap
          :branches="branches"
          :items="mapItems"
          :total="mapTotal"
          @select="openBranch"
          @open="openItem"
        />
      </template>
    </template>

    <template v-else>
      <p class="m-0 text-sm text-n-slate-11" data-testid="knowledge-tab-help">
        {{ activeTab.help }}
      </p>
      <div
        v-if="!isReview && (totalCount || search)"
        class="flex flex-col gap-3"
      >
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
    </template>

    <!-- Mounted on the map too: they read what it draws and receive what is
         taught from its cards. -->
    <div v-show="!isMap" class="contents">
      <CrmKnowledgeBase
        v-if="showBase || isMap"
        ref="base"
        :search="search"
        :subject="subject"
        :show-heading="showBoth"
        @subjects="value => (counts.base = value)"
        @summary="value => (summaries.base = value)"
        @chosen="onFilesAdded"
      />
      <CrmCompanyMemory
        v-if="showMemory || isMap"
        ref="memory"
        :search="search"
        :subject="subject"
        :show-heading="showBoth"
        @subjects="value => (counts.memory = value)"
        @summary="value => (summaries.memory = value)"
      />
    </div>
    <!-- Always there: the tab says how many wait. -->
    <CrmKnowledgeSuggestions
      v-show="!isMap && isReview"
      ref="suggestions"
      @count="value => (pending = value)"
    />
  </CrmPageLayout>
</template>
