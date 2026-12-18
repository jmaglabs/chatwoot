<script setup>
// "Meu desempenho" in the Visão geral: CSAT and numbers of the signed-in user
// only (every role sees just their own here). The ratings link to their
// conversation; "Ver todas" lists every rating of the period.
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import MyPerformanceAPI from 'dashboard/api/myPerformance';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { formatReportDuration } from 'dashboard/routes/dashboard/settings/reports/helpers/reportDurations';
import {
  DEFAULT_MY_PERFORMANCE_PERIOD,
  MY_PERFORMANCE_PERIODS,
  averageEmoji,
  formatAverage,
  formatRatingDate,
  ratingEmoji,
} from '../helpers/myPerformance';

const props = defineProps({
  // Bumped by the summary refresh button: the block reloads.
  reloadKey: { type: Number, default: 0 },
});

const { t, locale } = useI18n();
const period = ref(DEFAULT_MY_PERFORMANCE_PERIOD);
const data = ref(null);
const isLoading = ref(false);
const hasError = ref(false);

const allDialog = ref(null);
const allRatings = ref([]);
const allCount = ref(0);
const allPage = ref(0);
const isLoadingAll = ref(false);

const periodOptions = computed(() =>
  MY_PERFORMANCE_PERIODS.map(key => ({
    key,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`INBOX.SUMMARY.MINE.PERIODS.${key.toUpperCase()}`),
  }))
);

const periodLabel = computed(
  () => periodOptions.value.find(option => option.key === period.value)?.label
);

