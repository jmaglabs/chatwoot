<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import WebmailAPI from 'dashboard/api/webmail';
import Button from 'dashboard/components-next/button/Button.vue';
import { composeRoute, threadRoute } from '../helpers/folders';
import {
  formatFullDate,
  formatListDate,
  lastPage,
  paginationRange,
} from '../helpers/threadFormat';
import { serverErrorMessage } from '../helpers/errors';

const props = defineProps({
  accountId: { type: Number, required: true },
  inboxId: { type: Number, default: null },
  page: { type: Number, default: 1 },
  showInbox: { type: Boolean, default: false },
});

// changed: a draft was deleted, the page refreshes the folder counts.
const emit = defineEmits(['changed', 'page']);

const { t, locale } = useI18n();

const drafts = ref([]);
const meta = ref({ total: 0, page: 1, perPage: 25 });
const isLoading = ref(false);
const hasError = ref(false);
const deletingId = ref(null);
let latestRequest = 0;

const fetchDrafts = async () => {
  latestRequest += 1;
  const request = latestRequest;
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await WebmailAPI.getDrafts({
      inboxId: props.inboxId,
      page: props.page,
    });
    if (request !== latestRequest) return;
    drafts.value = data?.payload || [];
    meta.value = {
      total: data?.meta?.total || 0,
      page: data?.meta?.page || 1,
      perPage: data?.meta?.per_page || 25,
    };
  } catch (error) {
    if (request !== latestRequest) return;
    drafts.value = [];
    hasError.value = true;
  } finally {
    if (request === latestRequest) isLoading.value = false;
  }
};

watch(() => [props.inboxId, props.page], fetchDrafts, { immediate: true });

const MODE_KEYS = {
  reply: 'WEBMAIL.DRAFTS.REPLY',
  reply_all: 'WEBMAIL.DRAFTS.REPLY_ALL',
  forward: 'WEBMAIL.DRAFTS.FORWARD',
};

const draftRoute = draft => {
  if (draft.mode === 'new' || !draft.conversation_id) {
    return composeRoute({
      accountId: props.accountId,
      inboxId: props.inboxId,
      draftId: draft.id,
    });
  }
  return threadRoute({
    accountId: props.accountId,
    folder: 'drafts',
    threadId: draft.conversation_id,
    inboxId: props.inboxId,
    draftId: draft.id,
  });
};

const rows = computed(() => {
  const now = new Date();
  return drafts.value.map(draft => ({
    id: draft.id,
    to: draftRoute(draft),
    mode: MODE_KEYS[draft.mode] ? t(MODE_KEYS[draft.mode]) : '',
    recipients: (draft.to_emails || []).join(', '),
    subject: draft.subject || t('WEBMAIL.LIST.NO_SUBJECT'),
    snippet: draft.snippet || '',
    inboxName: props.showInbox ? draft.inbox_name || '' : '',
    date: formatListDate(draft.updated_at, {
      locale: locale.value,
      now,
      yesterdayLabel: t('WEBMAIL.LIST.YESTERDAY'),
    }),
    dateTitle: formatFullDate(draft.updated_at, { locale: locale.value }),
  }));
});

const range = computed(() =>
  paginationRange({
    page: meta.value.page,
    perPage: meta.value.perPage,
    total: meta.value.total,
  })
);

const hasNextPage = computed(
  () =>
    meta.value.page <
    lastPage({ perPage: meta.value.perPage, total: meta.value.total })
);

const deleteDraft = async id => {
  deletingId.value = id;
  try {
    await WebmailAPI.deleteDraft(id);
    useAlert(t('WEBMAIL.DRAFTS.DELETED'));
    emit('changed');
    await fetchDrafts();
  } catch (error) {
    useAlert(serverErrorMessage(error, t('WEBMAIL.COMPOSER.DISCARD_ERROR')));
  } finally {
    deletingId.value = null;
  }
};

defineExpose({ refresh: fetchDrafts });
</script>

