<script setup>
// What waits for the person right now (`needsYouOf` of overview.js), each
// amount opening its page on the list that holds it. Someone who may not open
// the page reads the amount without a link.
import { computed } from 'vue';
import { RouterLink } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useRouteAccess } from 'dashboard/composables/useRouteAccess';
import { formatCount } from '../../crm/ads/helpers';
import { NETWORK_ICONS } from '../networks';
import { usePostWays } from './usePostWays';

const props = defineProps({
  items: { type: Array, required: true },
  // { inbox id => { name, network } }, for the comments of two or more
  // profiles: the network tells apart two profiles of the same name.
  profiles: { type: Object, default: () => ({}) },
});
const emit = defineEmits(['showConnections']);

const { t, locale } = useI18n();
const { wayTo } = useRouteAccess();
const { postsOf } = usePostWays();

const ICONS = {
  FAILED_POSTS: 'i-lucide-circle-alert',
  FAILED_STORIES: 'i-lucide-circle-alert',
  RECONNECT: 'i-lucide-unplug',
  COMMENTS_AWAITING: 'i-lucide-message-circle',
  COMMENTS_FOR_TEAM: 'i-lucide-message-circle-warning',
  COMMENTS_TO_APPROVE: 'i-lucide-sparkles',
  REVIEWS_AWAITING: 'i-lucide-star',
  REVIEWS_SUGGESTED: 'i-lucide-sparkles',
};
const TONES = {
  danger: 'bg-n-ruby-3 text-n-ruby-11',
  warning: 'bg-n-amber-3 text-n-amber-11',
};
const ALL_POSTS = 'all';

const amount = value => formatCount(value, locale.value);
const partText = (name, count) =>
  t('SOCIAL_OVERVIEW.PART', { name, count: amount(count) });

const commentsOf = (inboxId, filter) =>
  wayTo('instagram_comments', { inbox: inboxId, post: ALL_POSTS, filter });
const reviewsOf = query => wayTo('google_business_reviews', query);

// The comments open on the profile with the most of them.
const wayOf = item => {
  if (item.page === 'posts') return postsOf('failed');
  if (item.page === 'stories')
    return wayTo('social_stories', { view: 'failed' });
  if (item.page === 'comments')
    return item.parts.length ? commentsOf(item.parts[0].id, item.filter) : null;
  if (item.page === 'reviews') return reviewsOf({ status: item.status });
  return null;
};

// Under an amount: the comments of each profile, when two or more have some,
// and the reviews with few stars, which ask for an answer first.
const partsOf = item => {
  if (item.page === 'comments' && item.parts.length > 1) {
    return item.parts.map(part => ({
      key: part.id,
      icon: NETWORK_ICONS[props.profiles[part.id]?.network],
      text: partText(props.profiles[part.id]?.name || part.id, part.count),
      to: commentsOf(part.id, item.filter),
    }));
  }
  if (item.negative) {
    return [
      {
        key: 'negative',
        text: partText(
          t('GOOGLE_BUSINESS.REVIEWS.FILTERS.NEGATIVE'),
          item.negative
        ),
        to: reviewsOf({ rating: 'negative', status: item.status }),
      },
    ];
  }
  return [];
};

// The connections are further down this page; the rest is another page.
const elementOf = (item, to) => {
  if (item.page === 'connections') {
    return {
      is: 'button',
      opens: true,
      attributes: { type: 'button', onClick: () => emit('showConnections') },
    };
  }
  if (to) return { is: RouterLink, opens: true, attributes: { to } };
  return { is: 'div', opens: false, attributes: {} };
};

const rows = computed(() =>
  props.items.map(item => ({
    key: item.key,
    icon: ICONS[item.key],
    tone: TONES[item.tone],
    amount: amount(item.count),
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`SOCIAL_OVERVIEW.NOW.ITEMS.${item.key}`, item.count),
    element: elementOf(item, wayOf(item)),
    parts: partsOf(item),
  }))
);
</script>

<template>
  <p
    v-if="!rows.length"
    class="flex items-center gap-2 p-3 m-0 text-sm rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container text-n-slate-12"
    data-now-clear
  >
    <span class="flex-shrink-0 i-lucide-circle-check size-4 text-n-teal-11" />
    <span class="min-w-0 break-words">
      {{ t('SOCIAL_OVERVIEW.NOW.CLEAR') }}
    </span>
  </p>
  <ul v-else class="grid gap-3 p-0 m-0 list-none sm:grid-cols-2 lg:grid-cols-3">
    <li
      v-for="row in rows"
      :key="row.key"
      class="flex flex-col min-w-0 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
      :data-now="row.key"
    >
      <component
        :is="row.element.is"
        v-bind="row.element.attributes"
        class="flex items-center flex-1 w-full min-w-0 gap-3 p-3 text-start rounded-xl"
        :class="{
          'hover:bg-n-alpha-1 focus-visible:outline focus-visible:outline-1 focus-visible:-outline-offset-1 focus-visible:outline-n-brand':
            row.element.opens,
        }"
      >
        <span
          class="flex items-center justify-center flex-shrink-0 rounded-lg size-9"
          :class="row.tone"
        >
          <span class="size-4" :class="row.icon" />
        </span>
        <span class="flex flex-col flex-1 min-w-0">
          <span class="text-xl font-semibold tabular-nums text-n-slate-12">
            {{ row.amount }}
          </span>
          <span class="text-sm break-words text-n-slate-11">
            {{ row.label }}
          </span>
        </span>
        <span
          v-if="row.element.opens"
          class="flex-shrink-0 i-lucide-chevron-right size-4 text-n-slate-10 rtl:rotate-180"
        />
      </component>
      <ul
        v-if="row.parts.length"
        class="flex flex-wrap gap-1.5 px-3 pt-0 pb-3 m-0 list-none"
      >
        <li v-for="part in row.parts" :key="part.key" class="min-w-0">
          <component
            :is="part.to ? RouterLink : 'span'"
            :to="part.to || undefined"
            class="inline-flex items-center max-w-full gap-1 px-2 py-0.5 text-xs rounded-md bg-n-alpha-2 text-n-slate-11"
            :class="{ 'hover:text-n-slate-12': part.to }"
            :data-now-part="part.key"
          >
            <span
              v-if="part.icon"
              class="flex-shrink-0 size-3.5"
              :class="part.icon"
            />
            <span class="min-w-0 break-words">{{ part.text }}</span>
          </component>
        </li>
      </ul>
    </li>
  </ul>
</template>
