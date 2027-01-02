<script setup>
// The posts of the connected profiles and the comments they got in the
// period: the numbers, the days, when people comment, who answered and the
// posts that drew the most.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouteAccess } from 'dashboard/composables/useRouteAccess';
import { formatCount } from '../../crm/ads/helpers';
import { formatReportDuration } from '../../settings/reports/helpers/reportDurations';
import { formatReportPercent } from '../../settings/reports/helpers/reportNumbers';
import { COLORS, hoursGrid, ratePair, tileOf, timeChart } from './overview';
import OverviewBarList from './OverviewBarList.vue';
import OverviewBlock from './OverviewBlock.vue';
import OverviewCard from './OverviewCard.vue';
import OverviewChart from './OverviewChart.vue';
import OverviewHeatmap from './OverviewHeatmap.vue';
import OverviewStats from './OverviewStats.vue';
import OverviewTopPosts from './OverviewTopPosts.vue';

const props = defineProps({
  // Blocks of the API, each one null for who may not see it.
  comments: { type: Object, default: null },
  posts: { type: Object, default: null },
  days: { type: Number, required: true },
  timeZone: { type: String, required: true }, // the one of the account
});

const { t, locale } = useI18n();
const { wayTo } = useRouteAccess();

const NETWORKS = ['instagram', 'facebook'];
// Fewer comments than this say little about the hours.
const ENOUGH_FOR_HOURS = 20;

const count = value => formatCount(value, locale.value);
const rate = value => formatReportPercent(value, locale.value);
const duration = value => formatReportDuration(value, t);
const networkName = network =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`SOCIAL_MEDIA.NETWORKS.${network.toUpperCase()}`);

// "Instagram: 12 · Facebook: 3", only when there are two networks to tell.
const byNetwork = totals => {
  const networks = NETWORKS.filter(network => network in (totals || {}));
  if (networks.length < 2) return [];
  return [
    networks
      .map(network =>
        t('SOCIAL_OVERVIEW.PART', {
          name: networkName(network),
          count: count(totals[network]),
        })
      )
      .join(' · '),
  ];
};

// The posts of the period by network, from the days.
const postTotals = computed(() => {
  const totals = {};
  (props.posts?.daily || []).forEach(day =>
    NETWORKS.forEach(network => {
      if (network in day)
        totals[network] = (totals[network] || 0) + day[network];
    })
  );
  return totals;
});

const postTiles = computed(() => {
  const { posts } = props;
  if (!posts) return [];
  const likes = posts.likes.value;
  const comments = posts.comments.value;
  return [
    {
      ...tileOf(
        'PUBLISHED',
        t('SOCIAL_OVERVIEW.SOCIAL.STATS.PUBLISHED'),
        posts.published,
        count
      ),
      hints: byNetwork(postTotals.value),
    },
    {
      // An older post had more days to be liked: the move takes no side.
      ...tileOf(
        'ENGAGEMENT',
        t('SOCIAL_OVERVIEW.SOCIAL.STATS.ENGAGEMENT'),
        {
          value: likes + comments,
          previous: posts.likes.previous + posts.comments.previous,
        },
        count,
        { neutral: true }
      ),
      hints: [
        t('SOCIAL_OVERVIEW.SOCIAL.STATS.ENGAGEMENT_HINT', {
          likes: t('SOCIAL_MEDIA.POSTS.LIKES', { count: count(likes) }, likes),
          comments: t(
            'SOCIAL_MEDIA.POSTS.COMMENTS',
            { count: count(comments) },
            comments
          ),
        }),
        posts.likes_known < posts.published.value &&
          t('SOCIAL_OVERVIEW.SOCIAL.STATS.LIKES_PARTIAL', {
            known: count(posts.likes_known),
            total: count(posts.published.value),
          }),
      ].filter(Boolean),
    },
  ];
});

const commentTiles = computed(() => {
  const { comments } = props;
  if (!comments) return [];
  const { received, answered, response_seconds: seconds } = comments;
  const hasTime = seconds.value !== null && seconds.value !== undefined;
  return [
    {
      ...tileOf(
        'RECEIVED',
        t('SOCIAL_OVERVIEW.SOCIAL.STATS.RECEIVED'),
        received,
        count
      ),
      hints: byNetwork(comments.by_network),
    },
    {
      ...tileOf(
        'ANSWERED',
        t('SOCIAL_OVERVIEW.SOCIAL.STATS.ANSWERED'),
        ratePair(answered, received),
        rate,
        { percent: false }
      ),
      hints: received.value
        ? [
            t('SOCIAL_OVERVIEW.SOCIAL.STATS.ANSWERED_HINT', {
              answered: count(answered.value),
              received: count(received.value),
            }),
          ]
        : [],
    },
    {
      ...tileOf(
        'RESPONSE_TIME',
        t('SOCIAL_OVERVIEW.SOCIAL.STATS.RESPONSE_TIME'),
        seconds,
        duration,
        { lowerIsBetter: true }
      ),
      hints: hasTime
        ? [t('SOCIAL_OVERVIEW.SOCIAL.STATS.RESPONSE_TIME_HINT')]
        : [],
    },
  ];
});

const tiles = computed(() => [...postTiles.value, ...commentTiles.value]);

