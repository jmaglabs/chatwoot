<script setup>
// The reviews of the Google Business profiles: the rating Google shows, the
// reviews of the period, how they were answered and the newest ones.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouteAccess } from 'dashboard/composables/useRouteAccess';
import { formatCount } from '../../crm/ads/helpers';
import { toIntlLocale } from '../../settings/reports/helpers/reportDates';
import { formatReportDuration } from '../../settings/reports/helpers/reportDurations';
import { formatReportPercent } from '../../settings/reports/helpers/reportNumbers';
import { NOTHING, ratePair, tileOf } from './overview';
import OverviewBarList from './OverviewBarList.vue';
import OverviewBlock from './OverviewBlock.vue';
import OverviewCard from './OverviewCard.vue';
import OverviewReviews from './OverviewReviews.vue';
import OverviewStats from './OverviewStats.vue';

const props = defineProps({
  reviews: { type: Object, required: true }, // the block of the API
  days: { type: Number, required: true },
  timeZone: { type: String, required: true }, // the one of the account
  // More than one profile connected: each review tells which one it is about.
  showProfile: { type: Boolean, default: false },
});

const { t, locale } = useI18n();
const { wayTo } = useRouteAccess();

const STARS = [5, 4, 3, 2, 1];

const given = value => value !== null && value !== undefined;
const count = value => formatCount(value, locale.value);
const rate = value => formatReportPercent(value, locale.value);
const duration = value => formatReportDuration(value, t);
// 4.6 -> "4,6": always one decimal, as the networks show a rating.
const stars = value =>
  new Intl.NumberFormat(toIntlLocale(locale.value), {
    minimumFractionDigits: 1,
    maximumFractionDigits: 1,
  }).format(value);

// No review at all, now or before: one line says it, in place of dashes.
const isQuiet = computed(() => {
  const { reviews } = props;
  return !reviews.total && !reviews.new.value && !reviews.new.previous;
});

const tiles = computed(() => {
  const { reviews } = props;
  return [
    {
      key: 'RATING',
      label: t('SOCIAL_OVERVIEW.GOOGLE.STATS.RATING'),
      value: given(reviews.rating) ? stars(reviews.rating) : NOTHING,
      hints: reviews.total
        ? [
            t(
              'SOCIAL_OVERVIEW.GOOGLE.STATS.RATING_HINT',
              { count: count(reviews.total) },
              reviews.total
            ),
          ]
        : [],
    },
    // More reviews can be good or bad news: the average tells which.
    tileOf('NEW', t('SOCIAL_OVERVIEW.GOOGLE.STATS.NEW'), reviews.new, count, {
      neutral: true,
    }),
    tileOf(
      'AVERAGE',
      t('SOCIAL_OVERVIEW.GOOGLE.STATS.AVERAGE'),
      reviews.average,
      stars,
      { percent: false }
    ),
    {
      ...tileOf(
        'REPLIED',
        t('SOCIAL_OVERVIEW.GOOGLE.STATS.REPLIED'),
        ratePair(reviews.replied, reviews.new),
        rate,
        { percent: false }
      ),
      hints: reviews.new.value
        ? [
            t('SOCIAL_OVERVIEW.GOOGLE.STATS.REPLIED_HINT', {
              replied: count(reviews.replied.value),
              total: count(reviews.new.value),
            }),
          ]
        : [],
    },
    {
      ...tileOf(
        'RESPONSE_TIME',
        t('SOCIAL_OVERVIEW.GOOGLE.STATS.RESPONSE_TIME'),
        reviews.response_seconds,
        duration,
        { lowerIsBetter: true }
      ),
      hints: given(reviews.response_seconds.value)
        ? [t('SOCIAL_OVERVIEW.GOOGLE.STATS.RESPONSE_TIME_HINT')]
        : [],
    },
  ];
});

const byRating = computed(() =>
  STARS.map(rating => {
    const reviews = props.reviews.by_rating?.[rating] || 0;
    return {
      key: String(rating),
      label: t(
        'GOOGLE_BUSINESS.REVIEWS.FILTERS.RATING',
        { count: rating },
        rating
      ),
      value: reviews,
      text: count(reviews),
    };
  })
);

const latest = computed(() => props.reviews.latest || []);
</script>

<template>
  <OverviewBlock
    :title="t('SOCIAL_OVERVIEW.GOOGLE.TITLE')"
    icon="i-ri-google-fill"
    :to="wayTo('google_business_reviews')"
    :link-label="t('SOCIAL_OVERVIEW.GOOGLE.OPEN')"
    data-overview-block="google"
  >
    <p
      v-if="isQuiet"
      class="m-0 text-sm break-words text-n-slate-11"
      data-overview-empty
    >
      {{ t('SOCIAL_OVERVIEW.GOOGLE.EMPTY') }}
    </p>
    <template v-else>
      <OverviewStats :items="tiles" :days="days" />
      <!-- A card left alone on its row takes the whole row. -->
      <div
        class="grid min-w-0 gap-3 lg:grid-cols-2 lg:[&>*:last-child:nth-child(odd)]:col-span-2"
      >
        <OverviewCard
          :title="t('SOCIAL_OVERVIEW.GOOGLE.BY_RATING.TITLE')"
          data-overview-by-rating
        >
          <OverviewBarList
            v-if="reviews.new.value"
            :items="byRating"
            tone="amber"
          />
          <p v-else class="m-0 text-sm break-words text-n-slate-11">
            {{ t('SOCIAL_OVERVIEW.GOOGLE.BY_RATING.EMPTY') }}
          </p>
        </OverviewCard>
        <OverviewReviews
          v-if="latest.length"
          :reviews="latest"
          :time-zone="timeZone"
          :show-profile="showProfile"
        />
      </div>
    </template>
  </OverviewBlock>
</template>
