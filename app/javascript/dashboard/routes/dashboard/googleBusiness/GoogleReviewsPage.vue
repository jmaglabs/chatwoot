<script setup>
// Google Business > Avaliações: the reviews of the business on Google, their
// filters and the public answer to each one.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useDebounceFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useEmitter } from 'dashboard/composables/emitter';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useMapGetter } from 'dashboard/composables/store';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import GoogleBusinessReviewsAPI from 'dashboard/api/googleBusinessReviews';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import ScreenTabs from 'dashboard/components-next/screenTabs/ScreenTabs.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import CrmEmptyState from '../crm/components/CrmEmptyState.vue';
import OldReviews from './components/OldReviews.vue';
import ReviewCard from './components/ReviewCard.vue';
import SuggestionGroup from './components/SuggestionGroup.vue';
import { aiProblemText } from './aiProblem';
import { GOOGLE_REVIEWS_ROUTE } from './googleBusiness.routes';
import { useGoogleReviews } from './useGoogleReviews';
import { useSuggestionQueue } from './useSuggestionQueue';

const REFRESH_DELAY = 1000;
const NEGATIVE = 'negative';
const RATINGS = ['5', '4', '3', '2', '1'];
const SUGGESTED = 'suggested';
const STATUSES = [SUGGESTED, 'awaiting', 'replied', 'rejected'];

const { t, locale } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { can, checkPermissions } = usePolicy();
const negativeAwaiting = useMapGetter(
  'googleBusinessReviews/getNegativeAwaitingCount'
);

const isAdmin = computed(() => checkPermissions(['administrator']));
const canReply = computed(() => can('conversation_reply'));

// The filters live in the address: the notice of a negative review opens them.
const known = (value, options) => (options.includes(value) ? value : '');
const profileId = computed(() => String(Number(route.query.profile) || ''));
const rating = computed(() =>
  known(route.query.rating, [NEGATIVE, ...RATINGS])
);
const status = computed(() => known(route.query.status, STATUSES));
const filters = computed(() => ({
  profile_id: profileId.value || undefined,
  rating: rating.value || undefined,
  status: status.value || undefined,
}));
const hasFilter = computed(() =>
  Boolean(profileId.value || rating.value || status.value)
);
const choose = change =>
  router.replace({ query: { ...route.query, ...change } });
const clearFilters = () => router.replace({ query: {} });
const showNegative = () =>
  router.replace({ query: { rating: NEGATIVE, status: 'awaiting' } });
const isShowingNegative = computed(
  () =>
    rating.value === NEGATIVE && status.value === 'awaiting' && !profileId.value
);

const isQueue = computed(() => status.value === SUGGESTED);
const showSuggested = () => router.replace({ query: { status: SUGGESTED } });

const {
  reviews,
  profiles,
  lostProfiles,
  ai,
  nextPage,
  isLoading,
  isReading,
  error,
  load,
  refresh,
  loadMore,
  replace,
  drop,
  setWriting,
} = useGoogleReviews(filters);

// The ids with an open form.
const writingIds = ref([]);
const onWriting = (id, isWriting) => {
  setWriting(id, isWriting);
  writingIds.value = isWriting
    ? [...writingIds.value, id]
    : writingIds.value.filter(item => item !== id);
};
const queue = useSuggestionQueue({
  reviews,
  writing: writingIds,
  replace,
  drop,
});
const { chosen, progress } = queue;
const isChosen = id => chosen.value.some(review => review.id === id);

watch(
  () => [
    route.name,
    route.params.accountId,
    profileId.value,
    rating.value,
    status.value,
  ],
  ([name]) => {
    // Several answers do not go on going out of a list nobody is looking at.
    queue.reset();
    if (name !== GOOGLE_REVIEWS_ROUTE) return;
    writingIds.value = [];
    load();
  },
  { immediate: true }
);
const refreshSoon = useDebounceFn(
  () => route.name === GOOGLE_REVIEWS_ROUTE && refresh(),
  REFRESH_DELAY
);
useEmitter(BUS_EVENTS.GOOGLE_BUSINESS_REVIEWS_UPDATED, refreshSoon);

const isFiltered = ({ id }) => String(id) === profileId.value;
const isLostChosen = computed(() => lostProfiles.value.some(isFiltered));
// Why reviews are missing from what is on the screen.
const lostShown = computed(() =>
  profileId.value ? lostProfiles.value.filter(isFiltered) : lostProfiles.value
);
const connectAgain = id =>
  router.push(
    accountScopedRoute(
      'google_business_profile',
      { profileId: id },
      { tab: 'connection' }
    )
  );