// Nothing now and nothing before: one line says it, in place of zeros.
const isQuiet = computed(() =>
  [props.posts?.published, props.comments?.received]
    .filter(Boolean)
    .every(pair => !pair.value && !pair.previous)
);

const peakOf = chart => ({
  when: chart.peak.label,
  value: count(chart.peak.value),
});

const commentsChart = computed(() => {
  if (!props.comments) return null;
  const chart = timeChart(
    props.comments.daily,
    [
      {
        id: 'answered',
        label: t('SOCIAL_OVERVIEW.SOCIAL.COMMENTS_CHART.ANSWERED'),
        color: COLORS.answered,
        value: day => day.answered,
      },
      {
        id: 'unanswered',
        label: t('SOCIAL_OVERVIEW.SOCIAL.COMMENTS_CHART.UNANSWERED'),
        color: COLORS.unanswered,
        value: day => day.received - day.answered,
      },
    ],
    locale.value
  );
  return (
    chart && {
      chart,
      title: chart.weekly
        ? t('SOCIAL_OVERVIEW.SOCIAL.COMMENTS_CHART.WEEK')
        : t('SOCIAL_OVERVIEW.SOCIAL.COMMENTS_CHART.DAY'),
      note: t('SOCIAL_OVERVIEW.SOCIAL.COMMENTS_CHART.PEAK', peakOf(chart)),
    }
  );
});

const postsChart = computed(() => {
  if (!props.posts) return null;
  const chart = timeChart(
    props.posts.daily,
    NETWORKS.filter(network => network in postTotals.value).map(network => ({
      id: network,
      label: networkName(network),
      color: COLORS[network],
      value: day => day[network],
    })),
    locale.value
  );
  return (
    chart && {
      chart,
      title: chart.weekly
        ? t('SOCIAL_OVERVIEW.SOCIAL.POSTS_CHART.WEEK')
        : t('SOCIAL_OVERVIEW.SOCIAL.POSTS_CHART.DAY'),
      note: t('SOCIAL_OVERVIEW.SOCIAL.POSTS_CHART.PEAK', peakOf(chart)),
    }
  );
});

const showHours = computed(
  () => hoursGrid(props.comments?.hours).total >= ENOUGH_FOR_HOURS
);

// Only worth a card when something other than the team answered.
const answeredBy = computed(() => {
  const by = props.comments?.answered_by;
  if (!by || !(by.automation + by.ai)) return null;
  return [
    ['team', t('SOCIAL_OVERVIEW.SOCIAL.ANSWERED_BY.TEAM')],
    ['automation', t('SOCIAL_OVERVIEW.SOCIAL.ANSWERED_BY.AUTOMATION')],
    ['ai', t('SOCIAL_OVERVIEW.SOCIAL.ANSWERED_BY.AI')],
  ].map(([key, label]) => ({
    key,
    label,
    value: by[key],
    text: count(by[key]),
  }));
});

const hasCards = computed(() =>
  Boolean(
    commentsChart.value ||
      postsChart.value ||
      showHours.value ||
      answeredBy.value
  )
);

const topPosts = computed(() => props.posts?.top || []);
</script>

<template>
  <OverviewBlock
    :title="t('SOCIAL_OVERVIEW.SOCIAL.TITLE')"
    icon="i-lucide-message-circle-heart"
    :hint="t('SOCIAL_OVERVIEW.SOCIAL.HINT')"
    :to="comments ? wayTo('instagram_comments') : null"
    :link-label="t('SOCIAL_OVERVIEW.SOCIAL.OPEN')"
    data-overview-block="social"
  >
    <p
      v-if="isQuiet"
      class="m-0 text-sm break-words text-n-slate-11"
      data-overview-empty
    >
      {{ t('SOCIAL_OVERVIEW.SOCIAL.EMPTY') }}
    </p>
    <template v-else>
      <OverviewStats :items="tiles" :days="days" />
      <!-- A card left alone on its row takes the whole row. -->
      <div
        v-if="hasCards"
        class="grid min-w-0 gap-3 lg:grid-cols-2 lg:[&>*:last-child:nth-child(odd)]:col-span-2"
      >
        <OverviewChart
          v-if="commentsChart"
          :title="commentsChart.title"
          :note="commentsChart.note"
          :chart="commentsChart.chart"
          stacked
          data-overview-chart="comments"
        />
        <OverviewChart
          v-if="postsChart"
          :title="postsChart.title"
          :note="postsChart.note"
          :chart="postsChart.chart"
          stacked
          data-overview-chart="posts"
        />
        <OverviewHeatmap v-if="showHours" :hours="comments.hours" />
        <OverviewCard
          v-if="answeredBy"
          :title="t('SOCIAL_OVERVIEW.SOCIAL.ANSWERED_BY.TITLE')"
          :note="t('SOCIAL_OVERVIEW.SOCIAL.ANSWERED_BY.HINT')"
          data-overview-answered-by
        >
          <OverviewBarList :items="answeredBy" tone="teal" />
        </OverviewCard>
      </div>
      <OverviewTopPosts
        v-if="topPosts.length"
        :posts="topPosts"
        :time-zone="timeZone"
      />
    </template>
  </OverviewBlock>
</template>
