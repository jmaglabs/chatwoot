<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useDebounceFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import InstagramCommentsAPI from 'dashboard/api/instagramComments';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import AdPicture from '../../crm/ads/AdPicture.vue';
import { errorText, failureOf, NO_PERMISSION } from '../errors';
import { useInstagramComments } from '../useInstagramComments';
import CommentItem from './CommentItem.vue';
import SyncNotice from './SyncNotice.vue';

// One post (or every post, without postId); another one mounts it again.
const props = defineProps({
  inboxId: { type: Number, required: true },
  postId: { type: Number, default: null },
  // Missing while an old post, opened by its address, is not in the list.
  post: { type: Object, default: undefined },
});
const emit = defineEmits(['back', 'choosePost', 'changed']);

const REFRESH_DELAY = 1000;
const { t } = useI18n();
const route = useRoute();

// The address may ask for one of the lists that wait for a person (the notice
// of "Responder todos com IA" and the overview of the social networks).
const ASKED = ['awaiting', 'needs_you', 'suggested'];
const asked = () =>
  ASKED.includes(route.query.filter) ? route.query.filter : '';
const filter = ref(asked());
watch(
  () => route.query.filter,
  () => {
    filter.value = asked();
  }
);
const {
  threads,
  isLoading,
  isReading,
  isSyncing,
  hasMore,
  loadError,
  syncError,
  load,
  refresh,
  sync,
  loadMore,
  replaceThread,
} = useInstagramComments({
  inboxId: props.inboxId,
  postId: props.postId,
  filter,
});

const filters = computed(() => [
  { key: '', label: t('INSTAGRAM_COMMENTS.FILTERS.ALL') },
  { key: 'awaiting', label: t('INSTAGRAM_COMMENTS.FILTERS.AWAITING') },
  { key: 'needs_you', label: t('INSTAGRAM_COMMENTS.FILTERS.NEEDS_YOU') },
  { key: 'suggested', label: t('INSTAGRAM_COMMENTS.FILTERS.SUGGESTED') },
  { key: 'hidden', label: t('INSTAGRAM_COMMENTS.FILTERS.HIDDEN') },
]);
const activeFilter = computed(() =>
  filters.value.findIndex(({ key }) => key === filter.value)
);
// On a narrow screen the filters scroll sideways: the chosen one is shown.
const filterStrip = ref(null);
const showActiveFilter = async () => {
  await nextTick();
  const strip = filterStrip.value;
  const button = strip?.querySelectorAll('button')[activeFilter.value];
  if (!button) return;
  const end = button.offsetLeft + button.offsetWidth - strip.clientWidth;
  if (end > strip.scrollLeft) strip.scrollLeft = end;
};
onMounted(showActiveFilter);
watch(activeFilter, showActiveFilter);
const emptyMessage = computed(() => {
  if (filter.value === 'awaiting')
    return t('INSTAGRAM_COMMENTS.EMPTY.AWAITING');
  if (filter.value === 'needs_you')
    return t('INSTAGRAM_COMMENTS.EMPTY.NEEDS_YOU');
  if (filter.value === 'suggested')
    return t('INSTAGRAM_COMMENTS.EMPTY.SUGGESTED');
  if (filter.value === 'hidden') return t('INSTAGRAM_COMMENTS.EMPTY.HIDDEN');
  return t('INSTAGRAM_COMMENTS.EMPTY.ALL');
});
const shownPost = computed(
  () => props.post || (props.postId && threads.value[0]?.post) || null
);

const refreshSoon = useDebounceFn(refresh, REFRESH_DELAY);
useEmitter(BUS_EVENTS.INSTAGRAM_COMMENTS_UPDATED, data => {
  if (data.inbox_id !== props.inboxId) return;
  if (!props.postId || data.post_id === props.postId) refreshSoon();
});

const onUpdate = thread => {
  replaceThread(thread);
  emit('changed');
};

// Meta refused an answer for lack of permission: there is something to do about it.
const refusal = ref(null);
const onRefused = error => {
  const failure = failureOf(error, t('INSTAGRAM_COMMENTS.ACTIONS.ERROR'));
  if (failure.code === NO_PERMISSION) refusal.value = failure;
};
const retry = () => {
  refusal.value = null;
  sync();
};

