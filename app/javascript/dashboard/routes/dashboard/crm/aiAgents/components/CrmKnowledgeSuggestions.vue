<script setup>
import { computed, onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import CrmKnowledgeSuggestionsAPI from 'dashboard/api/crmKnowledgeSuggestions';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import CrmSuggestionsBulkBar from './CrmSuggestionsBulkBar.vue';
import { useSuggestionsBulkReview } from '../composables/useSuggestionsBulkReview';
import { apiErrorMessage } from '../helpers';
import {
  ROUTES as AI_TEAM_ROUTES,
  CURATOR_SETUP_QUERY,
} from '../../aiTeam/helpers';

// Self-learning queue of the "Base de conhecimento" tab. The Curador de
// conhecimento (Equipe de IA) reads conversations, once a day or when asked,
// and suggests articles, notes about the contact and facts about the company;
// the conversations an AI agent passed to a person give text for that agent's
// instructions. Nothing reaches the knowledge base, the memories or the agent
// before a person approves it here, one by one or several at once
// (CrmSuggestionsBulkBar). The queue has no ceiling, so it comes in pages.
const emit = defineEmits(['approved']);

// The switch, how often it reads and "Analisar conversas recentes" are on the
// card of the Curador (administrators); the roles with ai_agent_manage review
// the suggestions here.
const { isAdmin } = useAdmin();

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();
const curatorRoute = computed(() =>
  accountScopedRoute(
    AI_TEAM_ROUTES.SETTINGS,
    {},
    { configurar: CURATOR_SETUP_QUERY }
  )
);

const DEFAULT_META = {
  self_learning_enabled: false,
  max_title: 150,
  max_content: 4000,
  max_memory: 500,
  max_company_memory: 300,
  max_instruction: 1000,
  max_reply_code: 30,
  max_reply: 1000,
  ai_blocked: null,
};

const suggestions = ref([]);
const history = ref([]);
const meta = ref({ ...DEFAULT_META });
const isLoading = ref(true);
const hasError = ref(false);
const showHistory = ref(false);
const editingId = ref(null);
const form = reactive({ title: '', content: '' });
// { id, action } of the suggestion being approved or rejected.
const busy = ref(null);
// How many wait in all, with the ones not loaded yet.
const total = ref(0);
const isLoadingMore = ref(false);

const enabled = computed(() => !!meta.value.self_learning_enabled);
// On but the CRM AI is off, without budget or without a key: nothing runs.
const blocked = computed(() => enabled.value && !!meta.value.ai_blocked);
const isMemory = suggestion => suggestion.kind === 'contact_memory';
const isCompany = suggestion => suggestion.kind === 'company_memory';
// Notes and facts are one text, without a title.
const isUntitled = suggestion => isMemory(suggestion) || isCompany(suggestion);
const isInstruction = suggestion => suggestion.kind === 'instruction';
// A resposta rápida: the title is its shortcut, shown with the "/".
const isReply = suggestion => suggestion.kind === 'canned_response';
const agentName = suggestion =>
  suggestion.crm_ai_agent?.name || t('CRM_KNOWLEDGE_SUGGESTIONS.NO_AGENT');
const editingUntitled = computed(() => {
  const editing = suggestions.value.find(row => row.id === editingId.value);
  return !!editing && isUntitled(editing);
});
const titleLabel = suggestion => {
  if (isInstruction(suggestion)) {
    return t('CRM_KNOWLEDGE_SUGGESTIONS.REASON_LABEL');
  }
  if (isReply(suggestion))
    return t('CRM_KNOWLEDGE_SUGGESTIONS.REPLY_CODE_LABEL');
  return t('CRM_KNOWLEDGE.TITLE_LABEL');
};
const titleMax = suggestion =>
  isReply(suggestion) ? meta.value.max_reply_code : meta.value.max_title;
const contentLabel = suggestion => {
  if (isMemory(suggestion)) return t('CRM_KNOWLEDGE_SUGGESTIONS.NOTE_LABEL');
  if (isCompany(suggestion))
    return t('CRM_KNOWLEDGE_SUGGESTIONS.COMPANY_LABEL');
  if (isInstruction(suggestion)) {
    return t('CRM_KNOWLEDGE_SUGGESTIONS.INSTRUCTION_LABEL');
  }
  if (isReply(suggestion)) return t('CRM_KNOWLEDGE_SUGGESTIONS.REPLY_LABEL');
  return t('CRM_KNOWLEDGE.CONTENT_LABEL');
};
const contentMax = suggestion => {
  if (isMemory(suggestion)) return meta.value.max_memory;
  if (isCompany(suggestion)) return meta.value.max_company_memory;
  if (isInstruction(suggestion)) return meta.value.max_instruction;
  if (isReply(suggestion)) return meta.value.max_reply;
  return meta.value.max_content;
};
const approvedMessage = suggestion => {
  if (isMemory(suggestion)) {
    return t('CRM_KNOWLEDGE_SUGGESTIONS.APPROVED_MEMORY');
  }
  if (isCompany(suggestion)) {
    return t('CRM_KNOWLEDGE_SUGGESTIONS.APPROVED_COMPANY');
  }
  if (isInstruction(suggestion)) {
    return t('CRM_KNOWLEDGE_SUGGESTIONS.APPROVED_INSTRUCTION', {
      name: agentName(suggestion),
    });
  }
  if (isReply(suggestion)) {
    return t('CRM_KNOWLEDGE_SUGGESTIONS.APPROVED_REPLY');
  }
  return t('CRM_KNOWLEDGE_SUGGESTIONS.APPROVED');
};
const historyTitle = item => {
  if (isMemory(item)) {
    return t('CRM_KNOWLEDGE_SUGGESTIONS.MEMORY_HISTORY', {
      name: item.contact_name || t('CRM_KNOWLEDGE_SUGGESTIONS.NO_NAME'),
      content: item.content,
    });
  }
  if (isCompany(item)) {
    return t('CRM_KNOWLEDGE_SUGGESTIONS.COMPANY_HISTORY', {
      content: item.content,
    });
  }
  if (isInstruction(item)) {
    return t('CRM_KNOWLEDGE_SUGGESTIONS.INSTRUCTION_HISTORY', {
      name: agentName(item),
      title: item.title,
    });
  }
  if (isReply(item)) {
    return t('CRM_KNOWLEDGE_SUGGESTIONS.REPLY_HISTORY', { code: item.title });
  }
  return item.title;
};
const canApproveEdited = computed(
  () =>
    (editingUntitled.value || !!form.title.trim()) &&
    !!form.content.trim() &&
    !busy.value
);

// quiet: refresh after a stale review without the spinner or the error state.
const load = async ({ quiet = false } = {}) => {
  if (!quiet) {
    isLoading.value = true;
    hasError.value = false;
  }
  try {
    const { data } = await CrmKnowledgeSuggestionsAPI.get();
    suggestions.value = data.payload || [];
    history.value = data.history || [];
    meta.value = { ...DEFAULT_META, ...(data.meta || {}) };
    total.value = data.meta?.pending ?? suggestions.value.length;
  } catch (error) {
    if (!quiet) hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const hasMore = computed(() => total.value > suggestions.value.length);

const loadMore = async () => {
  const last = suggestions.value.at(-1);
  if (!last) {
    await load({ quiet: true });
    return;
  }
  if (isLoadingMore.value) return;
  isLoadingMore.value = true;
  try {
    const { data } = await CrmKnowledgeSuggestionsAPI.getMore(last.id);
    const known = new Set(suggestions.value.map(row => row.id));
    const next = (data.payload || []).filter(row => !known.has(row.id));
    suggestions.value = [...suggestions.value, ...next];
    // Nothing older: the count goes back to what is shown.
    total.value = next.length
      ? (data.meta?.pending ?? total.value)
      : suggestions.value.length;
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_KNOWLEDGE_SUGGESTIONS.LOAD_ERROR')));
  } finally {
    isLoadingMore.value = false;
  }
};

const removeRows = ids => {
  const gone = new Set(ids);
  suggestions.value = suggestions.value.filter(row => !gone.has(row.id));
};

// After each block of a bulk review: what was reviewed goes to the history and
// what left the queue goes away; what failed stays, with the reason.
const onBulkReviewed = data => {
  const reviewed = data.payload || [];
  const gone = (data.failed || []).filter(row => row.gone).map(row => row.id);
  removeRows([...reviewed.map(row => row.id), ...gone]);
  history.value = [...reviewed, ...history.value];
  total.value = data.meta?.pending ?? suggestions.value.length;
  (data.knowledge_items || []).forEach(item => emit('approved', item));
};

const bulk = useSuggestionsBulkReview({
  suggestions,
  editingId,
  onReviewed: onBulkReviewed,
});

// The page is done and older ones wait: shows them.
const refill = () => {
  if (!suggestions.value.length && total.value) load({ quiet: true });
};

const reviewSelected = async action => {
  const result = await bulk.run(action);
  if (!result) return;
  const plural = (key, count) => (count ? t(key, { count }, count) : '');
  const messages = [
    action === 'approve'
      ? plural('CRM_KNOWLEDGE_SUGGESTIONS.BULK.APPROVED', result.reviewed)
      : plural('CRM_KNOWLEDGE_SUGGESTIONS.BULK.REJECTED', result.reviewed),
    plural('CRM_KNOWLEDGE_SUGGESTIONS.BULK.FAILED', result.failed),
    plural('CRM_KNOWLEDGE_SUGGESTIONS.BULK.GONE', result.gone),
    result.error
      ? apiErrorMessage(
          result.error,
          t('CRM_KNOWLEDGE_SUGGESTIONS.GENERIC_ERROR')
        )
      : '',
  ];
  useAlert(messages.filter(Boolean).join(' '));
  refill();
};

const rowName = suggestion =>
  suggestion.title || String(suggestion.content || '').slice(0, 60);

const conversationRoute = suggestion =>
  accountScopedRoute('inbox_conversation', {
    conversation_id: suggestion.conversation_display_id,
  });

const formatDate = timestamp =>
  timestamp
    ? new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
        day: '2-digit',
        month: 'short',
      }).format(new Date(timestamp * 1000))
    : '';

const openEdit = suggestion => {
  // Edited alone: a bulk approval would drop what is typed.
  bulk.toggle(suggestion.id, false);
  editingId.value = suggestion.id;
  form.title = suggestion.title || '';
  form.content = suggestion.content;
};

const closeEdit = () => {
  editingId.value = null;
  form.title = '';
  form.content = '';
};

const moveToHistory = reviewed => {
  removeRows([reviewed.id]);
  total.value = Math.max(total.value - 1, suggestions.value.length);
  history.value = [reviewed, ...history.value];
};

// Someone else already reviewed it, or it went away with its contact.
const isStale = error => {
  const { status, data } = error?.response || {};
  return (
    status === 404 ||
    (status === 422 && (data?.attributes || []).includes('status'))
  );
};

const review = async (suggestion, action) => {
  if (busy.value || bulk.progress.value) return;
  const edited = action === 'approve' && editingId.value === suggestion.id;
  if (edited && !canApproveEdited.value) return;
  busy.value = { id: suggestion.id, action };
  try {
    if (action === 'approve') {
      let body = {};
      if (edited) {
        body = isUntitled(suggestion)
          ? { content: form.content.trim() }
          : { title: form.title.trim(), content: form.content.trim() };
      }
      const { data } = await CrmKnowledgeSuggestionsAPI.approve(
        suggestion.id,
        body
      );
      moveToHistory(data.payload);
      if (data.knowledge_item) emit('approved', data.knowledge_item);
      useAlert(approvedMessage(suggestion));
    } else {
      const { data } = await CrmKnowledgeSuggestionsAPI.reject(suggestion.id);
      moveToHistory(data.payload);
      useAlert(t('CRM_KNOWLEDGE_SUGGESTIONS.REJECTED'));
    }
    if (editingId.value === suggestion.id) closeEdit();
    refill();
  } catch (error) {
    useAlert(
      apiErrorMessage(error, t('CRM_KNOWLEDGE_SUGGESTIONS.GENERIC_ERROR'))
    );
    if (isStale(error)) {
      if (editingId.value === suggestion.id) closeEdit();
      removeRows([suggestion.id]);
      load({ quiet: true });
    }
  } finally {
    busy.value = null;
  }
};

const isBusy = (suggestion, action) =>
  busy.value?.id === suggestion.id && busy.value?.action === action;

const statusLabel = item =>
  item.status === 'approved'
    ? t('CRM_KNOWLEDGE_SUGGESTIONS.STATUS_APPROVED')
    : t('CRM_KNOWLEDGE_SUGGESTIONS.STATUS_REJECTED');

onMounted(load);
</script>

<template>
  <section
    class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
    data-testid="knowledge-suggestions"
  >
    <div class="flex items-start gap-3">
      <div class="flex flex-col flex-1 min-w-0 gap-1">
        <h3 class="mb-0 text-sm font-medium break-words text-n-slate-12">
          {{ t('CRM_KNOWLEDGE_SUGGESTIONS.TITLE') }}
        </h3>
        <p class="mb-0 text-xs break-words text-n-slate-11">
          {{ t('CRM_KNOWLEDGE_SUGGESTIONS.HINT') }}
        </p>
      </div>
    </div>
    <p
      v-if="!isLoading && !hasError"
      class="flex flex-wrap items-center gap-x-2 gap-y-1 mb-0 text-xs break-words text-n-slate-11"
      data-testid="suggestions-curator"
    >
      <span
        class="px-1.5 py-0.5 rounded"
        :class="
          enabled
            ? 'bg-n-teal-2 text-n-teal-11'
            : 'bg-n-alpha-2 text-n-slate-11'
        "
      >
        {{
          enabled
            ? t('CRM_KNOWLEDGE_SUGGESTIONS.CURATOR_ON')
            : t('CRM_KNOWLEDGE_SUGGESTIONS.CURATOR_OFF')
        }}
      </span>
      <router-link
        v-if="isAdmin"
        :to="curatorRoute"
        class="text-n-blue-11 hover:underline"
        data-testid="suggestions-curator-link"
      >
        {{ t('CRM_KNOWLEDGE_SUGGESTIONS.CURATOR_LINK') }}
      </router-link>
      <span v-else>{{ t('CRM_KNOWLEDGE_SUGGESTIONS.CURATOR_LINK') }}</span>
    </p>
    <p
      v-if="!isLoading && !hasError && blocked"
      role="status"
      data-testid="suggestions-blocked"
      class="mb-0 text-xs break-words text-n-amber-11"
    >
      {{ t('CRM_KNOWLEDGE_SUGGESTIONS.AI_BLOCKED') }}
    </p>

    <div v-if="isLoading" class="flex justify-center py-4">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-wrap items-center gap-2"
      data-testid="suggestions-error"
    >
      <p role="alert" class="mb-0 text-xs text-n-ruby-11">
        {{ t('CRM_KNOWLEDGE_SUGGESTIONS.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_KNOWLEDGE_SUGGESTIONS.RETRY')"
        variant="faded"
        size="xs"
        type="button"
        @click="load"
      />
    </div>
    <template v-else>
      <p
        v-if="!suggestions.length && !hasMore"
        data-testid="suggestions-empty"
        class="mb-0 text-xs break-words text-n-slate-11"
      >
        {{
          enabled
            ? t('CRM_KNOWLEDGE_SUGGESTIONS.EMPTY_ON')
            : t('CRM_KNOWLEDGE_SUGGESTIONS.EMPTY_OFF')
        }}
      </p>
      <CrmSuggestionsBulkBar
        v-if="suggestions.length"
        :total="total"
        :selected-count="bulk.selected.value.length"
        :all-selected="bulk.allSelected.value"
        :progress="bulk.progress.value"
        :disabled="!!busy || !bulk.selectable.value.length"
        @toggle-all="bulk.toggleAll"
        @review="reviewSelected"
      />
      <ul
        v-if="suggestions.length"
        class="flex flex-col m-0 list-none border divide-y rounded-lg border-n-weak divide-n-weak"
      >
        <li
          v-for="suggestion in suggestions"
          :key="suggestion.id"
          data-testid="suggestion-row"
          class="flex flex-col gap-2 px-3 py-3"
        >
          <form
            v-if="editingId === suggestion.id"
            class="flex flex-col gap-3"
            data-testid="suggestion-form"
            @submit.prevent="review(suggestion, 'approve')"
          >
            <p
              v-if="isInstruction(suggestion)"
              class="mb-0 text-xs font-medium break-words text-n-slate-11"
            >
              {{
                t('CRM_KNOWLEDGE_SUGGESTIONS.INSTRUCTION_FOR', {
                  name: agentName(suggestion),
                })
              }}
            </p>
            <Input
              v-if="!isUntitled(suggestion)"
              v-model="form.title"
              :label="titleLabel(suggestion)"
              :maxlength="titleMax(suggestion)"
              data-testid="suggestion-title"
            />
            <TextArea
              v-model="form.content"
              :label="contentLabel(suggestion)"
              :max-length="contentMax(suggestion)"
              show-character-count
              auto-height
              min-height="6rem"
              max-height="20rem"
              data-testid="suggestion-content"
            />
            <div class="flex flex-wrap gap-2">
              <Button
                data-testid="suggestion-approve-edited"
                type="submit"
                size="xs"
                :label="t('CRM_KNOWLEDGE_SUGGESTIONS.APPROVE_EDITED')"
                :disabled="!canApproveEdited"
                :is-loading="isBusy(suggestion, 'approve')"
              />
              <Button
                type="button"
                size="xs"
                variant="faded"
                color="slate"
                :label="t('CRM_KNOWLEDGE.CANCEL')"
                @click="closeEdit"
              />
            </div>
          </form>
          <template v-else>
            <div class="flex items-start min-w-0 gap-3">
              <Checkbox
                class="mt-0.5 shrink-0"
                data-testid="suggestion-select"
                :model-value="bulk.isSelected(suggestion.id)"
                :disabled="!!bulk.progress.value"
                :label="
                  t('CRM_KNOWLEDGE_SUGGESTIONS.BULK.SELECT_ONE', {
                    name: rowName(suggestion),
                  })
                "
                @update:model-value="bulk.toggle(suggestion.id, $event)"
              />
              <div class="flex flex-col flex-1 min-w-0 gap-1">
                <span
                  v-if="isMemory(suggestion)"
                  class="self-start px-2 py-0.5 text-xs rounded-md break-words bg-n-alpha-2 text-n-slate-11"
                  data-testid="suggestion-memory-badge"
                >
                  {{
                    t('CRM_KNOWLEDGE_SUGGESTIONS.MEMORY_FOR', {
                      name:
                        suggestion.contact_name ||
                        t('CRM_KNOWLEDGE_SUGGESTIONS.NO_NAME'),
                    })
                  }}
                </span>
                <span
                  v-else-if="isCompany(suggestion)"
                  class="self-start px-2 py-0.5 text-xs rounded-md break-words bg-n-alpha-2 text-n-slate-11"
                  data-testid="suggestion-company-badge"
                >
                  {{ t('CRM_KNOWLEDGE_SUGGESTIONS.COMPANY_BADGE') }}
                </span>
                <span
                  v-else-if="isInstruction(suggestion)"
                  class="self-start max-w-full px-2 py-0.5 text-xs rounded-md break-words bg-n-alpha-2 text-n-slate-11"
                  data-testid="suggestion-instruction-badge"
                >
                  {{
                    t('CRM_KNOWLEDGE_SUGGESTIONS.INSTRUCTION_FOR', {
                      name: agentName(suggestion),
                    })
                  }}
                </span>
                <span
                  v-else-if="isReply(suggestion)"
                  class="self-start px-2 py-0.5 text-xs rounded-md break-words bg-n-alpha-2 text-n-slate-11"
                  data-testid="suggestion-reply-badge"
                >
                  {{ t('CRM_KNOWLEDGE_SUGGESTIONS.REPLY_BADGE') }}
                </span>
                <span
                  v-if="!isUntitled(suggestion)"
                  class="text-sm font-medium break-words text-n-slate-12"
                >
                  {{
                    isReply(suggestion)
                      ? `/${suggestion.title}`
                      : suggestion.title
                  }}
                </span>
                <span
                  v-if="isInstruction(suggestion)"
                  class="text-xs break-words text-n-slate-10"
                >
                  {{ t('CRM_KNOWLEDGE_SUGGESTIONS.INSTRUCTION_ADDS') }}
                </span>
                <span
                  class="text-xs break-words whitespace-pre-line text-n-slate-11"
                  data-testid="suggestion-content-text"
                >
                  {{ suggestion.content }}
                </span>
                <span class="text-xs break-words text-n-slate-10">
                  <router-link
                    v-if="suggestion.conversation_display_id"
                    :to="conversationRoute(suggestion)"
                    data-testid="suggestion-conversation"
                    class="text-n-blue-11 hover:underline"
                  >
                    {{
                      t('CRM_KNOWLEDGE_SUGGESTIONS.FROM_CONVERSATION', {
                        id: suggestion.conversation_display_id,
                      })
                    }}
                  </router-link>
                  <template v-else>
                    {{ t('CRM_KNOWLEDGE_SUGGESTIONS.NO_CONVERSATION') }}
                  </template>
                  · {{ formatDate(suggestion.created_at) }}
                </span>
                <span
                  v-if="bulk.failures.value[suggestion.id]"
                  role="status"
                  class="text-xs break-words text-n-ruby-11"
                  data-testid="suggestion-failure"
                >
                  {{ bulk.failures.value[suggestion.id] }}
                </span>
              </div>
            </div>
            <div class="flex flex-wrap items-center gap-2">
              <Button
                data-testid="suggestion-approve"
                :label="t('CRM_KNOWLEDGE_SUGGESTIONS.APPROVE')"
                icon="i-lucide-check"
                size="xs"
                type="button"
                :disabled="!!busy || !!bulk.progress.value"
                :is-loading="isBusy(suggestion, 'approve')"
                @click="review(suggestion, 'approve')"
              />
              <Button
                data-testid="suggestion-edit"
                :label="t('CRM_KNOWLEDGE.EDIT')"
                icon="i-lucide-pencil"
                variant="ghost"
                color="slate"
                size="xs"
                type="button"
                :disabled="!!busy || !!bulk.progress.value"
                @click="openEdit(suggestion)"
              />
              <Button
                data-testid="suggestion-reject"
                :label="t('CRM_KNOWLEDGE_SUGGESTIONS.REJECT')"
                icon="i-lucide-x"
                variant="ghost"
                color="slate"
                size="xs"
                type="button"
                :disabled="!!busy || !!bulk.progress.value"
                :is-loading="isBusy(suggestion, 'reject')"
                @click="review(suggestion, 'reject')"
              />
            </div>
          </template>
        </li>
      </ul>
      <Button
        v-if="hasMore"
        data-testid="suggestions-more"
        :label="t('CRM_KNOWLEDGE_SUGGESTIONS.LOAD_MORE')"
        variant="faded"
        color="slate"
        size="xs"
        type="button"
        class="self-start"
        :disabled="!!busy || !!bulk.progress.value"
        :is-loading="isLoadingMore"
        @click="loadMore"
      />

      <div v-if="history.length" class="flex flex-col gap-2">
        <Button
          data-testid="suggestions-history-toggle"
          :label="
            showHistory
              ? t('CRM_KNOWLEDGE_SUGGESTIONS.HIDE_HISTORY')
              : t('CRM_KNOWLEDGE_SUGGESTIONS.SHOW_HISTORY', {
                  count: history.length,
                })
          "
          :icon="showHistory ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
          variant="ghost"
          color="slate"
          size="xs"
          type="button"
          class="self-start"
          @click="showHistory = !showHistory"
        />
        <ul v-if="showHistory" class="flex flex-col gap-2 m-0 list-none">
          <li
            v-for="item in history"
            :key="item.id"
            data-testid="suggestion-history-row"
            class="flex flex-col min-w-0 gap-0.5"
          >
            <span
              class="text-xs font-medium break-words text-n-slate-12"
              :class="{ 'line-clamp-2': !isInstruction(item) }"
              data-testid="suggestion-history-title"
            >
              {{ historyTitle(item) }}
            </span>
            <span class="text-xs break-words text-n-slate-11">
              <span
                :class="
                  item.status === 'approved'
                    ? 'text-n-teal-11'
                    : 'text-n-slate-10'
                "
              >
                {{ statusLabel(item) }}
              </span>
              <template v-if="item.reviewed_by">
                ·
                {{
                  t('CRM_KNOWLEDGE_SUGGESTIONS.BY', { name: item.reviewed_by })
                }}
              </template>
              · {{ formatDate(item.reviewed_at) }}
            </span>
          </li>
        </ul>
      </div>
    </template>
  </section>
</template>
