<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import WebmailAPI from 'dashboard/api/webmail';
import Button from 'dashboard/components-next/button/Button.vue';
import MailboxThreadRow from './MailboxThreadRow.vue';
import { remoteMessageRoute } from '../helpers/folders';
import { buildRemoteRow, remoteFolderName } from '../helpers/remoteFolders';
import { lastPage, paginationRange } from '../helpers/threadFormat';
import { serverErrorMessage } from '../helpers/errors';

const props = defineProps({
  accountId: { type: Number, required: true },
  inboxId: { type: Number, required: true },
  folderId: { type: String, required: true },
  // Null until the folders load.
  folder: { type: Object, default: null },
  page: { type: Number, default: 1 },
  query: { type: String, default: '' },
  // False while one of its emails is open; coming back keeps the rows.
  active: { type: Boolean, default: true },
});

const emit = defineEmits(['page', 'reloadFolders']);

const SKELETON_ROWS = 8;
const EMPTY_META = { total: 0, page: 1, perPage: 25 };

const { t, locale } = useI18n();

const messages = ref([]);
const meta = ref(EMPTY_META);
const isLoading = ref(false);
const errorMessage = ref('');
let latestRequest = 0;
let loadedKey = null;

const load = async () => {
  latestRequest += 1;
  const request = latestRequest;
  isLoading.value = true;
  errorMessage.value = '';
  try {
    const { data } = await WebmailAPI.getRemoteMessages({
      inboxId: props.inboxId,
      folderId: props.folderId,
      page: props.page,
      query: props.query,
    });
    if (request !== latestRequest) return;
    messages.value = data.payload;
    meta.value = {
      total: data.meta.total,
      page: data.meta.page,
      perPage: data.meta.per_page,
      approximateOrder: data.meta.approximate_order,
      searchedTerms: data.meta.searched_terms,
    };
  } catch (error) {
    if (request !== latestRequest) return;
    messages.value = [];
    meta.value = EMPTY_META;
    errorMessage.value = serverErrorMessage(
      error,
      t('WEBMAIL.REMOTE.LIST_ERROR')
    );
    if (error?.response?.data?.code === 'remote_folder_missing') {
      emit('reloadFolders');
    }
  } finally {
    if (request === latestRequest) isLoading.value = false;
  }
};

const listKey = computed(() =>
  JSON.stringify([props.inboxId, props.folderId, props.page, props.query])
);

watch(
  () => (props.active ? listKey.value : null),
  key => {
    if (!key || key === loadedKey) return;
    loadedKey = key;
    messages.value = [];
    load();
  },
  { immediate: true }
);

const refresh = () => {
  load();
  emit('reloadFolders');
};

const rows = computed(() => {
  const now = new Date();
  return messages.value.map(message => ({
    ...buildRemoteRow(message, {
      folder: props.folder,
      locale: locale.value,
      now,
      yesterdayLabel: t('WEBMAIL.LIST.YESTERDAY'),
    }),
    to: remoteMessageRoute({
      accountId: props.accountId,
      remoteFolderId: props.folderId,
      remoteMessageId: message.id,
      inboxId: props.inboxId,
      page: props.page,
      query: props.query,
    }),
  }));
});

const range = computed(() => paginationRange(meta.value));
const hasPreviousPage = computed(() => meta.value.page > 1);
const hasNextPage = computed(() => meta.value.page < lastPage(meta.value));

const emptyMessage = computed(() =>
  props.query
    ? t('WEBMAIL.EMPTY.SEARCH', { query: props.query })
    : t('WEBMAIL.REMOTE.EMPTY')
);

// What the person has to know about the rows on screen.
const notes = computed(() => {
  const list = [];
  if (props.query) {
    list.push(
      t('WEBMAIL.SEARCH.RESULTS', { query: props.query }),
      t('WEBMAIL.REMOTE.SEARCH_FIELDS')
    );
  }
  if (meta.value.searchedTerms) {
    list.push(
      t('WEBMAIL.REMOTE.SEARCHED_TERMS', {
        terms: meta.value.searchedTerms.join(', '),
      })
    );
  }
  if (meta.value.approximateOrder) {
    list.push(t('WEBMAIL.REMOTE.APPROXIMATE_ORDER'));
  }
  return list;
});
</script>

