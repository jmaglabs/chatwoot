<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import CrmKnowledgeItemsAPI from 'dashboard/api/crmKnowledgeItems';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { ROUTES, normalizeText, toggledIds } from '../helpers';

// What the agent reads from the knowledge base of the account: all of it, or
// only the articles and files ticked here. The agent has no text of its own.
const props = defineProps({
  agentId: { type: [Number, String], default: null },
  // What the base is for, when not the answers of an attendance agent.
  help: { type: String, default: '' },
});
const form = defineModel({ type: Object, required: true });

const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const ID_FIELDS = { article: 'knowledge_item_ids', file: 'knowledge_file_ids' };
const SCOPES = ['all', 'selected'];
const SCOPE_LABELS = {
  all: () => t('CRM_AI_AGENTS.KNOWLEDGE.ALL'),
  selected: () => t('CRM_AI_AGENTS.KNOWLEDGE.SELECTED'),
};
const SCOPE_HELP = {
  all: () => t('CRM_AI_AGENTS.KNOWLEDGE.ALL_HELP'),
  selected: () => t('CRM_AI_AGENTS.KNOWLEDGE.SELECTED_HELP'),
};
const STATUS_LABELS = {
  reading: () => t('CRM_KNOWLEDGE.FILES.READING'),
  ready: () => t('CRM_KNOWLEDGE.FILES.READY'),
  failed: () => t('CRM_KNOWLEDGE.FILES.FAILED'),
};
const STATUS_CLASSES = {
  reading: 'bg-n-alpha-2 text-n-slate-11',
  ready: 'bg-n-teal-3 text-n-teal-11',
  failed: 'bg-n-ruby-3 text-n-ruby-11',
};

const entries = ref([]);
const isLoaded = ref(false);
const isLoading = ref(false);
const hasError = ref(false);
const wereRemoved = ref(false);
const search = ref('');

const baseUrl = computed(
  () => router.resolve(accountScopedRoute(ROUTES.KNOWLEDGE)).href
);

const isChecked = entry => form.value[ID_FIELDS[entry.type]].includes(entry.id);
const toggle = (entry, checked) => {
  const field = ID_FIELDS[entry.type];
  form.value[field] = toggledIds(form.value[field], entry.id, checked);
};

const isUsable = entry => entry.active && entry.status === 'ready';
const chosen = computed(() => entries.value.filter(isChecked));
const shown = computed(() => {
  const term = normalizeText(search.value.trim());
  return entries.value.filter(entry =>
    normalizeText(entry.name).includes(term)
  );
});
const warning = computed(() => {
  if (!isLoaded.value) return '';
  if (!entries.value.length) return t('CRM_AI_AGENTS.KNOWLEDGE.EMPTY');
  if (form.value.knowledge_scope === 'all') {
    return entries.value.some(isUsable)
      ? ''
      : t('CRM_AI_AGENTS.KNOWLEDGE.NONE_READY');
  }
  return !chosen.value.length || chosen.value.some(isUsable)
    ? ''
    : t('CRM_AI_AGENTS.KNOWLEDGE.NONE_READY_CHOSEN');
});

// An article kept for another agent is not offered here.
const isOffered = item =>
  !item.crm_ai_agent_id ||
  String(item.crm_ai_agent_id) === String(props.agentId);

const toEntries = (items, files) => [
  ...items.filter(isOffered).map(item => ({
    key: `article-${item.id}`,
    type: 'article',
    id: item.id,
    name: item.title,
    active: item.active,
    status: 'ready',
    isOwn: Boolean(item.crm_ai_agent_id),
  })),
  // A file waiting for its topics is not read by anyone yet.
  ...files
    .filter(file => file.status !== 'review')
    .map(file => ({
      key: `file-${file.id}`,
      type: 'file',
      id: file.id,
      name: file.name,
      kind: file.kind,
      active: file.active,
      status: file.status,
    })),
];

// What was deleted from the base leaves the choice.
const dropDeleted = () => {
  Object.entries(ID_FIELDS).forEach(([type, field]) => {
    const known = entries.value
      .filter(entry => entry.type === type)
      .map(entry => entry.id);
    const kept = form.value[field].filter(id => known.includes(id));
    if (kept.length === form.value[field].length) return;
    form.value[field] = kept;
    wereRemoved.value = true;
  });
};

const load = async () => {
  if (isLoading.value) return;
  isLoading.value = true;
  try {
    const [items, files] = await Promise.all([
      CrmKnowledgeItemsAPI.get(),
      CrmKnowledgeFilesAPI.get(),
    ]);
    const list = toEntries(items.data.payload || [], files.data.payload || []);
    // The ticked ones first; they stay in place while the person ticks others.
    entries.value = isLoaded.value
      ? list
      : [...list.filter(isChecked), ...list.filter(entry => !isChecked(entry))];
    isLoaded.value = true;
    hasError.value = false;
    dropDeleted();
  } catch (error) {
    // A list already on the screen stays there.
    hasError.value = !isLoaded.value;
  } finally {
    isLoading.value = false;
  }
};

// Back from the knowledge base, open in the other tab.
onMounted(() => {
  load();
  window.addEventListener('focus', load);
});
onBeforeUnmount(() => window.removeEventListener('focus', load));
</script>

