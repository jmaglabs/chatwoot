<script setup>
import { useI18n } from 'vue-i18n';

import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import AdPicture from '../../crm/ads/AdPicture.vue';
import NetworkName from './NetworkName.vue';

defineProps({
  posts: { type: Array, required: true },
});
const emit = defineEmits(['open']);

const { t } = useI18n();
</script>

<template>
  <ul class="flex flex-col p-0 m-0 list-none divide-y divide-n-weak">
    <li v-for="post in posts" :key="post.id" class="py-1">
      <button
        type="button"
        class="flex items-center w-full gap-3 p-2 rounded-xl text-start hover:bg-n-alpha-1"
        data-testid="social-post"
        @click="emit('open', post)"
      >
        <AdPicture
          :src="post.thumbnail_url || ''"
          class="rounded-lg shrink-0 size-16"
        />
        <span class="flex flex-col flex-1 min-w-0 gap-1">
          <span class="text-sm break-words text-n-slate-12 line-clamp-2">
            {{ post.caption || t('SOCIAL_MEDIA.POSTS.NO_CAPTION') }}
          </span>
          <span class="flex flex-wrap text-xs gap-x-3 gap-y-1 text-n-slate-11">
            <NetworkName :network="post.network" />
            <LastActivity :time="post.posted_at" />
            <span v-if="post.comments_count">
              {{
                t(
                  'SOCIAL_MEDIA.POSTS.COMMENTS',
                  { count: post.comments_count },
                  post.comments_count
                )
              }}
            </span>
          </span>
        </span>
      </button>
    </li>
  </ul>
</template>
