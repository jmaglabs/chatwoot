<script setup>
// The posts of the period with the most likes and comments: picture, start of
// the caption, the numbers and the way to their comments here or to the post
// on the network.
import { computed } from 'vue';
import { RouterLink } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useRouteAccess } from 'dashboard/composables/useRouteAccess';
import AdPicture from '../../crm/ads/AdPicture.vue';
import { formatCount, safeLink } from '../../crm/ads/helpers';
import { formatReportDate } from '../../settings/reports/helpers/reportDates';
import NetworkName from '../components/NetworkName.vue';
import { excerpt } from './overview';
import OverviewCard from './OverviewCard.vue';

const props = defineProps({
  posts: { type: Array, required: true }, // `posts.top` of the API
});

const { t, locale } = useI18n();
const { wayTo } = useRouteAccess();

const counted = (key, count) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(key, { count: formatCount(count, locale.value) }, count);
const known = value => value !== null && value !== undefined;

const rows = computed(() =>
  props.posts.map(post => ({
    id: post.id,
    picture: post.thumbnail_url || '',
    text:
      excerpt(post.caption, 110) || t('SOCIAL_OVERVIEW.SOCIAL.TOP.NO_CAPTION'),
    network: post.network,
    date: post.posted_at
      ? formatReportDate(new Date(post.posted_at * 1000), locale.value)
      : '',
    // Not every network tells the likes.
    numbers: [
      known(post.like_count) &&
        counted('SOCIAL_MEDIA.POSTS.LIKES', post.like_count),
      counted('SOCIAL_MEDIA.POSTS.COMMENTS', post.comments_count || 0),
    ].filter(Boolean),
    to: wayTo('instagram_comments', { inbox: post.inbox_id, post: post.id }),
    link: safeLink(post.permalink),
    linkLabel: t('SOCIAL_MEDIA.POSTS.OPEN_ON', {
      // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      network: t(`SOCIAL_MEDIA.NETWORKS.${post.network.toUpperCase()}`),
    }),
  }))
);
</script>

<template>
  <OverviewCard :title="t('SOCIAL_OVERVIEW.SOCIAL.TOP.TITLE')">
    <ul class="flex flex-col p-0 m-0 list-none divide-y divide-n-weak">
      <li
        v-for="row in rows"
        :key="row.id"
        class="flex items-start min-w-0 gap-3 py-3 first:pt-0 last:pb-0"
        data-top-post
      >
        <AdPicture
          :src="row.picture"
          class="flex-shrink-0 rounded-lg size-14"
        />
        <div class="flex flex-col flex-1 min-w-0 gap-1">
          <p class="m-0 text-sm break-words text-n-slate-12">{{ row.text }}</p>
          <p
            class="flex flex-wrap items-center m-0 text-xs gap-x-3 gap-y-1 text-n-slate-11"
          >
            <NetworkName :network="row.network" />
            <span v-if="row.date">{{ row.date }}</span>
            <span
              v-for="number in row.numbers"
              :key="number"
              class="font-medium text-n-slate-12"
            >
              {{ number }}
            </span>
          </p>
          <p
            v-if="row.to || row.link"
            class="flex flex-wrap items-center m-0 text-xs gap-x-4 gap-y-1"
          >
            <RouterLink
              v-if="row.to"
              :to="row.to"
              class="font-medium text-n-brand hover:underline"
              data-top-post-comments
            >
              {{ t('SOCIAL_OVERVIEW.SOCIAL.TOP.OPEN') }}
            </RouterLink>
            <a
              v-if="row.link"
              :href="row.link"
              target="_blank"
              rel="noopener noreferrer"
              class="inline-flex items-center gap-1 font-medium text-n-brand hover:underline"
              data-top-post-link
            >
              {{ row.linkLabel }}
              <span class="flex-shrink-0 i-lucide-external-link size-3" />
            </a>
          </p>
        </div>
      </li>
    </ul>
  </OverviewCard>
</template>
