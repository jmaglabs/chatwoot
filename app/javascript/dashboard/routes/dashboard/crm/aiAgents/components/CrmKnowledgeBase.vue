<script setup>
import { computed, onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmKnowledgeItemsAPI from 'dashboard/api/crmKnowledgeItems';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmKnowledgeSuggestions from './CrmKnowledgeSuggestions.vue';
import { apiErrorMessage } from '../helpers';

// Content of the "Base de conhecimento" page: articles of the account that every CRM AI agent and "Sugerir resposta" read as facts.
const { t } = useI18n();

const DEFAULT_META = { max_title: 150, max_content: 4000, max_items: 300 };

const items = ref([]);
const meta = ref({ ...DEFAULT_META });
const isLoading = ref(true);
const hasError = ref(false);
const search = ref('');
// null: no form; 'new': new article; a number: id of the article in edition.
const editingId = ref(null);
const form = reactive({ title: '', content: '' });
const isSaving = ref(false);
const busyId = ref(null);
const confirmingId = ref(null);

const normalize = text =>
  (text || '')
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '');

const filteredItems = computed(() => {
  const term = normalize(search.value.trim());
  if (!term) return items.value;
  return items.value.filter(item =>
    normalize(`${item.title} ${item.content}`).includes(term)
  );
});

const activeCount = computed(
  () => items.value.filter(item => item.active).length
);
const isFull = computed(() => items.value.length >= meta.value.max_items);
const canSave = computed(
  () => !!form.title.trim() && !!form.content.trim() && !isSaving.value
);

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmKnowledgeItemsAPI.get();
    items.value = data.payload || [];
    meta.value = { ...DEFAULT_META, ...(data.meta || {}) };
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const openForm = (item = null) => {
  editingId.value = item ? item.id : 'new';
  form.title = item ? item.title : '';
  form.content = item ? item.content : '';
  confirmingId.value = null;
};

const closeForm = () => {
  editingId.value = null;
  form.title = '';
  form.content = '';
};

const replaceItem = saved => {
  const others = items.value.filter(item => item.id !== saved.id);
  items.value = [saved, ...others];
};

const save = async () => {
  if (!canSave.value) return;
  isSaving.value = true;
  const payload = { title: form.title.trim(), content: form.content.trim() };
  try {
    const { data } =
      editingId.value === 'new'
        ? await CrmKnowledgeItemsAPI.create(payload)
        : await CrmKnowledgeItemsAPI.update(editingId.value, payload);
    replaceItem(data.payload);
    closeForm();
    useAlert(t('CRM_KNOWLEDGE.SAVED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_KNOWLEDGE.GENERIC_ERROR')));
  } finally {
    isSaving.value = false;
  }
};

// An approved self-learning suggestion becomes a new article on top.
const addApproved = saved => {
  if (!saved) return;
  replaceItem(saved);
};

const toggleActive = async (item, active) => {
  busyId.value = item.id;
  try {
    const { data } = await CrmKnowledgeItemsAPI.update(item.id, {
      active,
      revision: item.revision,
    });
    items.value = items.value.map(row =>
      row.id === item.id ? data.payload : row
    );
    // A new version turned the article it takes the place of off.
    if (active && item.replaces_title) await load();
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_KNOWLEDGE.GENERIC_ERROR')));
    // The text is not the one on the screen any more: show the current one.
    if (error?.response?.status === 409) await load();
  } finally {
    busyId.value = null;
  }
};

const remove = async item => {
  busyId.value = item.id;
  try {
    await CrmKnowledgeItemsAPI.delete(item.id);
    items.value = items.value.filter(row => row.id !== item.id);
    if (editingId.value === item.id) closeForm();
    useAlert(t('CRM_KNOWLEDGE.DELETED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_KNOWLEDGE.GENERIC_ERROR')));
  } finally {
    busyId.value = null;
    confirmingId.value = null;
  }
};

onMounted(load);
</script>