<template>
  <section class="flex min-h-0 min-w-0 flex-1 flex-col">
    <div
      class="flex h-12 flex-shrink-0 items-center gap-1 border-b border-n-weak px-2 md:px-3"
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
        @click="fetchDrafts"
      />
      <div class="flex items-center gap-1 ltr:ml-auto rtl:mr-auto">
        <span
          v-if="range.total"
          class="whitespace-nowrap px-1 text-sm tabular-nums text-n-slate-11"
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
          :disabled="meta.page <= 1 || isLoading"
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
          @click="emit('page', meta.page + 1)"
        />
      </div>
    </div>

    <div class="min-h-0 flex-1 overflow-y-auto">
      <ul
        v-if="isLoading && !rows.length"
        class="flex flex-col"
        :aria-label="t('WEBMAIL.LIST.LOADING')"
        aria-busy="true"
      >
        <li
          v-for="index in 5"
          :key="index"
          class="flex animate-pulse items-center gap-3 border-b border-n-weak px-4 py-3"
        >
          <span class="h-3 w-32 rounded bg-n-alpha-2" />
          <span class="h-3 flex-1 rounded bg-n-alpha-1" />
          <span class="h-3 w-10 rounded bg-n-alpha-2" />
        </li>
      </ul>
      <div
        v-else-if="hasError"
        class="flex flex-col items-center gap-3 px-6 py-16 text-center"
        role="alert"
        data-test="drafts-error"
      >
        <span class="i-lucide-circle-alert size-6 text-n-ruby-9" />
        <p class="text-sm text-n-slate-12">
          {{ t('WEBMAIL.DRAFTS.LOAD_ERROR') }}
        </p>
        <Button
          type="button"
          :label="t('WEBMAIL.LIST.TRY_AGAIN')"
          variant="faded"
          color="slate"
          size="sm"
          @click="fetchDrafts"
        />
      </div>
      <div
        v-else-if="!rows.length"
        class="flex flex-col items-center gap-3 px-6 py-16 text-center"
        data-test="drafts-empty"
      >
        <span class="i-lucide-file-pen-line size-8 text-n-slate-9" />
        <p class="max-w-sm text-sm text-n-slate-11">
          {{ t('WEBMAIL.EMPTY.DRAFTS') }}
        </p>
      </div>
      <ul v-else class="flex flex-col">
        <li
          v-for="row in rows"
          :key="row.id"
          class="group flex items-center gap-1 border-b border-n-weak px-2 hover:bg-n-alpha-1 md:px-3"
          :data-test="`draft-row-${row.id}`"
        >
          <router-link
            :to="row.to"
            class="flex min-w-0 flex-1 flex-col gap-0.5 rounded-lg px-1 py-2.5 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand md:flex-row md:items-center md:gap-3"
          >
            <span
              class="flex min-w-0 items-center gap-2 text-sm text-n-slate-12 md:w-56 md:flex-shrink-0"
            >
              <span
                v-if="row.mode"
                class="inline-flex h-5 flex-shrink-0 items-center rounded-md bg-n-alpha-2 px-1.5 text-xs text-n-slate-11"
              >
                {{ row.mode }}
              </span>
              <span class="truncate">
                {{ row.recipients || t('WEBMAIL.DRAFTS.NO_RECIPIENTS') }}
              </span>
            </span>
            <span class="min-w-0 flex-1 truncate text-sm">
              <span class="text-n-slate-12">{{ row.subject }}</span>
              <span class="text-n-slate-11">
                — {{ row.snippet || t('WEBMAIL.DRAFTS.NO_CONTENT') }}
              </span>
            </span>
            <span class="flex flex-shrink-0 items-center gap-2">
              <span
                v-if="row.inboxName"
                class="hidden h-5 max-w-[10rem] items-center truncate rounded-md bg-n-alpha-2 px-1.5 text-xs text-n-slate-11 md:inline-flex"
              >
                {{ row.inboxName }}
              </span>
              <time
                class="min-w-[3.5rem] text-xs text-n-slate-11 ltr:text-right rtl:text-left"
                :title="row.dateTitle"
              >
                {{ row.date }}
              </time>
            </span>
          </router-link>
          <Button
            type="button"
            icon="i-lucide-trash-2"
            variant="ghost"
            color="slate"
            size="sm"
            :aria-label="t('WEBMAIL.DRAFTS.DELETE')"
            :title="t('WEBMAIL.DRAFTS.DELETE')"
            :is-loading="deletingId === row.id"
            :disabled="deletingId !== null"
            :data-test="`draft-delete-${row.id}`"
            @click="deleteDraft(row.id)"
          />
        </li>
      </ul>
    </div>
  </section>
</template>
