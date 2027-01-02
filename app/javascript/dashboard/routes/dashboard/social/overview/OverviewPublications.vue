<script setup>
// What went out through the system itself ("Publicações" and "Stories") and
// what it keeps: the automatic stories, the drafts and the library. Only what
// exists: a number that would be zero is left out.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouteAccess } from 'dashboard/composables/useRouteAccess';
import { formatCount } from '../../crm/ads/helpers';
import { tileOf } from './overview';
import OverviewBlock from './OverviewBlock.vue';
import OverviewStats from './OverviewStats.vue';

const props = defineProps({
  publications: { type: Object, required: true }, // the block of the API
  days: { type: Number, required: true },
});

const { t, locale } = useI18n();
const { wayTo } = useRouteAccess();

const count = value => formatCount(value, locale.value);

const made = computed(() => props.publications.made);
// Something went out from here, in the period or in the days before it.
const wentOut = computed(() =>
  [made.value.posts, made.value.stories].some(
    pair => pair.value || pair.previous
  )
);

const tiles = computed(() => {
  const { waiting, story_rules: rules, files } = props.publications;
  const drafts = waiting.posts.drafts + waiting.stories.drafts;
  return [
    wentOut.value &&
      tileOf(
        'POSTS',
        t('SOCIAL_OVERVIEW.MADE.STATS.POSTS'),
        made.value.posts,
        count
      ),
    wentOut.value &&
      tileOf(
        'STORIES',
        t('SOCIAL_OVERVIEW.MADE.STATS.STORIES'),
        made.value.stories,
        count
      ),
    rules.total > 0 && {
      key: 'STORY_RULES',
      label: t('SOCIAL_OVERVIEW.MADE.STATS.STORY_RULES'),
      value: t('SOCIAL_OVERVIEW.MADE.STATS.STORY_RULES_VALUE', {
        active: count(rules.active),
        total: count(rules.total),
      }),
    },
    drafts > 0 && {
      key: 'DRAFTS',
      label: t('SOCIAL_OVERVIEW.MADE.STATS.DRAFTS'),
      value: count(drafts),
    },
    files > 0 && {
      key: 'FILES',
      label: t('SOCIAL_OVERVIEW.MADE.STATS.FILES'),
      value: count(files),
    },
  ].filter(Boolean);
});
</script>

<template>
  <OverviewBlock
    :title="t('SOCIAL_OVERVIEW.MADE.TITLE')"
    icon="i-lucide-calendar-days"
    :hint="t('SOCIAL_OVERVIEW.MADE.HINT')"
    :to="wayTo('social_posts')"
    :link-label="t('SOCIAL_OVERVIEW.MADE.OPEN')"
    data-overview-block="made"
  >
    <p
      v-if="!wentOut"
      class="m-0 text-sm break-words text-n-slate-11"
      data-overview-empty
    >
      {{ t('SOCIAL_OVERVIEW.MADE.EMPTY') }}
    </p>
    <OverviewStats v-if="tiles.length" :items="tiles" :days="days" />
  </OverviewBlock>
</template>