const busyId = ref(null);
const act = async (comment, request, success) => {
  busyId.value = comment.id;
  try {
    const { data } = await request(comment.id);
    useAlert(success);
    if (data) replaceThread(data);
    else await refresh();
    emit('changed');
  } catch (error) {
    useAlert(errorText(error, t('INSTAGRAM_COMMENTS.ACTIONS.ERROR')));
    onRefused(error);
  } finally {
    busyId.value = null;
  }
};
const unhide = comment =>
  act(
    comment,
    id => InstagramCommentsAPI.unhide(id),
    t('INSTAGRAM_COMMENTS.UNHIDE.SUCCESS')
  );

// Hiding and deleting change what the public sees: they ask first.
const hideDialog = ref(null);
const deleteDialog = ref(null);
const chosen = ref(null);
const askToHide = comment => {
  chosen.value = comment;
  hideDialog.value.open();
};
const askToDelete = comment => {
  chosen.value = comment;
  deleteDialog.value.open();
};
const hide = async () => {
  await act(
    chosen.value,
    id => InstagramCommentsAPI.hide(id),
    t('INSTAGRAM_COMMENTS.HIDE.SUCCESS')
  );
  hideDialog.value?.close();
};
const remove = async () => {
  await act(
    chosen.value,
    id => InstagramCommentsAPI.delete(id),
    t('INSTAGRAM_COMMENTS.DELETE.SUCCESS')
  );
  deleteDialog.value?.close();
};
</script>

