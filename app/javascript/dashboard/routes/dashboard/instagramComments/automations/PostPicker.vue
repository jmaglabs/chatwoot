<script setup>
// The posts an automation is for. The chosen ones come first, because they may
// be older than the ones already read from the network.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import AdPicture from '../../crm/ads/AdPicture.vue';
import SyncNotice from '../components/SyncNotice.vue';

const props = defineProps({
  posts: { type: Array, required: true },
  // Posts chosen before, with what is needed to show them.
  savedPosts: { type: Array, default: () => [] },
  isLoading: { type: Boolean, default: false },
  inboxId: { type: Number, required: true },
  // { text, code }: the newest posts did not come.
  failure: { type: Object, default: null },
  hasMore: { type: Boolean, default: false },
});
const emit = defineEmits(['sync', 'loadMore']);
const chosenIds = defineModel({ type: Array, default: () => [] });

const { t } = useI18n();

const list = computed(() => {
  const savedIds = props.savedPosts.map(({ id }) => id);
  return [
    ...props.savedPosts,
    ...props.posts.filter(({ id }) => !savedIds.includes(id)),
  ];
});

const toggle = (id, isChosen) => {
  chosenIds.value = isChosen
    ? [...chosenIds.value, id]
    : chosenIds.value.filter(item => item !== id);
};
</script>

<template>
  <div class="flex flex-col gap-2">
    <p class="mb-0 text-sm text-n-slate-11" role="status">
      {{
        t(
          'INSTAGRAM_COMMENTS.AUTOMATIONS.POSTS_CHOSEN',
          { count: chosenIds.length },
          chosenIds.length
        )
      }}
    </p>
    <SyncNotice
      v-if="failure"
      :failure="failure"
      :inbox-id="inboxId"
      @retry="emit('sync')"
    />
    <ul
      class="flex flex-col p-1 m-0 overflow-y-auto list-none border rounded-xl max-h-80 border-n-weak"
    >
      <li v-for="post in list" :key="post.id">
        <label
          class="flex items-center gap-3 p-2 rounded-lg cursor-pointer hover:bg-n-alpha-1"
          data-testid="pick-post"
        >
          <Checkbox
            :model-value="chosenIds.includes(post.id)"
            class="shrink-0"
            @update:model-value="toggle(post.id, $event)"
          />
          <AdPicture
            :src="post.thumbnail_url || ''"
            class="rounded-lg shrink-0 size-10"
          />
          <span class="flex flex-col flex-1 min-w-0">
            <span class="text-sm break-words text-n-slate-12 line-clamp-2">
              {{ post.caption || t('INSTAGRAM_COMMENTS.POSTS.NO_CAPTION') }}
            </span>
            <LastActivity
              v-if="post.posted_at"
              :time="post.posted_at"
              class="text-xs text-n-slate-11"
            />
          </span>
        </label>
      </li>
      <li
        v-if="isLoading && !hasMore"
        role="status"
        class="p-3 text-xs text-center text-n-slate-11"
      >
        {{ t('INSTAGRAM_COMMENTS.SYNCING') }}
      </li>
      <li
        v-else-if="!list.length && !failure"
        class="p-3 text-sm text-center text-n-slate-11"
      >
        {{ t('INSTAGRAM_COMMENTS.POSTS.EMPTY') }}
      </li>
      <li v-if="hasMore" class="flex justify-center p-2">
        <Button
          type="button"
          size="sm"
          variant="faded"
          color="slate"
          :label="t('INSTAGRAM_COMMENTS.LOAD_MORE')"
          :is-loading="isLoading"
          :disabled="isLoading"
          @click="emit('loadMore')"
        />
      </li>
    </ul>
  </div>
</template>
