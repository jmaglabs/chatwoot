<script setup>
// "Comentários" of Instagram and of the Facebook page: the posts on one side and the comments of the chosen
// one (or of all) on the other. On a phone, one at a time; the address says which.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useDebounceFn } from '@vueuse/core';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

import Button from 'dashboard/components-next/button/Button.vue';

import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import ScreenTabs from 'dashboard/components-next/screenTabs/ScreenTabs.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import CrmEmptyState from '../crm/components/CrmEmptyState.vue';
import CommentsPane from './components/CommentsPane.vue';
import PostList from './components/PostList.vue';
import ReplyAll from './components/ReplyAll.vue';
import { INSTAGRAM_COMMENTS_ROUTE } from './instagramComments.routes';
import { useInstagramPosts } from './useInstagramPosts';

const ALL_POSTS = 'all';
const REFRESH_DELAY = 1000;

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { checkPermissions, isFeatureFlagEnabled } = usePolicy();
const {
  posts,
  inboxes,
  inboxId,
  awaitingCount,
  isFirstLoad,
  loadError,
  syncError,
  isSyncing,
  hasMore,
  load,
  sync,
  loadMore,
  refresh,
} = useInstagramPosts();

const hasChosen = computed(() => Boolean(route.query.post));
const postId = computed(() => Number(route.query.post) || null);
const post = computed(() => posts.value.find(({ id }) => id === postId.value));

const inboxOptions = computed(() =>
  inboxes.value.map(({ id, label }) => ({ value: id, label }))
);

const choosePost = id =>
  router.push({ query: { ...route.query, post: id || ALL_POSTS } });
const backToPosts = () =>
  router.push({ query: { ...route.query, post: undefined } });
const chooseInbox = id => router.push({ query: { inbox: id } });

// It spends AI and publishes in the name of the company: administrators only.
const canReplyAll = computed(
  () =>
    Boolean(inboxId.value) &&
    checkPermissions(['administrator']) &&
    isFeatureFlagEnabled(FEATURE_FLAGS.AI_AGENTS)
);
const replyAll = ref(null);
const showForYou = () =>
  router.push({
    query: { inbox: inboxId.value, post: ALL_POSTS, filter: 'needs_you' },
  });

const loadInbox = () => load(Number(route.query.inbox) || undefined);
watch(
  () => [route.name, route.params.accountId, route.query.inbox],
  ([name]) => name === INSTAGRAM_COMMENTS_ROUTE && loadInbox(),
  { immediate: true }
);

const refreshCounts = useDebounceFn(refresh, REFRESH_DELAY);
useEmitter(BUS_EVENTS.INSTAGRAM_COMMENTS_UPDATED, data => {
  if (data.inbox_id === inboxId.value) refreshCounts();
});
</script>

<template>
  <section class="flex flex-col w-full h-full min-w-0 bg-n-surface-1">
    <header
      class="flex-wrap items-center justify-between gap-3 px-4 py-4 sm:px-6 shrink-0"
      :class="hasChosen ? 'hidden lg:flex' : 'flex'"
    >
      <h1 class="m-0 text-xl font-medium text-n-slate-12">
        {{ t('INSTAGRAM_COMMENTS.TITLE') }}
      </h1>
      <div
        v-if="inboxes.length > 1 || canReplyAll"
        class="flex flex-wrap items-center min-w-0 gap-2"
      >
        <Select
          v-if="inboxes.length > 1"
          :model-value="inboxId"
          :options="inboxOptions"
          :aria-label="t('INSTAGRAM_COMMENTS.INBOX')"
          class="max-w-full [&>select]:max-w-full"
          data-testid="instagram-inbox"
          @update:model-value="chooseInbox"
        />
        <Button
          v-if="canReplyAll"
          type="button"
          size="sm"
          icon="i-lucide-sparkles"
          :label="t('INSTAGRAM_COMMENTS.REPLY_ALL.OPEN')"
          data-testid="instagram-reply-all"
          @click="replyAll?.open()"
        />
      </div>
    </header>
    <div class="px-4 sm:px-6 shrink-0" :class="{ 'max-lg:hidden': hasChosen }">
      <ScreenTabs group="comments" class="!border-b-0" />
    </div>
    <div
      v-if="canReplyAll"
      class="shrink-0"
      :class="{ 'max-lg:hidden': hasChosen }"
    >
      <ReplyAll
        :key="inboxId"
        ref="replyAll"
        :inbox-id="inboxId"
        :inboxes="inboxes"
        @show-for-you="showForYou"
      />
    </div>

    <ListingState
      v-if="isFirstLoad || loadError"
      :is-loading="isFirstLoad"
      :error="loadError"
      @retry="loadInbox"
    />
    <CrmEmptyState
      v-else-if="!inboxId"
      icon="i-lucide-message-circle"
      :title="t('INSTAGRAM_COMMENTS.NO_INBOX.TITLE')"
      :hint="t('INSTAGRAM_COMMENTS.NO_INBOX.HINT')"
    />
    <div v-else class="flex flex-1 min-h-0 border-t border-n-weak">
      <PostList
        class="w-full lg:w-80 xl:w-96 shrink-0 lg:border-e border-n-weak"
        :class="hasChosen ? 'hidden lg:flex' : 'flex'"
        :inbox-id="inboxId"
        :posts="posts"
        :selected-id="postId"
        :awaiting-count="awaitingCount"
        :is-syncing="isSyncing"
        :sync-error="syncError"
        :has-more="hasMore"
        @choose="choosePost"
        @sync="sync"
        @load-more="loadMore"
      />
      <CommentsPane
        :key="`${inboxId}-${postId}`"
        class="flex-1 min-w-0"
        :class="hasChosen ? 'flex' : 'hidden lg:flex'"
        :inbox-id="inboxId"
        :post-id="postId"
        :post="post"
        @back="backToPosts"
        @choose-post="choosePost"
        @changed="refreshCounts"
      />
    </div>
  </section>
</template>