<template>
  <div class="flex-col h-full min-h-0">
    <div class="flex flex-col gap-3 px-4 py-3 border-b shrink-0 border-n-weak">
      <div class="flex items-center min-w-0 gap-3">
        <Button
          type="button"
          size="sm"
          variant="ghost"
          color="slate"
          icon="i-lucide-chevron-left"
          class="lg:hidden shrink-0 -ms-2 rtl:[&>span]:rotate-180"
          :aria-label="t('INSTAGRAM_COMMENTS.POSTS.BACK')"
          data-testid="instagram-back"
          @click="emit('back')"
        />
        <AdPicture
          v-if="shownPost"
          :src="shownPost.thumbnail_url || ''"
          class="rounded-lg shrink-0 size-12"
        />
        <div class="flex flex-col flex-1 min-w-0 gap-0.5">
          <h2
            class="m-0 text-sm font-medium break-words text-n-slate-12 line-clamp-2"
          >
            <template v-if="shownPost">
              {{
                shownPost.caption || t('INSTAGRAM_COMMENTS.POSTS.NO_CAPTION')
              }}
            </template>
            <template v-else-if="!postId">
              {{ t('INSTAGRAM_COMMENTS.POSTS.ALL') }}
            </template>
          </h2>
          <div
            v-if="shownPost"
            class="flex flex-wrap text-xs gap-x-2 text-n-slate-11"
          >
            <LastActivity
              v-if="shownPost.posted_at"
              :time="shownPost.posted_at"
            />
            <a
              v-if="shownPost.permalink"
              :href="shownPost.permalink"
              target="_blank"
              rel="noopener noreferrer"
              class="font-medium text-n-blue-11 hover:underline"
            >
              {{ t('INSTAGRAM_COMMENTS.POSTS.OPEN') }}
            </a>
          </div>
        </div>
        <Button
          type="button"
          size="sm"
          variant="ghost"
          color="slate"
          icon="i-lucide-refresh-cw"
          class="shrink-0"
          :aria-label="t('INSTAGRAM_COMMENTS.REFRESH')"
          :title="t('INSTAGRAM_COMMENTS.REFRESH')"
          :disabled="isSyncing || isReading"
          @click="postId ? sync() : refresh()"
        />
      </div>
      <div ref="filterStrip" class="overflow-x-auto no-scrollbar">
        <TabBar
          :tabs="filters"
          :initial-active-tab="activeFilter"
          role="group"
          :aria-label="t('INSTAGRAM_COMMENTS.FILTERS.LABEL')"
          class="min-w-max"
          data-testid="instagram-filters"
          @tab-changed="filter = $event.key"
        />
      </div>
    </div>

    <SyncNotice
      v-if="refusal && !syncError"
      class="mx-4 mt-3 shrink-0"
      :failure="refusal"
      :inbox-id="inboxId"
      @retry="retry"
    />
    <div class="flex-1 min-h-0 px-4 pt-3 pb-24 overflow-y-auto md:pb-6">
      <div class="flex flex-col max-w-3xl gap-3 mx-auto">
        <SyncNotice
          v-if="syncError"
          :failure="syncError"
          :inbox-id="inboxId"
          @retry="retry"
        />
        <p
          v-else-if="isSyncing"
          role="status"
          class="mb-0 text-xs text-center text-n-slate-11"
        >
          {{ t('INSTAGRAM_COMMENTS.SYNCING') }}
        </p>
        <ListingState
          v-if="isLoading || (loadError && !threads.length)"
          :is-loading="isLoading"
          :error="loadError"
          @retry="load"
        />
        <ListingState
          v-else-if="!threads.length && !isSyncing"
          :message="emptyMessage"
        />
        <ul v-else class="flex flex-col gap-3 p-0 m-0 list-none">
          <li
            v-for="thread in threads"
            :key="thread.id"
            class="flex flex-col gap-3 p-3 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
            data-testid="comment-thread"
          >
            <button
              v-if="!postId"
              type="button"
              class="flex items-center min-w-0 gap-2 text-xs text-start text-n-slate-11 hover:text-n-slate-12"
              data-testid="comment-post"
              @click="emit('choosePost', thread.post.id)"
            >
              <AdPicture
                :src="thread.post.thumbnail_url || ''"
                class="rounded shrink-0 size-6"
              />
              <span class="truncate">
                {{
                  thread.post.caption ||
                  t('INSTAGRAM_COMMENTS.POSTS.NO_CAPTION')
                }}
              </span>
            </button>
            <CommentItem
              :comment="thread"
              :is-busy="busyId === thread.id"
              @update="onUpdate"
              @refused="onRefused"
              @hide="askToHide"
              @unhide="unhide"
              @remove="askToDelete"
            />
            <ul
              v-if="thread.replies.length"
              class="flex flex-col gap-3 p-0 m-0 list-none ps-4 sm:ps-8"
            >
              <li v-for="reply in thread.replies" :key="reply.id">
                <CommentItem
                  :comment="reply"
                  is-reply
                  :is-busy="busyId === reply.id"
                  @update="onUpdate"
                  @refused="onRefused"
                  @hide="askToHide"
                  @unhide="unhide"
                  @remove="askToDelete"
                />
              </li>
            </ul>
          </li>
        </ul>
        <Button
          v-if="hasMore && !isLoading"
          type="button"
          size="sm"
          variant="faded"
          color="slate"
          class="self-center"
          :label="t('INSTAGRAM_COMMENTS.LOAD_MORE')"
          :is-loading="isReading || isSyncing"
          :disabled="isReading || isSyncing"
          data-testid="instagram-more-comments"
          @click="loadMore"
        />
      </div>
    </div>

    <Dialog
      ref="hideDialog"
      :title="t('INSTAGRAM_COMMENTS.HIDE.TITLE')"
      :description="t('INSTAGRAM_COMMENTS.HIDE.DESCRIPTION')"
      :confirm-button-label="t('INSTAGRAM_COMMENTS.HIDE.CONFIRM')"
      :is-loading="Boolean(busyId)"
      @confirm="hide"
    />
    <Dialog
      ref="deleteDialog"
      type="alert"
      :title="t('INSTAGRAM_COMMENTS.DELETE.TITLE')"
      :description="t('INSTAGRAM_COMMENTS.DELETE.DESCRIPTION')"
      :confirm-button-label="t('INSTAGRAM_COMMENTS.DELETE.CONFIRM')"
      :is-loading="Boolean(busyId)"
      @confirm="remove"
    />
  </div>
</template>