<template>
  <section class="flex flex-col gap-4" data-testid="crm-knowledge">
    <CrmKnowledgeSuggestions @approved="addApproved" />

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_KNOWLEDGE.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_KNOWLEDGE.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <template v-else>
      <div class="flex flex-wrap items-center gap-2">
        <div class="flex-1 min-w-0 basis-48">
          <Input
            v-model="search"
            type="search"
            :placeholder="t('CRM_KNOWLEDGE.SEARCH')"
            :aria-label="t('CRM_KNOWLEDGE.SEARCH')"
            data-testid="knowledge-search"
          />
        </div>
        <Button
          data-testid="knowledge-new"
          :label="t('CRM_KNOWLEDGE.NEW')"
          icon="i-lucide-plus"
          size="sm"
          type="button"
          :disabled="isFull || editingId === 'new'"
          @click="openForm()"
        />
      </div>
      <p class="mb-0 text-xs text-n-slate-11" data-testid="knowledge-count">
        {{
          t('CRM_KNOWLEDGE.COUNT', {
            count: items.length,
            max: meta.max_items,
            active: activeCount,
          })
        }}
      </p>

      <form
        v-if="editingId !== null"
        class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak bg-n-alpha-1"
        data-testid="knowledge-form"
        @submit.prevent="save"
      >
        <Input
          v-model="form.title"
          :label="t('CRM_KNOWLEDGE.TITLE_LABEL')"
          :placeholder="t('CRM_KNOWLEDGE.TITLE_PLACEHOLDER')"
          :maxlength="meta.max_title"
          data-testid="knowledge-title"
        />
        <TextArea
          v-model="form.content"
          :label="t('CRM_KNOWLEDGE.CONTENT_LABEL')"
          :placeholder="t('CRM_KNOWLEDGE.CONTENT_PLACEHOLDER')"
          :max-length="meta.max_content"
          show-character-count
          auto-height
          min-height="8rem"
          max-height="24rem"
          data-testid="knowledge-content"
        />
        <div class="flex flex-wrap gap-2">
          <Button
            data-testid="knowledge-save"
            type="submit"
            size="sm"
            :label="t('CRM_KNOWLEDGE.SAVE')"
            :disabled="!canSave"
            :is-loading="isSaving"
          />
          <Button
            type="button"
            size="sm"
            variant="faded"
            color="slate"
            :label="t('CRM_KNOWLEDGE.CANCEL')"
            @click="closeForm"
          />
        </div>
      </form>

      <p
        v-if="!items.length"
        data-testid="knowledge-empty"
        class="py-6 mb-0 text-sm text-center text-n-slate-11"
      >
        {{ t('CRM_KNOWLEDGE.EMPTY') }}
      </p>
      <p
        v-else-if="!filteredItems.length"
        data-testid="knowledge-no-results"
        class="py-6 mb-0 text-sm text-center text-n-slate-11"
      >
        {{ t('CRM_KNOWLEDGE.NO_RESULTS') }}
      </p>
      <ul
        v-else
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="item in filteredItems"
          :key="item.id"
          data-testid="knowledge-row"
          class="flex flex-col gap-2 px-4 py-3"
        >
          <div class="flex items-start gap-3">
            <div class="flex flex-col flex-1 min-w-0 gap-1">
              <span
                class="text-sm font-medium break-words text-n-slate-12"
                :class="{ 'text-n-slate-10': !item.active }"
              >
                {{ item.title }}
              </span>
              <span
                class="text-xs break-words whitespace-pre-line text-n-slate-11"
                :class="{ 'line-clamp-3': !item.revision }"
              >
                {{ item.content }}
              </span>
              <span
                v-if="!item.active && item.replaces_title"
                data-testid="knowledge-replaces"
                class="text-xs break-words text-n-amber-11"
              >
                {{
                  t('CRM_KNOWLEDGE.REPLACES', { title: item.replaces_title })
                }}
              </span>
              <span
                v-if="item.replaces_changed"
                data-testid="knowledge-replaces-changed"
                class="text-xs break-words text-n-ruby-11"
              >
                {{ t('CRM_KNOWLEDGE.REPLACES_CHANGED') }}
              </span>
            </div>
            <Switch
              :model-value="item.active"
              class="mt-1"
              :disabled="busyId === item.id"
              :aria-label="t('CRM_KNOWLEDGE.ACTIVE')"
              :title="t('CRM_KNOWLEDGE.ACTIVE')"
              data-testid="knowledge-active"
              @update:model-value="value => toggleActive(item, value)"
            />
          </div>
          <div class="flex flex-wrap items-center gap-2">
            <span
              v-if="!item.active"
              class="px-2 py-0.5 text-xs rounded-full bg-n-alpha-2 text-n-slate-11"
            >
              {{ t('CRM_KNOWLEDGE.OFF') }}
            </span>
            <span
              v-if="item.mcp_access_name"
              data-testid="knowledge-by-mcp"
              class="min-w-0 px-2 py-0.5 text-xs break-words rounded-xl bg-n-amber-3 text-n-amber-11"
            >
              {{ t('CRM_KNOWLEDGE.BY_MCP', { name: item.mcp_access_name }) }}
            </span>
            <template v-if="confirmingId === item.id">
              <span class="text-xs text-n-ruby-11">
                {{ t('CRM_KNOWLEDGE.CONFIRM_DELETE') }}
              </span>
              <Button
                data-testid="knowledge-confirm-delete"
                :label="t('CRM_KNOWLEDGE.DELETE')"
                color="ruby"
                size="xs"
                type="button"
                :is-loading="busyId === item.id"
                @click="remove(item)"
              />
              <Button
                :label="t('CRM_KNOWLEDGE.CANCEL')"
                variant="faded"
                color="slate"
                size="xs"
                type="button"
                @click="confirmingId = null"
              />
            </template>
            <template v-else>
              <Button
                data-testid="knowledge-edit"
                :label="t('CRM_KNOWLEDGE.EDIT')"
                icon="i-lucide-pencil"
                variant="ghost"
                color="slate"
                size="xs"
                type="button"
                @click="openForm(item)"
              />
              <Button
                data-testid="knowledge-delete"
                :label="t('CRM_KNOWLEDGE.DELETE')"
                icon="i-lucide-trash-2"
                variant="ghost"
                color="slate"
                size="xs"
                type="button"
                @click="confirmingId = item.id"
              />
            </template>
          </div>
        </li>
      </ul>
    </template>
  </section>
</template>
