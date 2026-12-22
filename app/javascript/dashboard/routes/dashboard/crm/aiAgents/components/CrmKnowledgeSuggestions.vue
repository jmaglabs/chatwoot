<script setup>
import { computed, onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import CrmAiAPI from 'dashboard/api/crmAi';
import CrmKnowledgeSuggestionsAPI from 'dashboard/api/crmKnowledgeSuggestions';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { apiErrorMessage } from '../helpers';

// Self-learning queue of the "Base de conhecimento" tab. Once a day the AI
// reads resolved conversations and suggests articles, notes about the contact
// and facts about the company, and reads the conversations an AI agent passed to a person to
// suggest text for that agent's instructions; nothing reaches the knowledge
// base, the memories or the agent before an administrator approves it
// here.
const emit = defineEmits(['approved']);

// Turning self-learning on or off changes the AI settings: administrators
// only. The roles with ai_agent_manage review the suggestions.
const { isAdmin } = useAdmin();

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();

const DEFAULT_META = {
  self_learning_enabled: false,
  max_title: 150,
  max_content: 4000,
  max_memory: 500,
  max_company_memory: 300,
  max_instruction: 1000,
  ai_blocked: null,
};

const suggestions = ref([]);
const history = ref([]);
const meta = ref({ ...DEFAULT_META });
const isLoading = ref(true);
const hasError = ref(false);
const isToggling = ref(false);
const showHistory = ref(false);
const editingId = ref(null);
const form = reactive({ title: '', content: '' });
// { id, action } of the suggestion being approved or rejected.
const busy = ref(null);

const enabled = computed(() => !!meta.value.self_learning_enabled);
// On but the CRM AI is off, without budget or without a key: nothing runs.
const blocked = computed(() => enabled.value && !!meta.value.ai_blocked);
const isMemory = suggestion => suggestion.kind === 'contact_memory';
const isCompany = suggestion => suggestion.kind === 'company_memory';
// Notes and facts are one text, without a title.
const isUntitled = suggestion => isMemory(suggestion) || isCompany(suggestion);
const isInstruction = suggestion => suggestion.kind === 'instruction';
const agentName = suggestion =>
  suggestion.crm_ai_agent?.name || t('CRM_KNOWLEDGE_SUGGESTIONS.NO_AGENT');
const editingUntitled = computed(() => {
  const editing = suggestions.value.find(row => row.id === editingId.value);
  return !!editing && isUntitled(editing);
});
const titleLabel = suggestion =>
  isInstruction(suggestion)
    ? t('CRM_KNOWLEDGE_SUGGESTIONS.REASON_LABEL')
    : t('CRM_KNOWLEDGE.TITLE_LABEL');
const contentLabel = suggestion => {
  if (isMemory(suggestion)) return t('CRM_KNOWLEDGE_SUGGESTIONS.NOTE_LABEL');
  if (isCompany(suggestion))
    return t('CRM_KNOWLEDGE_SUGGESTIONS.COMPANY_LABEL');
  if (isInstruction(suggestion)) {
    return t('CRM_KNOWLEDGE_SUGGESTIONS.INSTRUCTION_LABEL');
  }
  return t('CRM_KNOWLEDGE.CONTENT_LABEL');
};
const contentMax = suggestion => {
  if (isMemory(suggestion)) return meta.value.max_memory;
  if (isCompany(suggestion)) return meta.value.max_company_memory;
  if (isInstruction(suggestion)) return meta.value.max_instruction;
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
  } catch (error) {
    if (!quiet) hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const toggleLearning = async value => {
  isToggling.value = true;
  try {
    const { data } = await CrmAiAPI.updateSettings({
      self_learning_enabled: value,
    });
    meta.value = {
      ...meta.value,
      self_learning_enabled: !!data.settings?.self_learning_enabled,
    };
    useAlert(
      value
        ? t('CRM_KNOWLEDGE_SUGGESTIONS.ON')
        : t('CRM_KNOWLEDGE_SUGGESTIONS.OFF')
    );
  } catch (error) {
    useAlert(
      apiErrorMessage(error, t('CRM_KNOWLEDGE_SUGGESTIONS.GENERIC_ERROR'))
    );
  } finally {
    isToggling.value = false;
  }
};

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
  suggestions.value = suggestions.value.filter(row => row.id !== reviewed.id);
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
  if (busy.value) return;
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
  } catch (error) {
    useAlert(
      apiErrorMessage(error, t('CRM_KNOWLEDGE_SUGGESTIONS.GENERIC_ERROR'))
    );
    if (isStale(error)) {
      if (editingId.value === suggestion.id) closeEdit();
      suggestions.value = suggestions.value.filter(
        row => row.id !== suggestion.id
      );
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
      <Switch
        v-if="!isLoading && !hasError"
        :model-value="enabled"
        class="mt-1"
        :disabled="isToggling || !isAdmin"
        :aria-label="t('CRM_KNOWLEDGE_SUGGESTIONS.TITLE')"
        :title="t('CRM_KNOWLEDGE_SUGGESTIONS.TITLE')"
        data-testid="suggestions-toggle"
        @update:model-value="toggleLearning"
      />
    </div>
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
        v-if="!suggestions.length"
        data-testid="suggestions-empty"
        class="mb-0 text-xs break-words text-n-slate-11"
      >
        {{
          enabled
            ? t('CRM_KNOWLEDGE_SUGGESTIONS.EMPTY_ON')
            : t('CRM_KNOWLEDGE_SUGGESTIONS.EMPTY_OFF')
        }}
      </p>
      <ul
        v-else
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
              :maxlength="meta.max_title"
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
            <div class="flex flex-col min-w-0 gap-1">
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
                v-if="!isUntitled(suggestion)"
                class="text-sm font-medium break-words text-n-slate-12"
              >
                {{ suggestion.title }}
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
            </div>
            <div class="flex flex-wrap items-center gap-2">
              <Button
                data-testid="suggestion-approve"
                :label="t('CRM_KNOWLEDGE_SUGGESTIONS.APPROVE')"
                icon="i-lucide-check"
                size="xs"
                type="button"
                :disabled="!!busy"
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
                :disabled="!!busy"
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
                :disabled="!!busy"
                :is-loading="isBusy(suggestion, 'reject')"
                @click="review(suggestion, 'reject')"
              />
            </div>
          </template>
        </li>
      </ul>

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
