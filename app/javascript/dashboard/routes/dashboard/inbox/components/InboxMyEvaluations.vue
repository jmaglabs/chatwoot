<script setup>
// "Minhas avaliações" in the Visão geral: the scores the AI gave to what the
// signed-in person attended, how to improve (written by the AI from those
// ratings) and the latest ones. Hidden from who may not see them.
import { computed, onMounted, onUnmounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import MyEvaluationsAPI from 'dashboard/api/myEvaluations';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiAuditScore from '../../crm/aiAgents/components/AiAuditScore.vue';
import { dayText, scoreText } from '../../crm/aiAgents/audit';
import { ACTIVITY_LOG_ROUTES } from '../../activityLog/activityLog.routes';

const props = defineProps({
  // Bumped by the summary refresh button: the block reloads.
  reloadKey: { type: Number, default: 0 },
});

// How often, and how many times, it asks whether the suggestions are ready.
const POLL_DELAY = 5000;
const POLL_TIMES = 12;
const NOT_VISIBLE = [401, 403, 404];
const SEPARATOR = ' · ';

const { t, locale } = useI18n();
const { accountScopedRoute, isCloudFeatureEnabled } = useAccount();
const enabled = computed(() => isCloudFeatureEnabled(FEATURE_FLAGS.AI_AGENTS));

const data = ref(null);
const page = ref(1);
const isLoading = ref(false);
const hasError = ref(false);
const isHidden = ref(false);
// It stopped asking while the AI was still writing.
const gaveUp = ref(false);
let pollTimer = null;
let polls = 0;
let lastRequest = 0;

// quiet: asking again in the background, without dimming what is on screen.
const load = async ({ quiet = false } = {}) => {
  if (!enabled.value) return;
  clearTimeout(pollTimer);
  lastRequest += 1;
  const request = lastRequest;
  isLoading.value = !quiet;
  try {
    const { data: body } = await MyEvaluationsAPI.get(page.value);
    if (request !== lastRequest) return;
    hasError.value = false;
    isHidden.value = !body.available;
    data.value = body.available ? body : null;
    if (data.value?.coaching.state !== 'writing') return;
    if (polls >= POLL_TIMES) {
      gaveUp.value = true;
      return;
    }
    polls += 1;
    pollTimer = setTimeout(() => load({ quiet: true }), POLL_DELAY);
  } catch (error) {
    if (request !== lastRequest) return;
    if (NOT_VISIBLE.includes(error?.response?.status)) isHidden.value = true;
    else {
      hasError.value = true;
      // It does not ask again after an error: the spinner stops with it.
      gaveUp.value = true;
    }
  } finally {
    if (request === lastRequest) isLoading.value = false;
  }
};

const reload = () => {
  polls = 0;
  gaveUp.value = false;
  load();
};

const goToPage = number => {
  page.value = number;
  reload();
};

watch(() => props.reloadKey, reload);
watch(enabled, reload);
onMounted(() => load());
onUnmounted(() => {
  lastRequest += 1;
  clearTimeout(pollTimer);
});

const hasRatings = computed(() => (data.value?.total.count || 0) > 0);
// The last 30 days are the main number; without any there, all of them.
const hasRecent = computed(() => (data.value?.recent.count || 0) > 0);
const main = computed(() =>
  hasRecent.value ? data.value.recent : data.value?.total
);
const countText = count =>
  t('INBOX.SUMMARY.EVALUATIONS.COUNT', { count }, count);

const coaching = computed(() => data.value?.coaching);
const updatedAt = computed(() => {
  const at = coaching.value?.generated_at;
  return at
    ? new Intl.DateTimeFormat((locale.value || 'en').replace('_', '-'), {
        dateStyle: 'short',
      }).format(new Date(at))
    : '';
});

const titleOf = row => {
  if (row.channel === 'call') return t('ACTIVITY_LOG.RATINGS.CALL');
  return row.conversation_id
    ? t('ACTIVITY_LOG.RATINGS.CONVERSATION', { id: row.conversation_id })
    : t('ACTIVITY_LOG.RATINGS.CONVERSATION_DELETED');
};
const items = computed(() =>
  (data.value?.ratings || []).map(row => ({
    id: row.id,
    score: row.score,
    title: [titleOf(row), row.contact_name].filter(Boolean).join(SEPARATOR),
    details: [
      dayText(row.date, locale.value, { day: '2-digit', month: '2-digit' }),
      row.inbox_name,
    ]
      .filter(Boolean)
      .join(SEPARATOR),
    summary: row.summary,
    to: accountScopedRoute(ACTIVITY_LOG_ROUTES.RATING, { reviewId: row.id }),
  }))
);
const meta = computed(() => data.value?.meta || { page: 1, pages: 1 });
</script>

<template>
  <section
    v-if="enabled && !isHidden && (data || hasError)"
    class="flex flex-col min-w-0 gap-1.5 px-2.5 py-2 mt-1.5 rounded-lg bg-n-solid-2 outline outline-1 outline-n-container"
    data-my-evaluations
  >
    <div class="flex flex-wrap items-baseline justify-between gap-x-2 gap-y-1">
      <div class="flex flex-wrap items-baseline min-w-0 gap-x-2">
        <h3 class="m-0 text-xs font-medium break-words text-n-slate-11">
          {{ $t('INBOX.SUMMARY.EVALUATIONS.TITLE') }}
        </h3>
        <span class="text-xs break-words text-n-slate-10">
          {{ $t('INBOX.SUMMARY.EVALUATIONS.NOTE') }}
        </span>
      </div>
      <router-link
        v-if="hasRatings"
        :to="accountScopedRoute(ACTIVITY_LOG_ROUTES.MY_RATINGS)"
        class="text-xs font-medium text-n-blue-11 hover:underline"
        data-evaluations-see-all
      >
        {{ $t('INBOX.SUMMARY.EVALUATIONS.SEE_ALL') }}
      </router-link>
    </div>

    <div
      v-if="hasError && !data"
      class="flex flex-wrap items-center gap-2 py-1 text-xs text-n-slate-11"
      data-evaluations-error
    >
      <span class="break-words">
        {{ $t('INBOX.SUMMARY.EVALUATIONS.ERROR') }}
      </span>
      <button
        type="button"
        class="font-medium text-n-blue-11 hover:underline"
        @click="reload"
      >
        {{ $t('INBOX.SUMMARY.MINE.RETRY') }}
      </button>
    </div>

    <p
      v-else-if="!hasRatings"
      class="m-0 text-xs break-words text-n-slate-10"
      data-evaluations-empty
    >
      {{ $t('INBOX.SUMMARY.EVALUATIONS.EMPTY') }}
    </p>

    <div
      v-else
      class="grid grid-cols-1 gap-1.5 lg:grid-cols-2 lg:items-start"
      :aria-busy="isLoading"
    >
      <div class="flex flex-col min-w-0 gap-1.5">
        <div
          class="flex flex-col min-w-0 gap-0.5 px-2.5 py-2 rounded-lg bg-n-solid-1 outline outline-1 outline-n-container"
          data-evaluations-average
        >
          <span class="text-xs font-medium break-words text-n-slate-11">
            {{
              hasRecent
                ? $t('INBOX.SUMMARY.EVALUATIONS.RECENT', {
                    days: data.recent.days,
                  })
                : $t('INBOX.SUMMARY.EVALUATIONS.ALL_TIME')
            }}
          </span>
          <div class="flex flex-wrap items-baseline gap-x-2">
            <span
              class="text-2xl font-semibold leading-8 tabular-nums text-n-slate-12"
            >
              {{ scoreText(main.average, locale) }}
            </span>
            <span class="text-sm text-n-slate-10">
              {{ $t('INBOX.SUMMARY.EVALUATIONS.OUT_OF') }}
            </span>
            <span class="text-xs break-words text-n-slate-11">
              {{ countText(main.count) }}
            </span>
          </div>
          <span
            v-if="hasRecent && data.total.count > data.recent.count"
            class="text-xs break-words text-n-slate-10"
            data-evaluations-total
          >
            {{
              [
                $t('INBOX.SUMMARY.EVALUATIONS.TOTAL', {
                  score: scoreText(data.total.average, locale),
                }),
                countText(data.total.count),
              ].join(SEPARATOR)
            }}
          </span>
        </div>

        <div
          class="flex flex-col min-w-0 gap-1.5 px-2.5 py-2 rounded-lg bg-n-solid-1 outline outline-1 outline-n-container"
          data-evaluations-coaching
        >
          <span class="text-xs font-medium break-words text-n-slate-11">
            {{ $t('INBOX.SUMMARY.EVALUATIONS.COACHING') }}
          </span>
          <ol
            v-if="coaching.suggestions.length"
            class="flex flex-col gap-1.5 p-0 m-0 list-none"
          >
            <li
              v-for="(suggestion, index) in coaching.suggestions"
              :key="index"
              class="flex items-start min-w-0 gap-2"
              data-evaluations-suggestion
            >
              <span
                class="flex items-center justify-center flex-shrink-0 text-xs font-medium rounded-full size-5 bg-n-alpha-2 text-n-slate-11"
                aria-hidden="true"
              >
                {{ index + 1 }}
              </span>
              <span class="flex flex-col flex-1 min-w-0">
                <span class="text-xs font-medium break-words text-n-slate-12">
                  {{ suggestion.title }}
                </span>
                <span class="text-xs break-words text-n-slate-11">
                  {{ suggestion.text }}
                </span>
              </span>
            </li>
          </ol>
          <span
            v-if="coaching.state === 'writing' && gaveUp"
            class="text-xs break-words text-n-slate-10"
            data-evaluations-slow
          >
            {{ $t('INBOX.SUMMARY.EVALUATIONS.SLOW') }}
          </span>
          <span
            v-else-if="coaching.state === 'writing'"
            class="flex items-center gap-2 text-xs text-n-slate-11"
            data-evaluations-writing
          >
            <Spinner :size="14" />
            <span class="break-words">
              {{ $t('INBOX.SUMMARY.EVALUATIONS.WRITING') }}
            </span>
          </span>
          <span
            v-else-if="coaching.state === 'few'"
            class="text-xs break-words text-n-slate-10"
          >
            {{
              $t('INBOX.SUMMARY.EVALUATIONS.FEW', {
                count: coaching.min_ratings,
              })
            }}
          </span>
          <span
            v-else-if="coaching.state === 'unavailable'"
            class="text-xs break-words text-n-slate-10"
          >
            {{ $t('INBOX.SUMMARY.EVALUATIONS.UNAVAILABLE') }}
          </span>
          <span
            v-else-if="updatedAt"
            class="text-xs break-words text-n-slate-10"
          >
            {{ $t('INBOX.SUMMARY.EVALUATIONS.UPDATED', { date: updatedAt }) }}
          </span>
        </div>
      </div>

      <div
        class="flex flex-col min-w-0 gap-1 px-2.5 py-2 rounded-lg bg-n-solid-1 outline outline-1 outline-n-container"
        data-evaluations-latest
      >
        <span class="text-xs font-medium break-words text-n-slate-11">
          {{ $t('INBOX.SUMMARY.EVALUATIONS.LATEST') }}
        </span>
        <ul
          class="flex flex-col p-0 m-0 list-none divide-y divide-n-weak"
          :class="{ 'opacity-60': isLoading }"
        >
          <li v-for="item in items" :key="item.id">
            <router-link
              :to="item.to"
              class="flex items-start min-w-0 gap-2 py-1.5 rounded hover:bg-n-alpha-1"
              data-evaluations-row
            >
              <span class="flex flex-col flex-1 min-w-0">
                <span class="text-xs font-medium break-words text-n-slate-12">
                  {{ item.title }}
                </span>
                <span class="text-xs break-words text-n-slate-10">
                  {{ item.details }}
                </span>
                <span
                  v-if="item.summary"
                  class="text-xs break-words text-n-slate-11"
                >
                  {{ item.summary }}
                </span>
              </span>
              <AiAuditScore :score="item.score" />
            </router-link>
          </li>
        </ul>
        <div
          v-if="meta.pages > 1"
          class="flex flex-wrap items-center justify-between gap-2 pt-1"
        >
          <button
            type="button"
            class="px-0 py-0 text-xs font-medium text-n-blue-11 hover:underline disabled:text-n-slate-9 disabled:no-underline"
            :disabled="meta.page <= 1 || isLoading"
            data-evaluations-previous
            @click="goToPage(meta.page - 1)"
          >
            {{ $t('ACTIVITY_LOG.RATINGS.PREVIOUS') }}
          </button>
          <span class="text-xs text-n-slate-10">
            {{
              $t('ACTIVITY_LOG.RATINGS.PAGE', {
                page: meta.page,
                pages: meta.pages,
              })
            }}
          </span>
          <button
            type="button"
            class="px-0 py-0 text-xs font-medium text-n-blue-11 hover:underline disabled:text-n-slate-9 disabled:no-underline"
            :disabled="meta.page >= meta.pages || isLoading"
            data-evaluations-next
            @click="goToPage(meta.page + 1)"
          >
            {{ $t('ACTIVITY_LOG.RATINGS.NEXT') }}
          </button>
        </div>
      </div>
    </div>
  </section>
</template>
