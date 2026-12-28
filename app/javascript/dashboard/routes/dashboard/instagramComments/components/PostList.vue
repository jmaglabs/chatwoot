<script setup>
import { useI18n } from 'vue-i18n';

import Button from 'dashboard/components-next/button/Button.vue';
import AdPicture from '../../crm/ads/AdPicture.vue';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import SyncNotice from './SyncNotice.vue';

defineProps({
  inboxId: { type: Number, required: true },
  posts: { type: Array, required: true },
  selectedId: { type: Number, default: null },
  awaitingCount: { type: Number, default: 0 },
  isSyncing: { type: Boolean, default: false },
  syncError: { type: Object, default: null },
  hasMore: { type: Boolean, default: false },
});
const emit = defineEmits(['choose', 'sync', 'loadMore']);

const { t } = useI18n();
</script>

<template>
  <nav
    class="flex-col h-full gap-2 px-3 pt-3 pb-24 overflow-y-auto md:pb-4"
    :aria-label="t('INSTAGRAM_COMMENTS.POSTS.TITLE')"
  >
    <SyncNotice
      v-if="syncError"
      :failure="syncError"
      :inbox-id="inboxId"
      @retry="emit('sync')"
    />
    <ul class="flex flex-col gap-1 p-0 m-0 list-none">
      <li>
        <button
          type="button"
          class="flex items-center w-full gap-3 p-2 rounded-xl text-start hover:bg-n-alpha-1"
          :class="{ 'lg:bg-n-alpha-2': !selectedId }"
          :aria-current="!selectedId || undefined"
          data-testid="instagram-all-posts"
          @click="emit('choose', null)"
        >
          <span
            class="flex items-center justify-center rounded-lg shrink-0 size-14 bg-n-alpha-2 text-n-slate-11"
          >
            <span class="i-lucide-messages-square size-5" />
          </span>
          <span class="flex flex-col flex-1 min-w-0 gap-0.5">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('INSTAGRAM_COMMENTS.POSTS.ALL') }}
            </span>
            <span v-if="awaitingCount" class="text-xs text-n-amber-11">
              {{
                t('INSTAGRAM_COMMENTS.POSTS.AWAITING', { count: awaitingCount })
              }}
            </span>
            <span v-else class="text-xs text-n-slate-11">
              {{ t('INSTAGRAM_COMMENTS.POSTS.ALL_HINT') }}
            </span>
          </span>
        </button>
      </li>
      <li v-for="post in posts" :key="post.id">
        <button
          type="button"
          class="flex items-center w-full gap-3 p-2 rounded-xl text-start hover:bg-n-alpha-1"
          :class="{ 'lg:bg-n-alpha-2': post.id === selectedId }"
          :aria-current="post.id === selectedId || undefined"
          data-testid="instagram-post"
          @click="emit('choose', post.id)"
        >
          <AdPicture
            :src="post.thumbnail_url || ''"
            class="rounded-lg shrink-0 size-14"
          />
          <span class="flex flex-col flex-1 min-w-0 gap-0.5">
            <span class="text-sm break-words text-n-slate-12 line-clamp-2">
              {{ post.caption || t('INSTAGRAM_COMMENTS.POSTS.NO_CAPTION') }}
            </span>
            <span
              class="flex flex-wrap text-xs gap-x-2 gap-y-0.5 text-n-slate-11"
            >
              <LastActivity v-if="post.posted_at" :time="post.posted_at" />
              <span>
                {{
                  t(
                    'INSTAGRAM_COMMENTS.POSTS.COMMENTS',
                    { count: post.comments_count },
                    post.comments_count
                  )
                }}
              </span>
              <span v-if="post.awaiting_count" class="text-n-amber-11">
                {{
                  t('INSTAGRAM_COMMENTS.POSTS.AWAITING', {
                    count: post.awaiting_count,
                  })
                }}
              </span>
            </span>
          </span>
        </button>
      </li>
    </ul>
    <p
      v-if="!posts.length && !isSyncing && !syncError"
      class="px-2 py-6 mb-0 text-sm text-center text-n-slate-11"
    >
      {{ t('INSTAGRAM_COMMENTS.POSTS.EMPTY') }}
    </p>
    <p
      v-if="isSyncing && !hasMore"
      role="status"
      class="px-2 py-2 mb-0 text-xs text-center text-n-slate-11"
    >
      {{ t('INSTAGRAM_COMMENTS.SYNCING') }}
    </p>
    <Button
      v-if="hasMore"
      type="button"
      size="sm"
      variant="faded"
      color="slate"
      class="self-center shrink-0"
      :label="t('INSTAGRAM_COMMENTS.LOAD_MORE')"
      :is-loading="isSyncing"
      :disabled="isSyncing"
      data-testid="instagram-more-posts"
      @click="emit('loadMore')"
    />
  </nav>
</template>