const profileOptions = computed(() => [
  { value: '', label: t('GOOGLE_BUSINESS.REVIEWS.FILTERS.ALL_PROFILES') },
  ...[...profiles.value, ...lostProfiles.value].map(({ id, title }) => ({
    value: String(id),
    label: title,
  })),
]);
const ratingOptions = computed(() => [
  { value: '', label: t('GOOGLE_BUSINESS.REVIEWS.FILTERS.ALL_RATINGS') },
  { value: NEGATIVE, label: t('GOOGLE_BUSINESS.REVIEWS.FILTERS.NEGATIVE') },
  ...RATINGS.map(value => ({
    value,
    label: t(
      'GOOGLE_BUSINESS.REVIEWS.FILTERS.RATING',
      { count: value },
      Number(value)
    ),
  })),
]);
const statusOptions = computed(() => [
  { value: '', label: t('GOOGLE_BUSINESS.REVIEWS.FILTERS.ALL_STATUSES') },
  { value: SUGGESTED, label: t('GOOGLE_BUSINESS.REVIEWS.FILTERS.SUGGESTED') },
  { value: 'awaiting', label: t('GOOGLE_BUSINESS.REVIEWS.FILTERS.AWAITING') },
  { value: 'replied', label: t('GOOGLE_BUSINESS.REVIEWS.FILTERS.REPLIED') },
  { value: 'rejected', label: t('GOOGLE_BUSINESS.REVIEWS.FILTERS.REJECTED') },
]);

// The score that Google shows, of the one profile on the screen.
const score = computed(() => {
  const shown =
    profiles.value.length === 1 && !isLostChosen.value
      ? profiles.value[0]
      : profiles.value.find(isFiltered);
  if (!shown?.average_rating || !shown.total_review_count) return '';

  const average = new Intl.NumberFormat(
    String(locale.value || 'en').replace('_', '-'),
    { minimumFractionDigits: 1, maximumFractionDigits: 1 }
  ).format(shown.average_rating);
  return t(
    'GOOGLE_BUSINESS.REVIEWS.SCORE',
    { average, count: shown.total_review_count },
    shown.total_review_count
  );
});
const aiProblem = computed(() =>
  aiProblemText(t, ai.value.problem, isAdmin.value)
);
const oldReviews = ref(null);
const chosenProfileTitle = computed(
  () => profiles.value.find(isFiltered)?.title || ''
);
const failedProfiles = computed(() =>
  profiles.value.filter(profile => profile.error)
);
const isFirstReading = computed(() =>
  profiles.value.some(profile => !profile.synced_at && !profile.error)
);

// The notice of the lost profile already says why there is nothing here.
const isEmptyExplained = computed(
  () => isLostChosen.value || !profiles.value.length
);
const emptyMessage = computed(() => {
  if (isQueue.value) return t('GOOGLE_BUSINESS.REVIEWS.EMPTY_QUEUE');
  if (hasFilter.value) return t('GOOGLE_BUSINESS.REVIEWS.EMPTY_FILTER');
  return isFirstReading.value
    ? t('GOOGLE_BUSINESS.REVIEWS.FIRST_READING')
    : t('GOOGLE_BUSINESS.REVIEWS.EMPTY');
});

const isAsking = ref(false);
const sync = async () => {
  isAsking.value = true;
  try {
    await GoogleBusinessReviewsAPI.sync();
    useAlert(t('GOOGLE_BUSINESS.REVIEWS.SYNC.STARTED'));
  } catch (failure) {
    useAlert(
      failure?.response?.data?.message ||
        t('GOOGLE_BUSINESS.REVIEWS.SYNC.ERROR')
    );
  } finally {
    isAsking.value = false;
  }
};

// The form tells the error itself, unless the review left Google with it.
const onChanged = ({ review, message }, id) => {
  if (review) {
    replace(review);
    return;
  }
  useAlert(message);
  drop(id);
};

const deleteDialog = ref(null);
const deleting = ref(null);
const isDeleting = ref(false);
const askToDelete = review => {
  deleting.value = review;
  deleteDialog.value?.open();
};
const deleteReply = async () => {
  const { id, version } = deleting.value;
  isDeleting.value = true;
  try {
    const { data } = await GoogleBusinessReviewsAPI.deleteReply(id, {
      version,
    });
    replace(data);
    useAlert(t('GOOGLE_BUSINESS.REVIEWS.DELETE.SUCCESS'));
  } catch (failure) {
    const { message, review } = failure?.response?.data || {};
    useAlert(message || t('GOOGLE_BUSINESS.REVIEWS.REPLY.UNKNOWN_ERROR'));
    if (review) replace(review);
    if (review === null) drop(id);
  } finally {
    isDeleting.value = false;
    deleteDialog.value?.close();
  }
};
</script>