<template>
  <section data-testid="ai-agent-knowledge" class="flex flex-col gap-3">
    <div class="flex flex-col gap-1">
      <h2
        id="ai-agent-knowledge-title"
        class="mb-0 text-sm font-medium text-n-slate-12"
      >
        {{ t('CRM_AI_AGENTS.FORM.KNOWLEDGE') }}
      </h2>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ help || t('CRM_AI_AGENTS.FORM.KNOWLEDGE_HELP') }}
      </p>
      <a
        :href="baseUrl"
        target="_blank"
        rel="noopener noreferrer"
        data-testid="ai-agent-knowledge-open"
        class="inline-flex items-center self-start gap-1 text-sm text-n-blue-11 hover:underline"
      >
        {{ t('CRM_AI_AGENTS.KNOWLEDGE.OPEN') }}
        <span class="i-lucide-external-link size-3.5" aria-hidden="true" />
      </a>
    </div>

    <div
      role="radiogroup"
      aria-labelledby="ai-agent-knowledge-title"
      class="flex flex-col gap-2"
    >
      <label
        v-for="scope in SCOPES"
        :key="scope"
        :data-testid="`ai-agent-knowledge-${scope}`"
        class="flex items-start gap-3 px-3 py-2 text-sm border cursor-pointer rounded-lg"
        :class="
          form.knowledge_scope === scope ? 'border-n-brand' : 'border-n-weak'
        "
      >
        <input
          v-model="form.knowledge_scope"
          type="radio"
          name="ai-agent-knowledge-scope"
          :value="scope"
          class="mt-1"
        />
        <span class="flex flex-col min-w-0">
          <span class="text-n-slate-12">{{ SCOPE_LABELS[scope]() }}</span>
          <span class="text-xs text-n-slate-11">{{ SCOPE_HELP[scope]() }}</span>
        </span>
      </label>
    </div>

    <p
      v-if="warning"
      role="status"
      data-testid="ai-agent-knowledge-warning"
      class="px-4 py-3 mb-0 text-sm break-words rounded-xl bg-n-amber-3 text-n-amber-12"
    >
      {{ warning }}
    </p>
    <p
      v-if="wereRemoved && form.knowledge_scope === 'selected'"
      role="status"
      data-testid="ai-agent-knowledge-removed"
      class="mb-0 text-sm break-words text-n-slate-11"
    >
      {{ t('CRM_AI_AGENTS.KNOWLEDGE.REMOVED') }}
    </p>

    <template v-if="form.knowledge_scope === 'selected'">
      <div
        v-if="hasError"
        data-testid="ai-agent-knowledge-error"
        class="flex flex-wrap items-center gap-3"
      >
        <p role="alert" class="mb-0 text-sm text-n-ruby-11">
          {{ t('CRM_AI_AGENTS.KNOWLEDGE.LOAD_ERROR') }}
        </p>
        <Button
          :label="t('CRM_AI_AGENTS.RETRY')"
          variant="faded"
          size="sm"
          type="button"
          :is-loading="isLoading"
          @click="load"
        />
      </div>
      <div v-else-if="!isLoaded" class="flex justify-center py-6">
        <Spinner class="text-n-slate-11" />
      </div>
      <template v-else-if="entries.length">
        <input
          v-model="search"
          type="search"
          data-testid="ai-agent-knowledge-search"
          :placeholder="t('CRM_AI_AGENTS.KNOWLEDGE.SEARCH')"
          :aria-label="t('CRM_AI_AGENTS.KNOWLEDGE.SEARCH')"
          class="w-full px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand"
          @keydown.enter.prevent
        />
        <p
          data-testid="ai-agent-knowledge-count"
          class="mb-0 text-xs text-n-slate-11"
        >
          {{
            t('CRM_AI_AGENTS.KNOWLEDGE.COUNT', {
              count: chosen.length,
              total: entries.length,
            })
          }}
        </p>
        <p
          v-if="!shown.length"
          data-testid="ai-agent-knowledge-no-results"
          class="py-4 mb-0 text-sm text-center text-n-slate-11"
        >
          {{ t('CRM_AI_AGENTS.KNOWLEDGE.NO_RESULTS') }}
        </p>
        <ul
          v-else
          :aria-label="t('CRM_AI_AGENTS.KNOWLEDGE.LIST')"
          class="flex flex-col m-0 overflow-y-auto list-none border divide-y max-h-80 rounded-xl border-n-weak divide-n-weak"
        >
          <li v-for="entry in shown" :key="entry.key">
            <label
              data-testid="ai-agent-knowledge-entry"
              class="flex items-start gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
            >
              <Checkbox
                class="mt-0.5 shrink-0"
                :model-value="isChecked(entry)"
                @update:model-value="checked => toggle(entry, checked)"
              />
              <span class="flex flex-col flex-1 min-w-0 gap-1">
                <span class="break-words">{{ entry.name }}</span>
                <span
                  class="flex flex-wrap items-center gap-2 text-xs text-n-slate-11"
                >
                  <span>
                    {{
                      entry.type === 'file'
                        ? entry.kind.toUpperCase()
                        : t('CRM_AI_AGENTS.KNOWLEDGE.ARTICLE')
                    }}
                  </span>
                  <span
                    v-if="entry.active || entry.status !== 'ready'"
                    class="px-2 py-0.5 rounded-full"
                    :class="STATUS_CLASSES[entry.status]"
                  >
                    {{ STATUS_LABELS[entry.status]() }}
                  </span>
                  <span
                    v-if="!entry.active"
                    class="px-2 py-0.5 rounded-full bg-n-alpha-2"
                  >
                    {{ t('CRM_KNOWLEDGE.OFF') }}
                  </span>
                  <span
                    v-if="entry.isOwn"
                    class="px-2 py-0.5 rounded-full bg-n-alpha-2"
                  >
                    {{ t('CRM_AI_AGENTS.KNOWLEDGE.OWN') }}
                  </span>
                </span>
              </span>
            </label>
          </li>
        </ul>
      </template>
    </template>
  </section>
</template>
