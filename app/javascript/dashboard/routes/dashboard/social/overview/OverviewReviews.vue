<script setup>
// The newest reviews of Google: the stars, who wrote, what was written and
// whether it has an answer, with the way to answer the ones that wait.
import { computed } from 'vue';
import { RouterLink } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useRouteAccess } from 'dashboard/composables/useRouteAccess';
import StarRating from '../../googleBusiness/components/StarRating.vue';
import { dateIn } from './overview';
import OverviewCard from './OverviewCard.vue';

const props = defineProps({
  reviews: { type: Array, required: true }, // `reviews.latest` of the API
  timeZone: { type: String, required: true }, // the one of the account
  // With more than one profile, each review tells which one it is about.
  showProfile: { type: Boolean, default: false },
});

const { t, locale } = useI18n();
const { wayTo } = useRouteAccess();

const rows = computed(() =>
  props.reviews.map(review => ({
    id: review.id,
    rating: review.rating,
    facts: [
      review.reviewer_name || t('SOCIAL_OVERVIEW.GOOGLE.LATEST.ANONYMOUS'),
      props.showProfile && review.profile,
      dateIn(review.reviewed_at, props.timeZone, locale.value),
    ].filter(Boolean),
    comment: review.comment,
    replied: review.replied,
    to: review.replied
      ? null
      : wayTo('google_business_reviews', {
          profile: review.profile_id,
          status: 'awaiting',
        }),
  }))
);
</script>

<template>
  <OverviewCard :title="t('SOCIAL_OVERVIEW.GOOGLE.LATEST.TITLE')">
    <ul class="flex flex-col p-0 m-0 list-none divide-y divide-n-weak">
      <li
        v-for="row in rows"
        :key="row.id"
        class="flex flex-col min-w-0 gap-1 py-3 first:pt-0 last:pb-0"
        data-latest-review
      >
        <div
          class="flex flex-wrap items-center justify-between min-w-0 gap-x-3 gap-y-1"
        >
          <!-- Google keeps some reviews without the stars. -->
          <StarRating v-if="row.rating" :rating="row.rating" />
          <span
            v-if="row.replied"
            class="inline-flex items-center gap-1 text-xs font-medium text-n-teal-11"
          >
            <span class="flex-shrink-0 i-lucide-circle-check size-3.5" />
            {{ t('SOCIAL_OVERVIEW.GOOGLE.LATEST.REPLIED') }}
          </span>
          <span
            v-else
            class="inline-flex items-center gap-1 px-2 py-0.5 text-xs font-medium rounded-md bg-n-amber-3 text-n-amber-11"
          >
            <span class="flex-shrink-0 i-lucide-clock size-3.5" />
            {{ t('SOCIAL_OVERVIEW.GOOGLE.LATEST.AWAITING') }}
          </span>
        </div>
        <p
          class="flex flex-wrap m-0 text-xs break-words gap-x-3 gap-y-0.5 text-n-slate-11"
        >
          <span
            v-for="(fact, index) in row.facts"
            :key="index"
            class="min-w-0 break-words"
            :class="{ 'font-medium text-n-slate-12': !index }"
          >
            {{ fact }}
          </span>
        </p>
        <p
          v-if="row.comment"
          class="m-0 text-sm break-words whitespace-pre-line text-n-slate-12"
        >
          {{ row.comment }}
        </p>
        <p v-else class="m-0 text-sm break-words text-n-slate-11">
          {{ t('SOCIAL_OVERVIEW.GOOGLE.LATEST.NO_COMMENT') }}
        </p>
        <RouterLink
          v-if="row.to"
          :to="row.to"
          class="text-xs font-medium w-fit text-n-brand hover:underline"
          data-latest-review-reply
        >
          {{ t('SOCIAL_OVERVIEW.GOOGLE.LATEST.REPLY') }}
        </RouterLink>
      </li>
    </ul>
  </OverviewCard>
</template>
