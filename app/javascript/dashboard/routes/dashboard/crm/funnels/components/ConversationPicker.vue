<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useDebounceFn } from '@vueuse/core';
import SearchAPI from 'dashboard/api/search';
import { useMapGetter } from 'dashboard/composables/store';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import Button from 'dashboard/components-next/button/Button.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { SEARCH_DEBOUNCE_MS } from '../helpers/constants';

// Links a task to a conversation, found by its number or its contact. The
// contact of the task comes from the conversation.
// Model: { displayId, contactName, inboxId } or null.
const props = defineProps({
  id: { type: String, required: true },
  label: { type: String, required: true },
  disabled: { type: Boolean, default: false },
});

const selected = defineModel({ type: Object, default: null });

const { t } = useI18n();
const getInbox = useMapGetter('inboxes/getInbox');
const searchRequest = useAbortableRequest();

const query = ref('');
const results = ref([]);
const hasSearched = ref(false);
const hasError = ref(false);

const searchTerm = computed(() => query.value.trim().replace(/^#/, ''));

const inboxFor = inboxId => {
  if (!inboxId) return null;
  const record = getInbox.value(inboxId);
  return record?.id ? record : null;
};

const optionLabel = item =>
  t('CRM_FUNNELS.TASK.FORM.CONVERSATION_OPTION', {
    id: item.displayId,
    name: item.contactName || '—',
  });

const search = async () => {
  const term = searchTerm.value;
  if (!term) return;
  try {
    const response = await searchRequest.run(signal =>
      SearchAPI.conversations({ q: term, page: 1, signal })
    );
    if (!response) return;
    results.value = (response.data?.payload?.conversations || []).map(
      conversation => ({
        displayId: conversation.id,
        contactName: conversation.contact?.name || '',
        inboxId: conversation.inbox?.id || null,
        inboxName: conversation.inbox?.name || '',
        fallbackInbox: conversation.inbox || null,
      })
    );
    hasError.value = false;
    hasSearched.value = true;
  } catch (error) {
    results.value = [];
    hasError.value = true;
    hasSearched.value = true;
  }
};

const searchLater = useDebounceFn(search, SEARCH_DEBOUNCE_MS);

watch(searchTerm, term => {
  hasSearched.value = false;
  hasError.value = false;
  if (!term) {
    searchRequest.abort();
    results.value = [];
    return;
  }
  searchLater();
});

const choose = item => {
  selected.value = {
    displayId: item.displayId,
    contactName: item.contactName,
    inboxId: item.inboxId,
  };
  query.value = '';
  results.value = [];
};

const clear = () => {
  selected.value = null;
};

const selectedInbox = computed(() => inboxFor(selected.value?.inboxId));
const isSearching = computed(() => searchRequest.isPending.value);
const showEmpty = computed(
  () =>
    hasSearched.value &&
    !hasError.value &&
    !isSearching.value &&
    !results.value.length
);
</script>

<template>
  <div class="flex flex-col gap-1">
    <template v-if="selected">
      <span class="text-sm font-medium text-n-slate-12">{{ props.label }}</span>
      <div
        class="flex items-center min-w-0 gap-2 px-3 py-2 text-sm border rounded-lg border-n-weak bg-n-alpha-1 text-n-slate-12"
      >
        <ChannelIcon
          v-if="selectedInbox"
          :inbox="selectedInbox"
          class="flex-shrink-0 size-4 text-n-slate-11"
        />
        <span class="min-w-0 truncate">{{ optionLabel(selected) }}</span>
        <Button
          icon="i-lucide-x"
          size="xs"
          color="slate"
          variant="ghost"
          type="button"
          class="flex-shrink-0 ms-auto"
          :disabled="disabled"
          :aria-label="t('CRM_FUNNELS.TASK.FORM.CONVERSATION_REMOVE')"
          :title="t('CRM_FUNNELS.TASK.FORM.CONVERSATION_REMOVE')"
          @click="clear"
        />
      </div>
    </template>
    <template v-else>
      <Input
        :id="id"
        v-model="query"
        type="search"
        :label="props.label"
        :placeholder="t('CRM_FUNNELS.TASK.FORM.CONVERSATION_SEARCH')"
        :disabled="disabled"
        autocomplete="off"
      />
      <div v-if="searchTerm" class="flex flex-col gap-1" aria-live="polite">
        <div v-if="isSearching" class="flex items-center gap-2 py-1">
          <Spinner :size="16" class="text-n-slate-11" />
        </div>
        <p
          v-else-if="hasError"
          role="alert"
          class="text-sm text-n-ruby-11 mb-0"
        >
          {{ t('CRM_FUNNELS.TASK.FORM.CONVERSATION_ERROR') }}
        </p>
        <p v-else-if="showEmpty" class="text-sm text-n-slate-11 mb-0">
          {{ t('CRM_FUNNELS.TASK.FORM.CONVERSATION_EMPTY') }}
        </p>
        <ul
          v-else-if="results.length"
          class="flex flex-col gap-0.5 p-1 m-0 list-none border rounded-lg border-n-weak max-h-60 overflow-y-auto"
        >
          <li v-for="item in results" :key="item.displayId">
            <button
              type="button"
              class="flex items-center w-full min-w-0 gap-2 px-2 py-1.5 text-sm text-start rounded-md text-n-slate-12 hover:bg-n-alpha-2 focus-visible:bg-n-alpha-2"
              @click="choose(item)"
            >
              <ChannelIcon
                v-if="inboxFor(item.inboxId) || item.fallbackInbox"
                :inbox="inboxFor(item.inboxId) || item.fallbackInbox"
                class="flex-shrink-0 size-4 text-n-slate-11"
              />
              <span class="min-w-0 truncate">{{ optionLabel(item) }}</span>
              <span
                v-if="item.inboxName"
                class="flex-shrink-0 text-xs truncate ms-auto text-n-slate-11 max-w-[40%]"
              >
                {{ item.inboxName }}
              </span>
            </button>
          </li>
        </ul>
      </div>
    </template>
  </div>
</template>
