<script setup>
import { computed, nextTick, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { vOnClickOutside } from '@vueuse/components';
import { useAlert } from 'dashboard/composables';
import { usePolicy } from 'dashboard/composables/usePolicy';
import WebmailAPI from 'dashboard/api/webmail';
import ConversationApi from 'dashboard/api/inbox/conversation';
import MessageApi from 'dashboard/api/inbox/message';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Label from 'dashboard/components-next/label/Label.vue';
import MailboxLabelMenu from './MailboxLabelMenu.vue';
import MailboxMessageCard from './MailboxMessageCard.vue';
import MailboxReplyComposer from './MailboxReplyComposer.vue';
import { useMailboxActions } from '../composables/useMailboxActions';
import {
  ACTION_ICONS,
  actionLabelKey,
  listRoute,
  neighborThreadIds,
  threadActions,
  threadRoute,
} from '../helpers/folders';
import { REPLY_MODES, findReplyTarget } from '../helpers/recipients';
import { serverErrorMessage } from '../helpers/errors';

const props = defineProps({
  accountId: { type: Number, required: true },
  threadId: { type: Number, required: true },
  folder: { type: String, default: null },
  label: { type: String, default: null },
  inboxId: { type: Number, default: null },
  page: { type: Number, default: 1 },
  query: { type: String, default: '' },
  // Draft to continue (?draft=), from the Drafts folder.
  draftId: { type: Number, default: null },
  // Answer to start (?reply= and ?message=), from a folder of the provider.
  replyMode: { type: String, default: null },
  replyMessageId: { type: Number, default: null },
  // Threads of the list page, for the previous/next arrows.
  threads: { type: Array, default: () => [] },
  labels: { type: Array, default: () => [] },
  // Bumped by the page on realtime events for this thread.
  refreshToken: { type: Number, default: 0 },
});
// read: opened and marked as read. changed: an action or reply worked.
// patch: change the matching row of the list without a reload.
const emit = defineEmits(['read', 'changed', 'patch']);
// Matches MAX_THREAD_MESSAGES on the threads API.
const MAX_THREAD_MESSAGES = 500;
// Actions after which the thread leaves the folder being read.
const MOVE_ACTIONS = [
  'archive',
  'unarchive',
  'trash',
  'restore',
  'spam',
  'not_spam',
];

const { t } = useI18n();
const { can } = usePolicy();
const canReply = computed(() => can('conversation_reply'));
const canUpdate = computed(() => can('conversation_update'));
const router = useRouter();
const { isRunning, runAction } = useMailboxActions();

const thread = ref(null);
const messages = ref([]);
const isLoading = ref(false);
const hasError = ref(false);
const expandedIds = ref(new Set());
const replyState = ref(null);
const restoredDraftId = ref(null);
let latestRequest = 0;

const ids = computed(() => [props.threadId]);

const markRead = async () => {
  try {
    await ConversationApi.markMessageRead({ id: props.threadId });
    if (thread.value) thread.value = { ...thread.value, unread: false };
    emit('read', props.threadId);
  } catch (error) {
    // The thread just stays unread; reading it still works.
  }
};

const load = async ({ silent = false } = {}) => {
  latestRequest += 1;
  const request = latestRequest;
  if (!silent) {
    isLoading.value = true;
    hasError.value = false;
  }
  try {
    const { data } = await WebmailAPI.getThread(props.threadId);
    if (request !== latestRequest) return;
    thread.value = data?.thread || null;
    messages.value = data?.messages || [];
    hasError.value = !thread.value;
    if (thread.value?.unread) markRead();
  } catch (error) {
    if (request !== latestRequest || silent) return;
    thread.value = null;
    messages.value = [];
    hasError.value = true;
  } finally {
    if (request === latestRequest) isLoading.value = false;
  }
};

watch(
  () => props.threadId,
  () => {
    thread.value = null;
    messages.value = [];
    expandedIds.value = new Set();
    replyState.value = null;
    restoredDraftId.value = null;
    load();
  },
  { immediate: true }
);

watch(
  () => props.refreshToken,
  () => load({ silent: true })
);

const backRoute = computed(() =>
  listRoute({
    accountId: props.accountId,
    folder: props.folder,
    label: props.label,
    inboxId: props.inboxId,
    page: props.page,
    query: props.query,
  })
);

const goBack = () => router.push(backRoute.value);

const routeForThread = threadId =>
  threadRoute({
    accountId: props.accountId,
    folder: props.folder,
    label: props.label,
    threadId,
    inboxId: props.inboxId,
    page: props.page,
    query: props.query,
  });

const neighbors = computed(() =>
  neighborThreadIds(props.threads, props.threadId)
);

const openNeighbor = threadId => {
  if (threadId) router.push(routeForThread(threadId));
};

const subject = computed(
  () => thread.value?.subject?.trim() || t('WEBMAIL.LIST.NO_SUBJECT')
);

const threadLabels = computed(() => thread.value?.labels || []);

const labelChips = computed(() => {
  const colors = Object.fromEntries(
    props.labels.map(label => [label.title, label.color])
  );
  return threadLabels.value.map(title => ({
    title,
    color: colors[title] || null,
  }));
});

const isTruncated = computed(
  () => messages.value.length >= MAX_THREAD_MESSAGES
);

const lastMessageId = computed(() => messages.value.at(-1)?.id ?? null);

const isExpanded = message =>
  message.id === lastMessageId.value || expandedIds.value.has(message.id);

const toggleMessage = message => {
  const next = new Set(expandedIds.value);
  if (next.has(message.id)) next.delete(message.id);
  else next.add(message.id);
  expandedIds.value = next;
};

const replyTarget = computed(() => findReplyTarget(messages.value));

const composerRef = useTemplateRef('composerRef');

const showComposer = async state => {
  replyState.value = {
    ...state,
    key: `${state.mode}-${state.message?.id ?? 'none'}-${state.draft?.id ?? 'new'}`,
  };
  await nextTick();
  composerRef.value?.$el?.scrollIntoView?.({
    behavior: 'smooth',
    block: 'nearest',
  });
};

const openReply = ({ mode, message = replyTarget.value }) => {
  showComposer({ mode, message, draft: null });
};

// Forgets ?draft= so a reload does not bring back a sent or deleted draft.
const clearDraftQuery = () => {
  if (props.draftId) router.replace(routeForThread(props.threadId));
};

const onComposerClose = () => {
  replyState.value = null;
  clearDraftQuery();
};

const onReplySent = () => {
  replyState.value = null;
  clearDraftQuery();
  load({ silent: true });
  emit('changed', { action: 'reply', ids: ids.value });
};

// Failed messages whose retry request is on its way.
const retryingIds = ref(new Set());

const retryMessage = async message => {
  if (retryingIds.value.has(message.id)) return;
  retryingIds.value = new Set([...retryingIds.value, message.id]);
  try {
    await MessageApi.retry(props.threadId, message.id);
    messages.value = messages.value.map(item =>
      item.id === message.id ? { ...item, status: 'sent' } : item
    );
    useAlert(t('WEBMAIL.THREAD.RETRY_QUEUED'));
    load({ silent: true });
  } catch (error) {
    useAlert(serverErrorMessage(error, t('WEBMAIL.THREAD.RETRY_ERROR')));
  } finally {
    const next = new Set(retryingIds.value);
    next.delete(message.id);
    retryingIds.value = next;
  }
};

const restoreDraft = async draftId => {
  restoredDraftId.value = draftId;
  try {
    const { data: draft } = await WebmailAPI.getDraft(draftId);
    if (draftId !== props.draftId) return;
    const forwarded =
      draft.mode === REPLY_MODES.FORWARD
        ? messages.value.find(
            message => message.id === draft.forwarded_message_id
          )
        : null;
    const mode = Object.values(REPLY_MODES).includes(draft.mode)
      ? draft.mode
      : REPLY_MODES.REPLY;
    showComposer({
      mode,
      message: forwarded || replyTarget.value,
      draft,
    });
  } catch (error) {
    useAlert(serverErrorMessage(error, t('WEBMAIL.COMPOSER.DRAFT_LOAD_ERROR')));
    clearDraftQuery();
  }
};

watch(
  () => [props.draftId, thread.value?.id],
  ([draftId, loadedThreadId]) => {
    if (!draftId || !loadedThreadId || !canReply.value) return;
    if (restoredDraftId.value === draftId) return;
    restoreDraft(draftId);
  },
  { immediate: true }
);

// Starts the answer once and leaves the address, so a reload does not repeat it.
watch(
  () => [props.replyMode, thread.value?.id],
  ([mode, loadedThreadId]) => {
    if (!mode || !loadedThreadId || !canReply.value) return;
    openReply({
      mode,
      message: messages.value.find(({ id }) => id === props.replyMessageId),
    });
    router.replace(routeForThread(props.threadId));
  },
  { immediate: true }
);

// Deleting for good is an administrator's, whom no role limits.
const toolbarActions = computed(() =>
  thread.value && canUpdate.value ? threadActions(thread.value) : []
);

const deleteDialog = useTemplateRef('deleteDialog');
const isDeleting = ref(false);

const onToolbarAction = async action => {
  if (action === 'delete_forever') {
    deleteDialog.value?.open();
    return;
  }
  const done = await runAction({ ids: ids.value, action });
  if (!done) return;
  emit('changed', { action, ids: ids.value });
  if (MOVE_ACTIONS.includes(action)) goBack();
};

const markUnread = async () => {
  const done = await runAction({ ids: ids.value, action: 'unread' });
  if (!done) return;
  emit('patch', { ids: ids.value, changes: { unread: true } });
  emit('changed', { action: 'unread', ids: ids.value });
  goBack();
};

const isStarred = computed(() => Boolean(thread.value?.starred));
const starLabel = computed(() =>
  isStarred.value ? t('WEBMAIL.ACTIONS.UNSTAR') : t('WEBMAIL.ACTIONS.STAR')
);

const toggleStar = async () => {
  if (!thread.value) return;
  const starred = isStarred.value;
  thread.value = { ...thread.value, starred: !starred };
  const action = starred ? 'unstar' : 'star';
  const done = await runAction({ ids: ids.value, action }, { notify: false });
  if (!done) {
    thread.value = { ...thread.value, starred };
    return;
  }
  emit('patch', { ids: ids.value, changes: { starred: !starred } });
  emit('changed', { action, ids: ids.value });
};

const isLabelMenuOpen = ref(false);

const onLabelPicked = async title => {
  isLabelMenuOpen.value = false;
  const hasLabel = threadLabels.value.includes(title);
  const action = hasLabel ? 'remove_labels' : 'add_labels';
  const done = await runAction({ ids: ids.value, action, labels: [title] });
  if (!done) return;
  const labels = hasLabel
    ? threadLabels.value.filter(item => item !== title)
    : [...threadLabels.value, title];
  thread.value = { ...thread.value, labels };
  emit('patch', { ids: ids.value, changes: { labels } });
  emit('changed', { action, ids: ids.value });
};

const deleteForever = async () => {
  isDeleting.value = true;
  try {
    await WebmailAPI.deleteThread(props.threadId);
    deleteDialog.value?.close();
    useAlert(t('WEBMAIL.DELETE.SUCCESS'));
    emit('changed', { action: 'delete_forever', ids: ids.value });
    goBack();
  } catch (error) {
    useAlert(serverErrorMessage(error, t('WEBMAIL.DELETE.ERROR')));
  } finally {
    isDeleting.value = false;
  }
};

const bottomActions = [
  {
    mode: REPLY_MODES.REPLY,
    label: 'WEBMAIL.THREAD.REPLY',
    icon: 'i-lucide-reply',
  },
  {
    mode: REPLY_MODES.REPLY_ALL,
    label: 'WEBMAIL.THREAD.REPLY_ALL',
    icon: 'i-lucide-reply-all',
  },
  {
    mode: REPLY_MODES.FORWARD,
    label: 'WEBMAIL.THREAD.FORWARD',
    icon: 'i-lucide-forward',
  },
];
</script>

<template>
  <section class="flex min-h-0 min-w-0 flex-1 flex-col" data-test="thread-view">
    <div
      class="flex h-12 flex-shrink-0 items-center gap-1 border-b border-n-weak px-1 md:px-2"
      data-test="thread-toolbar"
    >
      <Button
        type="button"
        icon="i-lucide-arrow-left"
        variant="ghost"
        color="slate"
        size="sm"
        class="rtl:rotate-180"
        :aria-label="t('WEBMAIL.ACTIONS.BACK')"
        :title="t('WEBMAIL.ACTIONS.BACK')"
        data-test="thread-back"
        @click="goBack"
      />
      <template v-if="thread">
        <span
          class="mx-1 h-5 w-px flex-shrink-0 bg-n-weak"
          aria-hidden="true"
        />
        <Button
          v-for="action in toolbarActions"
          :key="action"
          type="button"
          :icon="ACTION_ICONS[action]"
          variant="ghost"
          color="slate"
          size="sm"
          :aria-label="t(actionLabelKey(action))"
          :title="t(actionLabelKey(action))"
          :disabled="isRunning || isDeleting"
          :data-test="`thread-action-${action}`"
          @click="onToolbarAction(action)"
        />
        <Button
          type="button"
          :icon="ACTION_ICONS.unread"
          variant="ghost"
          color="slate"
          size="sm"
          :aria-label="t('WEBMAIL.ACTIONS.UNREAD')"
          :title="t('WEBMAIL.ACTIONS.UNREAD')"
          :disabled="isRunning"
          data-test="thread-unread"
          @click="markUnread"
        />
        <div
          v-if="canUpdate"
          v-on-click-outside="() => (isLabelMenuOpen = false)"
          class="relative"
        >
          <Button
            type="button"
            icon="i-lucide-tag"
            variant="ghost"
            color="slate"
            size="sm"
            :aria-label="t('WEBMAIL.THREAD.LABELS_MENU')"
            :title="t('WEBMAIL.THREAD.LABELS_MENU')"
            :aria-expanded="isLabelMenuOpen"
            :disabled="isRunning"
            data-test="thread-labels"
            @click="isLabelMenuOpen = !isLabelMenuOpen"
          />
          <MailboxLabelMenu
            v-if="isLabelMenuOpen"
            :labels="labels"
            :selected="threadLabels"
            class="top-full mt-1 ltr:left-0 rtl:right-0"
            data-test="thread-label-menu"
            @select="onLabelPicked"
          />
        </div>
      </template>
      <div class="flex items-center gap-1 ltr:ml-auto rtl:mr-auto">
        <Button
          type="button"
          icon="i-lucide-chevron-left"
          variant="ghost"
          color="slate"
          size="sm"
          class="rtl:rotate-180"
          :aria-label="t('WEBMAIL.ACTIONS.PREVIOUS_THREAD')"
          :title="t('WEBMAIL.ACTIONS.PREVIOUS_THREAD')"
          :disabled="!neighbors.previousId"
          data-test="thread-previous"
          @click="openNeighbor(neighbors.previousId)"
        />
        <Button
          type="button"
          icon="i-lucide-chevron-right"
          variant="ghost"
          color="slate"
          size="sm"
          class="rtl:rotate-180"
          :aria-label="t('WEBMAIL.ACTIONS.NEXT_THREAD')"
          :title="t('WEBMAIL.ACTIONS.NEXT_THREAD')"
          :disabled="!neighbors.nextId"
          data-test="thread-next"
          @click="openNeighbor(neighbors.nextId)"
        />
      </div>
    </div>

    <div class="min-h-0 flex-1 overflow-y-auto">
      <div
        v-if="isLoading && !thread"
        class="mx-auto flex w-full max-w-4xl animate-pulse flex-col gap-4 px-3 py-6 md:px-6"
        :aria-label="t('WEBMAIL.THREAD.LOADING')"
        aria-busy="true"
        role="status"
        data-test="thread-loading"
      >
        <span class="h-6 w-2/3 rounded bg-n-alpha-2" />
        <span class="h-4 w-1/3 rounded bg-n-alpha-1" />
        <span class="h-40 w-full rounded-xl bg-n-alpha-1" />
      </div>
      <div
        v-else-if="hasError"
        class="flex flex-col items-center gap-3 px-6 py-16 text-center"
        role="alert"
        data-test="thread-error"
      >
        <span class="i-lucide-circle-alert size-6 text-n-ruby-9" />
        <p class="max-w-md text-sm text-n-slate-12">
          {{ t('WEBMAIL.THREAD.LOAD_ERROR') }}
        </p>
        <Button
          type="button"
          :label="t('WEBMAIL.ACTIONS.BACK')"
          variant="faded"
          color="slate"
          size="sm"
          @click="goBack"
        />
      </div>
      <article
        v-else-if="thread"
        class="mx-auto flex w-full max-w-4xl flex-col gap-3 px-3 py-4 md:px-6"
      >
        <header class="flex flex-col gap-2">
          <div class="flex items-start gap-2">
            <h1
              class="min-w-0 flex-1 break-words text-xl font-medium text-n-slate-12"
              data-test="thread-subject"
            >
              {{ subject }}
            </h1>
            <button
              type="button"
              class="grid size-8 flex-shrink-0 place-items-center rounded-lg hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
              :aria-pressed="isStarred"
              :aria-label="starLabel"
              :title="starLabel"
              :disabled="isRunning"
              data-test="thread-star"
              @click="toggleStar"
            >
              <span
                class="size-4"
                :class="
                  isStarred
                    ? 'i-ri-star-fill text-n-brand'
                    : 'i-ri-star-line text-n-slate-10'
                "
              />
            </button>
          </div>
          <div class="flex flex-wrap items-center gap-2">
            <Label
              v-for="chip in labelChips"
              :key="chip.title"
              :label="chip"
              compact
            />
            <span
              v-if="thread.inbox_name"
              class="inline-flex h-6 items-center rounded-md bg-n-alpha-2 px-2 text-xs text-n-slate-11"
              data-test="thread-inbox"
            >
              {{ t('WEBMAIL.THREAD.FROM_INBOX', { name: thread.inbox_name }) }}
            </span>
            <span class="text-xs text-n-slate-11">
              {{ t('WEBMAIL.THREAD.MESSAGES', messages.length) }}
            </span>
          </div>
        </header>

        <p
          v-if="isTruncated"
          class="rounded-lg bg-n-alpha-1 px-3 py-2 text-sm text-n-slate-11"
          data-test="thread-truncated"
        >
          {{ t('WEBMAIL.THREAD.TRUNCATED', { count: MAX_THREAD_MESSAGES }) }}
        </p>

        <MailboxMessageCard
          v-for="message in messages"
          :key="message.id"
          :message="message"
          :thread="thread"
          :expanded="isExpanded(message)"
          :collapsible="message.id !== lastMessageId"
          :retrying="retryingIds.has(message.id)"
          @toggle="toggleMessage(message)"
          @reply="openReply"
          @retry="retryMessage"
        />

        <MailboxReplyComposer
          v-if="replyState"
          ref="composerRef"
          :key="replyState.key"
          :thread="thread"
          :message="replyState.message"
          :mode="replyState.mode"
          :draft="replyState.draft"
          @sent="onReplySent"
          @close="onComposerClose"
        />
        <div
          v-else-if="replyTarget && canReply"
          class="flex flex-wrap gap-2 pt-1"
          data-test="thread-reply-buttons"
        >
          <Button
            v-for="item in bottomActions"
            :key="item.mode"
            type="button"
            :label="t(item.label)"
            :icon="item.icon"
            variant="outline"
            color="slate"
            size="sm"
            :data-test="`thread-${item.mode}`"
            @click="openReply({ mode: item.mode })"
          />
        </div>
      </article>
    </div>

    <Dialog
      ref="deleteDialog"
      type="edit"
      :title="t('WEBMAIL.DELETE.TITLE')"
      :description="t('WEBMAIL.DELETE.DESCRIPTION')"
      :confirm-button-label="t('WEBMAIL.DELETE.CONFIRM')"
      :is-loading="isDeleting"
      @confirm="deleteForever"
    />
  </section>
</template>
