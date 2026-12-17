<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmContactMemoriesAPI from 'dashboard/api/crmContactMemories';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

// "Memória da IA" block of the conversation sidebar: notes about the contact
// that the CRM AI reads when it answers this contact (and in "Sugerir
// resposta"). Anyone who sees the conversation can add or remove notes.
const props = defineProps({
  contactId: { type: [Number, String], default: null },
});

const { t } = useI18n();

const memories = ref([]);
const maxContent = ref(500);
const maxItems = ref(30);
const isLoading = ref(false);
const hasLoaded = ref(false);
const hasError = ref(false);
const isAdding = ref(false);
const draft = ref('');
const isSaving = ref(false);
const confirmingId = ref(null);
const busyId = ref(null);
let loadCount = 0;

const isFull = computed(() => memories.value.length >= maxItems.value);
const canSave = computed(() => !!draft.value.trim() && !isSaving.value);
const errorMessage = error =>
  error?.response?.data?.message || t('CRM_CONTACT_MEMORY.GENERIC_ERROR');

const load = async () => {
  if (!props.contactId) return;
  loadCount += 1;
  const current = loadCount;
  isLoading.value = true;
  try {
    const { data } = await CrmContactMemoriesAPI.list(props.contactId);
    if (current !== loadCount) return;
    memories.value = data.payload || [];
    maxContent.value = data.meta?.max_content || maxContent.value;
    maxItems.value = data.meta?.max_items || maxItems.value;
    hasError.value = false;
    hasLoaded.value = true;
  } catch (error) {
    if (current !== loadCount) return;
    hasError.value = true;
  } finally {
    if (current === loadCount) isLoading.value = false;
  }
};

const closeForm = () => {
  isAdding.value = false;
  draft.value = '';
};

const save = async () => {
  if (!canSave.value) return;
  const contactId = props.contactId;
  isSaving.value = true;
  try {
    const { data } = await CrmContactMemoriesAPI.add(
      contactId,
      draft.value.trim()
    );
    if (contactId !== props.contactId) return;
    memories.value = [...memories.value, data.payload];
    closeForm();
  } catch (error) {
    useAlert(errorMessage(error));
  } finally {
    isSaving.value = false;
  }
};

const remove = async memory => {
  busyId.value = memory.id;
  try {
    await CrmContactMemoriesAPI.remove(props.contactId, memory.id);
    memories.value = memories.value.filter(item => item.id !== memory.id);
  } catch (error) {
    useAlert(errorMessage(error));
  } finally {
    busyId.value = null;
    confirmingId.value = null;
  }
};

watch(
  () => props.contactId,
  () => {
    memories.value = [];
    hasLoaded.value = false;
    hasError.value = false;
    confirmingId.value = null;
    closeForm();
    load();
  },
  { immediate: true }
);
</script>