const fetchData = async () => {
  isLoading.value = true;
  const asked = period.value;
  try {
    const { data: body } = await MyPerformanceAPI.get(asked);
    if (asked !== period.value) return;
    data.value = body;
    hasError.value = false;
  } catch {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const csat = computed(() => data.value?.csat || {});
const average = computed(() => formatAverage(csat.value.average, locale.value));
const hasRatings = computed(() => (csat.value.count || 0) > 0);
const NO_VALUE = '–';
const SEPARATOR = ' · ';

const ratingsCount = computed(() => {
  const count = csat.value.count || 0;
  return t('INBOX.SUMMARY.MINE.RATINGS_COUNT', { count }, count);
});

const satisfiedLine = computed(() =>
  [
    t('INBOX.SUMMARY.MINE.SATISFIED', {
      percent: csat.value.satisfied_percent,
    }),
    ratingsCount.value,
  ].join(SEPARATOR)
);

const ratingItem = rating => ({
  ...rating,
  emoji: ratingEmoji(rating.rating),
  meta: [
    rating.contact?.name,
    formatRatingDate(rating.created_at, locale.value),
  ]
    .filter(Boolean)
    .join(SEPARATOR),
  link: `#${rating.conversation_id}`,
  route: rating.conversation_id
    ? {
        name: 'inbox_conversation',
        params: { conversation_id: rating.conversation_id },
      }
    : null,
});

const latest = computed(() =>
  (data.value?.latest_ratings || []).map(ratingItem)
);
const allItems = computed(() => allRatings.value.map(ratingItem));
const hasMoreRatings = computed(() => allRatings.value.length < allCount.value);

const shown = value => (data.value ? value : NO_VALUE);

// Calls come only for who can use them (the server sends null otherwise).
const callNumbers = computed(() => {
  const calls = data.value?.calls;
  if (!calls) return [];
  return [
    {
      key: 'calls_answered',
      label: t('INBOX.SUMMARY.MINE.CALLS_ANSWERED'),
      value: calls.answered,
    },
    {
      key: 'talk_time',
      label: t('INBOX.SUMMARY.MINE.TALK_TIME'),
      value: formatReportDuration(calls.talk_time, t),
    },
  ];
});

const numbers = computed(() => [
  {
    key: 'resolved',
    label: t('INBOX.SUMMARY.MINE.RESOLVED'),
    value: shown(data.value?.resolved_count ?? 0),
  },
  {
    key: 'open_now',
    label: t('INBOX.SUMMARY.MINE.OPEN_NOW'),
    value: shown(data.value?.open_assigned_count ?? 0),
  },
  {
    key: 'first_response',
    label: t('INBOX.SUMMARY.MINE.FIRST_RESPONSE'),
    value: shown(formatReportDuration(data.value?.avg_first_response_time, t)),
  },
  {
    key: 'resolution',
    label: t('INBOX.SUMMARY.MINE.RESOLUTION'),
    value: shown(formatReportDuration(data.value?.avg_resolution_time, t)),
  },
  ...callNumbers.value,
]);

// Without ratings the list is one line in the CSAT card, and the numbers take
// the room it left.
const showRatings = computed(() => !data.value || hasRatings.value);

const loadMoreRatings = async () => {
  isLoadingAll.value = true;
  try {
    const { data: body } = await MyPerformanceAPI.getRatings(
      period.value,
      allPage.value + 1
    );
    allRatings.value = [...allRatings.value, ...(body.ratings || [])];
    allCount.value = body.count || 0;
    allPage.value = body.page || allPage.value + 1;
  } catch {
    hasError.value = true;
  } finally {
    isLoadingAll.value = false;
  }
};

const openAll = () => {
  allRatings.value = [];
  allCount.value = 0;
  allPage.value = 0;
  allDialog.value?.open();
  loadMoreRatings();
};

watch(period, fetchData);
watch(
  () => props.reloadKey,
  () => fetchData()
);
onMounted(fetchData);
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-1.5 px-2.5 py-2 mt-1.5 rounded-lg bg-n-solid-2 outline outline-1 outline-n-container"
    data-my-performance
  >
    <div class="flex flex-wrap items-center justify-between gap-x-2 gap-y-1">
      <div class="flex flex-wrap items-baseline min-w-0 gap-x-2">
        <h3 class="m-0 text-xs font-medium break-words text-n-slate-11">
          {{ $t('INBOX.SUMMARY.MINE.TITLE') }}
        </h3>
        <span class="text-xs break-words text-n-slate-10">
          {{ $t('INBOX.SUMMARY.MINE.NOTE') }}
        </span>
      </div>
      <div
        class="flex items-center gap-0.5 p-0.5 rounded-md bg-n-alpha-1"
        role="group"
        :aria-label="$t('INBOX.SUMMARY.MINE.PERIOD')"
      >
        <button
          v-for="option in periodOptions"
          :key="option.key"
          type="button"
          :data-my-period="option.key"
          :aria-pressed="period === option.key"
          class="px-2 py-0.5 text-xs rounded"
          :class="
            period === option.key
              ? 'bg-n-solid-1 text-n-slate-12 font-medium shadow-sm'
              : 'text-n-slate-11 hover:text-n-slate-12'
          "
          @click="period = option.key"
        >
          {{ option.label }}
        </button>
      </div>
    </div>

    <div
      v-if="hasError && !data"
      class="flex flex-wrap items-center gap-2 py-1 text-xs text-n-slate-11"
      data-my-error
    >
      <span class="break-words">{{ $t('INBOX.SUMMARY.MINE.ERROR') }}</span>
      <button
        type="button"
        class="font-medium text-n-blue-11 hover:underline"
        @click="fetchData"
      >
        {{ $t('INBOX.SUMMARY.MINE.RETRY') }}
      </button>
    </div>

    <div
      class="grid grid-cols-1 gap-1.5 lg:items-start"
      :class="{
        'lg:grid-cols-2': showRatings,
        'opacity-60': isLoading && data,
      }"
    >
      <div
        class="grid min-w-0 grid-cols-1 gap-1.5"
        :class="{ 'md:grid-cols-[minmax(0,1fr)_minmax(0,3fr)]': !showRatings }"
      >
        <div
          class="flex flex-col min-w-0 gap-0.5 px-2.5 py-2 rounded-lg bg-n-solid-1 outline outline-1 outline-n-container"
          data-my-csat
        >
          <span class="text-xs font-medium text-n-slate-11">
            {{ $t('INBOX.SUMMARY.MINE.CSAT') }}
          </span>
          <div
            v-if="average"
            class="flex items-baseline gap-1"
            :aria-label="
              $t('INBOX.SUMMARY.MINE.CSAT_AVERAGE', { value: average })
            "
            role="img"
          >
            <span class="text-2xl font-semibold leading-8 tabular-nums">
              {{ average }}
            </span>
            <span class="text-sm text-n-slate-10">
              {{ $t('INBOX.SUMMARY.MINE.OUT_OF') }}
            </span>
            <span class="text-xl leading-8" aria-hidden="true">
              {{ averageEmoji(csat.average) }}
            </span>
          </div>
          <span
            v-else
            class="text-2xl font-semibold leading-8 text-n-slate-10 tabular-nums"
          >
            {{ NO_VALUE }}
          </span>
          <span
            v-if="hasRatings"
            class="text-xs break-words text-n-slate-11"
            data-my-satisfied
          >
            {{ satisfiedLine }}
          </span>
          <span
            v-else-if="data"
            class="text-xs break-words text-n-slate-10"
            data-my-empty
          >
            {{ $t('INBOX.SUMMARY.MINE.EMPTY') }}
          </span>
        </div>

        <div
          class="grid min-w-0 grid-cols-2 gap-1.5"
          :class="{
            'sm:grid-cols-3': numbers.length > 4,
            'sm:grid-cols-4': numbers.length <= 4 && !showRatings,
          }"
        >
          <div
            v-for="number in numbers"
            :key="number.key"
            class="flex flex-col min-w-0 gap-0.5 px-2.5 py-2 rounded-lg bg-n-solid-1 outline outline-1 outline-n-container"
            :data-my-number="number.key"
          >
            <span class="text-xs font-medium break-words text-n-slate-11">
              {{ number.label }}
            </span>
            <span
              class="text-base font-semibold break-words text-n-slate-12 tabular-nums"
            >
              {{ number.value }}
            </span>
          </div>
        </div>
      </div>

      <div
        v-if="showRatings"
        class="flex flex-col min-w-0 gap-1 px-2.5 py-2 rounded-lg bg-n-solid-1 outline outline-1 outline-n-container"
        data-my-ratings
      >
        <div
          class="flex flex-wrap items-center justify-between gap-x-2 gap-y-1"
        >
          <span class="text-xs font-medium break-words text-n-slate-11">
            {{ $t('INBOX.SUMMARY.MINE.RATINGS_TITLE') }}
          </span>
          <button
            v-if="hasRatings"
            type="button"
            class="px-0 py-0 text-xs font-medium text-n-blue-11 hover:underline"
            data-my-see-all
            @click="openAll"
          >
            {{ $t('INBOX.SUMMARY.MINE.SEE_ALL') }}
          </button>
        </div>
        <ul class="flex flex-col gap-1 p-0 m-0 list-none">
          <li
            v-for="rating in latest"
            :key="rating.id"
            class="flex items-start min-w-0 gap-2"
            data-my-rating
          >
            <span
              class="flex-shrink-0 text-base leading-5"
              role="img"
              :aria-label="
                $t('INBOX.SUMMARY.MINE.RATING', { rating: rating.rating })
              "
            >
              {{ rating.emoji }}
            </span>
            <div class="flex flex-col flex-1 min-w-0">
              <span class="text-xs break-words text-n-slate-12">
                {{
                  rating.feedback_message || $t('INBOX.SUMMARY.MINE.NO_COMMENT')
                }}
              </span>
              <span
                class="flex flex-wrap items-center text-xs gap-x-1 text-n-slate-10"
              >
                <span class="break-words">{{ rating.meta }}</span>
                <router-link
                  v-if="rating.route"
                  :to="rating.route"
                  class="text-xs text-n-blue-11 hover:underline"
                  :aria-label="
                    $t('INBOX.SUMMARY.MINE.OPEN_CONVERSATION', {
                      id: rating.conversation_id,
                    })
                  "
                >
                  {{ rating.link }}
                </router-link>
              </span>
            </div>
          </li>
        </ul>
      </div>
    </div>

    <Dialog
      ref="allDialog"
      type="alert"
      width="xl"
      overflow-y-auto
      :title="$t('INBOX.SUMMARY.MINE.ALL_TITLE', { period: periodLabel })"
      :show-confirm-button="false"
      :cancel-button-label="$t('INBOX.SUMMARY.MINE.CLOSE')"
    >
      <ul class="flex flex-col gap-2 p-0 m-0 list-none" data-my-all-ratings>
        <li
          v-for="rating in allItems"
          :key="rating.id"
          class="flex items-start min-w-0 gap-2 pb-2 border-b border-n-weak"
        >
          <span
            class="flex-shrink-0 text-lg leading-6"
            role="img"
            :aria-label="
              $t('INBOX.SUMMARY.MINE.RATING', { rating: rating.rating })
            "
          >
            {{ rating.emoji }}
          </span>
          <div class="flex flex-col flex-1 min-w-0">
            <span class="text-sm break-words text-n-slate-12">
              {{
                rating.feedback_message || $t('INBOX.SUMMARY.MINE.NO_COMMENT')
              }}
            </span>
            <span
              class="flex flex-wrap items-center text-xs gap-x-1 text-n-slate-10"
            >
              <span class="break-words">{{ rating.meta }}</span>
              <router-link
                v-if="rating.route"
                :to="rating.route"
                class="text-xs text-n-blue-11 hover:underline"
                :aria-label="
                  $t('INBOX.SUMMARY.MINE.OPEN_CONVERSATION', {
                    id: rating.conversation_id,
                  })
                "
              >
                {{ rating.link }}
              </router-link>
            </span>
          </div>
        </li>
      </ul>
      <button
        v-if="hasMoreRatings"
        type="button"
        class="self-start mt-2 text-sm font-medium text-n-blue-11 hover:underline"
        :disabled="isLoadingAll"
        data-my-load-more
        @click="loadMoreRatings"
      >
        {{ $t('INBOX.SUMMARY.MINE.LOAD_MORE') }}
      </button>
    </Dialog>
  </section>
</template>
