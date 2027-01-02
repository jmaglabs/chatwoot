<script setup>
// The next posts and stories to go out, for who manages the networks: each
// one that still waits opens its editor, and the lists of the scheduled ones
// are one tap away.
import { computed } from 'vue';
import { RouterLink } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useLocale } from 'shared/composables/useLocale';
import { useRouteAccess } from 'dashboard/composables/useRouteAccess';
import NetworkName from '../components/NetworkName.vue';
import { formatTime } from '../calendar';
import { excerpt } from './overview';
import { usePostWays } from './usePostWays';

const props = defineProps({
  publications: { type: Object, required: true }, // the block of the API
  timeZone: { type: String, required: true },
});

const { t } = useI18n();
const { resolvedLocale } = useLocale();
const { wayTo } = useRouteAccess();
const { postsOf, editorOf } = usePostWays();

const SCHEDULED = 'scheduled';
const ICONS = {
  post: 'i-lucide-calendar-days',
  story: 'i-lucide-circle-dashed',
};

// What is going out right now has no time left to show.
const timeOf = item =>
  item.status === SCHEDULED && item.scheduled_at
    ? formatTime(item.scheduled_at, resolvedLocale.value, props.timeZone)
    : t('SOCIAL_OVERVIEW.NOW.UPCOMING.NOW');

const rows = computed(() =>
  props.publications.next.map(item => {
    const isStory = item.kind === 'story';
    const text = excerpt(item.caption, 100);
    return {
      id: item.id,
      icon: isStory ? ICONS.story : ICONS.post,
      kind: isStory
        ? t('SOCIAL_OVERVIEW.NOW.UPCOMING.STORY')
        : t('SOCIAL_OVERVIEW.NOW.UPCOMING.POST'),
      time: timeOf(item),
      // A story has no caption to miss.
      text:
        text || (isStory ? '' : t('SOCIAL_OVERVIEW.NOW.UPCOMING.NO_CAPTION')),
      networks: item.networks || [],
      // What is already going out can no longer be changed.
      to: item.status === SCHEDULED ? editorOf(item) : null,
    };
  })
);

const links = computed(() => {
  const { posts, stories } = props.publications.waiting;
  return [
    {
      key: 'posts',
      count: posts.scheduled,
      to: postsOf(SCHEDULED),
      label: t('SOCIAL_OVERVIEW.NOW.UPCOMING.POSTS', {
        count: posts.scheduled,
      }),
    },
    {
      key: 'stories',
      count: stories.scheduled,
      to: wayTo('social_stories', { view: SCHEDULED }),
      label: t('SOCIAL_OVERVIEW.NOW.UPCOMING.STORIES', {
        count: stories.scheduled,
      }),
    },
  ].filter(link => link.count > 0 && link.to);
});
</script>

<template>
  <section class="flex flex-col min-w-0 gap-2" data-upcoming>
    <h3 class="m-0 text-sm font-medium break-words text-n-slate-12">
      {{ t('SOCIAL_OVERVIEW.NOW.UPCOMING.TITLE') }}
    </h3>
    <ul
      class="flex flex-col p-0 m-0 list-none divide-y rounded-xl divide-n-weak bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
    >
      <li v-for="row in rows" :key="row.id" class="flex min-w-0">
        <component
          :is="row.to ? RouterLink : 'div'"
          :to="row.to || undefined"
          class="flex items-start flex-1 min-w-0 gap-3 p-3 rounded-xl"
          :class="{
            'hover:bg-n-alpha-1 focus-visible:outline focus-visible:outline-1 focus-visible:-outline-offset-1 focus-visible:outline-n-brand':
              row.to,
          }"
          data-upcoming-item
        >
          <span
            class="flex-shrink-0 mt-0.5 size-4 text-n-slate-11"
            :class="row.icon"
          />
          <span class="flex flex-col flex-1 min-w-0 gap-1">
            <span class="text-sm font-medium break-words text-n-slate-12">
              {{ row.time }}
            </span>
            <span
              class="flex flex-wrap items-center text-xs gap-x-3 gap-y-1 text-n-slate-11"
            >
              <span>{{ row.kind }}</span>
              <NetworkName
                v-for="network in row.networks"
                :key="network"
                :network="network"
              />
            </span>
            <span v-if="row.text" class="text-sm break-words text-n-slate-11">
              {{ row.text }}
            </span>
          </span>
        </component>
      </li>
    </ul>
    <p
      v-if="links.length"
      class="flex flex-wrap m-0 text-sm gap-x-4 gap-y-1"
      data-upcoming-links
    >
      <RouterLink
        v-for="link in links"
        :key="link.key"
        :to="link.to"
        class="font-medium text-n-brand hover:underline"
      >
        {{ link.label }}
      </RouterLink>
    </p>
  </section>
</template>