<template>
  <section class="flex flex-col w-full h-full min-w-0 bg-n-surface-1">
    <header
      class="flex flex-wrap items-center justify-between gap-3 px-4 py-4 sm:px-6 shrink-0"
    >
      <div class="flex flex-col min-w-0 gap-1">
        <h1 class="m-0 text-xl font-medium break-words text-n-slate-12">
          {{ t('GOOGLE_BUSINESS.REVIEWS.TITLE') }}
        </h1>
        <p
          v-if="score"
          class="mb-0 text-sm break-words text-n-slate-11"
          data-testid="google-reviews-score"
        >
          {{ score }}
        </p>
      </div>
      <div v-if="isAdmin && profiles.length" class="flex flex-wrap gap-2">
        <Button
          v-if="!isLostChosen"
          :label="t('GOOGLE_BUSINESS.REVIEWS.OLD.ACTION')"
          icon="i-lucide-sparkles"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          data-testid="google-reviews-old"
          @click="oldReviews?.open()"
        />
        <Button
          :label="t('GOOGLE_BUSINESS.REVIEWS.SYNC.ACTION')"
          icon="i-lucide-refresh-cw"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          :is-loading="isAsking"
          :disabled="isAsking"
          data-testid="google-reviews-sync"
          @click="sync"
        />
      </div>
    </header>
    <div class="px-4 sm:px-6 shrink-0">
      <ScreenTabs group="google" class="!border-b-0" />
    </div>

    <div class="flex-1 min-h-0 overflow-y-auto border-t border-n-weak">
      <CrmEmptyState
        v-if="!isLoading && !error && !profiles.length && !lostProfiles.length"
        icon="i-lucide-store"
        :title="t('GOOGLE_BUSINESS.REVIEWS.NO_PROFILE.TITLE')"
        :hint="
          isAdmin
            ? t('GOOGLE_BUSINESS.REVIEWS.NO_PROFILE.HINT_ADMIN')
            : t('GOOGLE_BUSINESS.REVIEWS.NO_PROFILE.HINT')
        "
        data-testid="google-reviews-no-profile"
      >
        <Button
          v-if="isAdmin"
          :label="t('GOOGLE_BUSINESS.REVIEWS.NO_PROFILE.ACTION')"
          size="sm"
          type="button"
          @click="router.push(accountScopedRoute('google_business_settings'))"
        />
      </CrmEmptyState>

      <div
        v-else
        class="flex flex-col w-full max-w-4xl min-w-0 gap-4 px-4 py-4 mx-auto sm:px-6"
      >
        <div
          v-if="negativeAwaiting && !isShowingNegative"
          role="status"
          class="flex flex-wrap items-center justify-between gap-3 px-4 py-3 rounded-xl bg-n-ruby-3 text-n-ruby-12"
          data-testid="google-reviews-negative"
        >
          <span class="min-w-0 text-sm break-words">
            {{
              t(
                'GOOGLE_BUSINESS.REVIEWS.NEGATIVE_NOTICE',
                { count: negativeAwaiting },
                negativeAwaiting
              )
            }}
          </span>
          <Button
            :label="t('GOOGLE_BUSINESS.REVIEWS.NEGATIVE_ACTION')"
            size="sm"
            color="slate"
            variant="faded"
            type="button"
            data-testid="google-reviews-show-negative"
            @click="showNegative"
          />
        </div>
        <div
          v-if="ai.waiting && !isQueue"
          role="status"
          class="flex flex-wrap items-center justify-between gap-3 px-4 py-3 rounded-xl bg-n-blue-3 text-n-blue-12"
          data-testid="google-reviews-suggested"
        >
          <span class="min-w-0 text-sm break-words">
            {{
              t(
                'GOOGLE_BUSINESS.REVIEWS.SUGGESTED_NOTICE',
                { count: ai.waiting },
                ai.waiting
              )
            }}
          </span>
          <Button
            :label="t('GOOGLE_BUSINESS.REVIEWS.SUGGESTED_ACTION')"
            size="sm"
            color="slate"
            variant="faded"
            type="button"
            data-testid="google-reviews-show-suggested"
            @click="showSuggested"
          />
        </div>
        <p
          v-if="aiProblem"
          role="status"
          class="px-4 py-3 mb-0 text-sm break-words rounded-xl bg-n-amber-3 text-n-amber-12"
          data-testid="google-reviews-ai-problem"
        >
          {{ aiProblem }}
        </p>
        <OldReviews
          v-if="isAdmin && profiles.length"
          ref="oldReviews"
          :profile-id="profileId"
          :profile-title="chosenProfileTitle"
        />
        <p
          v-for="profile in failedProfiles"
          :key="profile.id"
          role="alert"
          class="px-4 py-3 mb-0 text-sm break-words rounded-xl bg-n-amber-3 text-n-amber-12"
          data-testid="google-reviews-profile-error"
        >
          <span class="font-medium">{{ profile.title }}</span>
          <br />
          {{ profile.error }}
        </p>
        <div
          v-for="profile in lostShown"
          :key="profile.id"
          role="status"
          class="flex flex-wrap items-center justify-between gap-3 px-4 py-3 rounded-xl bg-n-amber-3 text-n-amber-12"
          data-testid="google-reviews-lost"
        >
          <p class="flex-1 min-w-0 mb-0 text-sm break-words basis-60">
            <span class="font-medium">{{ profile.title }}</span>
            <br />
            {{
              isAdmin
                ? t('GOOGLE_BUSINESS.REVIEWS.LOST.HINT_ADMIN')
                : t('GOOGLE_BUSINESS.REVIEWS.LOST.HINT')
            }}
          </p>
          <Button
            v-if="isAdmin"
            :label="t('GOOGLE_BUSINESS.REVIEWS.LOST.ACTION')"
            size="sm"
            color="slate"
            variant="faded"
            type="button"
            data-testid="google-reviews-connect-again"
            @click="connectAgain(profile.id)"
          />
        </div>

        <div
          v-if="isLoading || error || profiles.length"
          class="flex flex-wrap items-center gap-2"
        >
          <Select
            v-if="profileOptions.length > 2"
            :model-value="profileId"
            :options="profileOptions"
            :aria-label="t('GOOGLE_BUSINESS.REVIEWS.FILTERS.PROFILE')"
            class="max-w-full [&>select]:max-w-full"
            data-testid="google-reviews-filter-profile"
            @update:model-value="
              value => choose({ profile: value || undefined })
            "
          />
          <Select
            :model-value="rating"
            :options="ratingOptions"
            :aria-label="t('GOOGLE_BUSINESS.REVIEWS.FILTERS.RATING_LABEL')"
            class="max-w-full [&>select]:max-w-full"
            data-testid="google-reviews-filter-rating"
            @update:model-value="
              value => choose({ rating: value || undefined })
            "
          />
          <Select
            :model-value="status"
            :options="statusOptions"
            :aria-label="t('GOOGLE_BUSINESS.REVIEWS.FILTERS.STATUS')"
            class="max-w-full [&>select]:max-w-full"
            data-testid="google-reviews-filter-status"
            @update:model-value="
              value => choose({ status: value || undefined })
            "
          />
          <Button
            v-if="hasFilter"
            :label="t('GOOGLE_BUSINESS.REVIEWS.FILTERS.CLEAR')"
            size="sm"
            variant="ghost"
            color="slate"
            type="button"
            data-testid="google-reviews-clear"
            @click="clearFilters"
          />
        </div>

        <SuggestionGroup v-if="isQueue && canReply" :queue="queue" />

        <ListingState
          v-if="isLoading || error || (!reviews.length && !isEmptyExplained)"
          :is-loading="isLoading"
          :error="error"
          :message="emptyMessage"
          @retry="load"
        />
        <template v-else>
          <ReviewCard
            v-for="review in reviews"
            :key="review.id"
            :review="review"
            :show-profile="profiles.length > 1"
            :can-reply="canReply"
            :can-manage="isAdmin"
            :selectable="isQueue"
            :selected="isChosen(review.id)"
            :is-group-running="Boolean(progress)"
            @sent="replace"
            @changed="change => onChanged(change, review.id)"
            @remove="askToDelete"
            @writing="isWriting => onWriting(review.id, isWriting)"
            @select="value => queue.choose(review.id, value)"
          />
          <div v-if="nextPage" class="flex justify-center">
            <Button
              :label="t('GOOGLE_BUSINESS.REVIEWS.LOAD_MORE')"
              size="sm"
              variant="faded"
              color="slate"
              type="button"
              :is-loading="isReading"
              :disabled="isReading"
              data-testid="google-reviews-more"
              @click="loadMore"
            />
          </div>
        </template>
      </div>
    </div>

    <Dialog
      ref="deleteDialog"
      type="alert"
      :title="t('GOOGLE_BUSINESS.REVIEWS.DELETE.TITLE')"
      :description="t('GOOGLE_BUSINESS.REVIEWS.DELETE.DESCRIPTION')"
      :confirm-button-label="t('GOOGLE_BUSINESS.REVIEWS.DELETE.CONFIRM')"
      :is-loading="isDeleting"
      :disable-close="isDeleting"
      @confirm="deleteReply"
    />
  </section>
</template>