<template>
  <section
    class="flex flex-col gap-2"
    aria-labelledby="crm-contact-ai-memory-title"
    data-testid="contact-ai-memory"
  >
    <header class="flex items-center gap-2">
      <Icon icon="i-lucide-brain" class="size-4 text-n-slate-11" />
      <h3
        id="crm-contact-ai-memory-title"
        class="mb-0 text-sm font-medium text-n-slate-12"
      >
        {{ t('CRM_CONTACT_MEMORY.TITLE') }}
      </h3>
      <span
        v-if="hasLoaded"
        class="inline-flex items-center justify-center h-5 px-1.5 rounded-full min-w-5 bg-n-alpha-2 text-xs tabular-nums text-n-slate-11"
        data-testid="memory-count"
      >
        {{ memories.length }}
      </span>
      <Spinner v-if="isLoading" :size="14" class="text-n-slate-10" />
      <button
        v-if="hasLoaded && !isFull && !isAdding"
        type="button"
        class="flex items-center justify-center flex-shrink-0 p-0 rounded size-6 ms-auto text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12"
        :aria-label="t('CRM_CONTACT_MEMORY.ADD')"
        :title="t('CRM_CONTACT_MEMORY.ADD')"
        data-testid="memory-add"
        @click="isAdding = true"
      >
        <Icon icon="i-lucide-plus" class="flex-shrink-0 size-4" />
      </button>
    </header>

    <p class="mb-0 text-xs text-n-slate-11">
      {{ t('CRM_CONTACT_MEMORY.HINT') }}
    </p>

    <p
      v-if="hasError && !hasLoaded"
      role="alert"
      class="mb-0 text-xs text-n-ruby-11"
    >
      {{ t('CRM_CONTACT_MEMORY.LOAD_ERROR') }}
      <button type="button" class="p-0 underline text-n-ruby-11" @click="load">
        {{ t('CRM_CONTACT_MEMORY.RETRY') }}
      </button>
    </p>
    <template v-else-if="hasLoaded">
      <form
        v-if="isAdding"
        class="flex flex-col gap-2"
        data-testid="memory-form"
        @submit.prevent="save"
      >
        <textarea
          v-model="draft"
          rows="3"
          class="w-full px-2 py-1.5 mb-0 text-sm rounded-lg resize-y bg-n-alpha-black2 text-n-slate-12 outline outline-1 outline-n-weak focus:outline-n-brand"
          :maxlength="maxContent"
          :placeholder="t('CRM_CONTACT_MEMORY.PLACEHOLDER')"
          :aria-label="t('CRM_CONTACT_MEMORY.ADD')"
          data-testid="memory-input"
        />
        <div class="flex flex-wrap items-center gap-2">
          <button
            type="submit"
            class="px-2 py-1 text-xs font-medium rounded-md bg-n-brand text-white disabled:opacity-50"
            :disabled="!canSave"
            data-testid="memory-save"
          >
            {{ t('CRM_CONTACT_MEMORY.SAVE') }}
          </button>
          <button
            type="button"
            class="px-2 py-1 text-xs rounded-md text-n-slate-11 hover:bg-n-alpha-2"
            @click="closeForm"
          >
            {{ t('CRM_CONTACT_MEMORY.CANCEL') }}
          </button>
          <span class="text-xs tabular-nums ms-auto text-n-slate-10">
            {{
              t('CRM_CONTACT_MEMORY.CHARACTERS', {
                count: draft.length,
                max: maxContent,
              })
            }}
          </span>
        </div>
      </form>
      <p
        v-if="!memories.length && !isAdding"
        class="mb-0 text-xs text-n-slate-11"
        data-testid="memory-empty"
      >
        {{ t('CRM_CONTACT_MEMORY.EMPTY') }}
      </p>
      <ul v-else-if="memories.length" class="flex flex-col gap-1 m-0 list-none">
        <li
          v-for="memory in memories"
          :key="memory.id"
          class="flex items-start min-w-0 gap-2 group"
          data-testid="memory-row"
        >
          <span class="flex flex-col flex-1 min-w-0">
            <span
              class="text-sm break-words whitespace-pre-line text-n-slate-12"
            >
              {{ memory.content }}
            </span>
            <span v-if="memory.created_by" class="text-xs text-n-slate-10">
              {{ t('CRM_CONTACT_MEMORY.BY', { name: memory.created_by }) }}
            </span>
            <span
              v-if="confirmingId === memory.id"
              class="flex flex-wrap items-center gap-1 mt-1"
            >
              <span class="text-xs text-n-ruby-11">
                {{ t('CRM_CONTACT_MEMORY.CONFIRM_DELETE') }}
              </span>
              <button
                type="button"
                class="px-1.5 py-0.5 text-xs rounded bg-n-ruby-9 text-white disabled:opacity-50"
                :disabled="busyId === memory.id"
                data-testid="memory-confirm-delete"
                @click="remove(memory)"
              >
                {{ t('CRM_CONTACT_MEMORY.YES') }}
              </button>
              <button
                type="button"
                class="px-1.5 py-0.5 text-xs rounded text-n-slate-11 hover:bg-n-alpha-2"
                @click="confirmingId = null"
              >
                {{ t('CRM_CONTACT_MEMORY.CANCEL') }}
              </button>
            </span>
          </span>
          <button
            v-if="confirmingId !== memory.id"
            type="button"
            class="flex items-center justify-center flex-shrink-0 p-0 rounded size-6 text-n-slate-10 hover:bg-n-alpha-2 hover:text-n-ruby-11"
            :aria-label="t('CRM_CONTACT_MEMORY.DELETE')"
            :title="t('CRM_CONTACT_MEMORY.DELETE')"
            data-testid="memory-delete"
            @click="confirmingId = memory.id"
          >
            <Icon icon="i-lucide-trash-2" class="flex-shrink-0 size-3.5" />
          </button>
        </li>
      </ul>
    </template>
  </section>
</template>