<template>
  <section class="flex min-h-0 min-w-0 flex-1 flex-col" data-test="remote-list">
    <div
      class="flex min-h-12 flex-shrink-0 items-center gap-1 border-b border-n-weak px-1 py-1 md:px-2"
    >
      <Button
        type="button"
        icon="i-lucide-refresh-cw"
        variant="ghost"
        color="slate"
        size="sm"
        :aria-label="t('WEBMAIL.LIST.REFRESH')"
        :title="t('WEBMAIL.LIST.REFRESH')"
        :disabled="isLoading"
        data-test="remote-refresh"
        @click="refresh"
      />
      <h2
        class="min-w-0 flex-1 break-words text-sm font-medium text-n-slate-12"
        data-test="remote-list-title"
      >
        {{ remoteFolderName(folder, t) }}
      </h2>
      <span
        v-if="range.total"
        class="whitespace-nowrap px-1 text-sm tabular-nums text-n-slate-11"
        data-test="remote-pagination"
      >
        {{ t('WEBMAIL.LIST.PAGINATION', range) }}
      </span>
      <Button
        type="button"
        icon="i-lucide-chevron-left"
        variant="ghost"
        color="slate"
        size="sm"
        class="rtl:rotate-180"
        :aria-label="t('WEBMAIL.LIST.PREVIOUS_PAGE')"
        :title="t('WEBMAIL.LIST.PREVIOUS_PAGE')"
        :disabled="!hasPreviousPage || isLoading"
        data-test="remote-previous-page"
        @click="emit('page', meta.page - 1)"
      />
      <Button
        type="button"
        icon="i-lucide-chevron-right"
        variant="ghost"
        color="slate"
        size="sm"
        class="rtl:rotate-180"
        :aria-label="t('WEBMAIL.LIST.NEXT_PAGE')"
        :title="t('WEBMAIL.LIST.NEXT_PAGE')"
        :disabled="!hasNextPage || isLoading"
        data-test="remote-next-page"
        @click="emit('page', meta.page + 1)"
      />
    </div>

    <div
      v-if="notes.length"
      class="flex flex-shrink-0 flex-col gap-1 border-b border-n-weak px-4 py-2 text-sm text-n-slate-11"
      data-test="remote-notes"
    >
      <p v-for="note in notes" :key="note">{{ note }}</p>
    </div>

    <div class="min-h-0 flex-1 overflow-y-auto">
      <ul
        v-if="isLoading && !rows.length"
        class="flex flex-col"
        :aria-label="t('WEBMAIL.LIST.LOADING')"
        aria-busy="true"
        data-test="remote-list-loading"
      >
        <li
          v-for="index in SKELETON_ROWS"
          :key="index"
          class="flex animate-pulse items-center gap-3 border-b border-n-weak px-4 py-3"
        >
          <span class="size-7 rounded-full bg-n-alpha-2" />
          <span class="h-3 w-32 rounded bg-n-alpha-2" />
          <span class="h-3 flex-1 rounded bg-n-alpha-1" />
          <span class="h-3 w-10 rounded bg-n-alpha-2" />
        </li>
      </ul>
      <div
        v-else-if="errorMessage"
        class="flex flex-col items-center gap-3 px-6 py-16 text-center"
        role="alert"
        data-test="remote-list-error"
      >
        <span class="i-lucide-circle-alert size-6 text-n-ruby-9" />
        <p class="max-w-md text-sm text-n-slate-12">{{ errorMessage }}</p>
        <Button
          type="button"
          :label="t('WEBMAIL.LIST.TRY_AGAIN')"
          variant="faded"
          color="slate"
          size="sm"
          @click="load"
        />
      </div>
      <div
        v-else-if="!rows.length"
        class="flex flex-col items-center gap-3 px-6 py-16 text-center"
        data-test="remote-list-empty"
      >
        <span class="i-lucide-inbox size-8 text-n-slate-9" />
        <p class="max-w-sm text-sm text-n-slate-11">{{ emptyMessage }}</p>
      </div>
      <ul v-else class="flex flex-col" :aria-busy="isLoading">
        <MailboxThreadRow
          v-for="row in rows"
          :key="row.id"
          :row="row"
          :to="row.to"
          read-only
        />
      </ul>
    </div>
    <footer
      class="flex-shrink-0 border-t border-n-weak px-4 py-2 text-xs text-n-slate-11"
    >
      {{ t('WEBMAIL.REMOTE.NOTICE') }}
    </footer>
  </section>
</template>
