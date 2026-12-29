<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { CALL_LOG_ROUTE } from '../callLog/callLog.routes';
import CrmEmptyState from '../crm/components/CrmEmptyState.vue';
import CrmPageLayout from '../crm/components/CrmPageLayout.vue';
import AiAuditScore from '../crm/aiAgents/components/AiAuditScore.vue';
import { dayText } from '../crm/aiAgents/audit';
import { durationText } from '../crm/aiAgents/backgroundRuns';
import { ROUTES, formatDate } from '../crm/aiAgents/helpers';
import { ACTIVITY_LOG_ROUTES } from './activityLog.routes';
import { ratingsQuery } from './filters';

// One rating of the AI (a conversation or a call), at an address of its own:
// the score and why, what to improve and the way to what was rated.
const NOT_VISIBLE = [401, 403, 404];
const YES = 5; // a yes/no criterion is kept as 10 or 0

const { t, locale } = useI18n();
const route = useRoute();
const { accountScopedRoute } = useAccount();
const currentRole = useMapGetter('getCurrentRole');

const rating = ref(null);
const isLoading = ref(true);
// 'missing' (deleted, or not of this person) or 'load'.
const problem = ref('');
let lastRequest = 0;

const load = async () => {
  lastRequest += 1;
  const request = lastRequest;
  isLoading.value = true;
  problem.value = '';
  rating.value = null;
  try {
    const { data } = await CrmAiAuditAPI.review(route.params.reviewId);
    if (request === lastRequest) rating.value = data;
  } catch (error) {
    if (request !== lastRequest) return;
    problem.value = NOT_VISIBLE.includes(error?.response?.status)
      ? 'missing'
      : 'load';
  } finally {
    if (request === lastRequest) isLoading.value = false;
  }
};
watch(
  () => route.params.reviewId,
  id => id && load(),
  { immediate: true }
);

// An attendant has no list of ratings: back to their own summary.
const back = computed(() =>
  currentRole.value === 'administrator'
    ? {
        label: t('ACTIVITY_LOG.RATING.BACK'),
        to: accountScopedRoute(ACTIVITY_LOG_ROUTES.LOG, {}, ratingsQuery()),
      }
    : {
        label: t('ACTIVITY_LOG.RATING.BACK_MINE'),
        to: accountScopedRoute(ROUTES.ACTIVITY),
      }
);

const isCall = computed(() => rating.value?.channel === 'call');
const title = computed(() => {
  if (!rating.value) return t('ACTIVITY_LOG.RATING.BACK');
  const { call, conversation_id: id } = rating.value;
  if (isCall.value) {
    return call
      ? t('ACTIVITY_LOG.RATING.TITLE_CALL', { id: call.display_id })
      : t('ACTIVITY_LOG.RATING.TITLE_CALL_DELETED');
  }
  return id
    ? t('ACTIVITY_LOG.RATING.TITLE_CONVERSATION', { id })
    : t('ACTIVITY_LOG.RATING.TITLE_CONVERSATION_DELETED');
});

// Why there is no score. Literal keys, so the i18n checks see every text.
const WHY_STATUS = {
  no_transcript: () => t('ACTIVITY_LOG.RATING.WHY.NO_TRANSCRIPT'),
  error: () => t('ACTIVITY_LOG.RATING.WHY.ERROR'),
  no_customer: () => t('ACTIVITY_LOG.RATING.WHY.NO_CUSTOMER'),
  not_applicable: () => t('ACTIVITY_LOG.RATING.WHY.NOT_APPLICABLE'),
};
const WHY_AUDIO = {
  no_speech: () => t('ACTIVITY_LOG.RATING.WHY.NO_SPEECH'),
  audio_too_long: () => t('ACTIVITY_LOG.RATING.WHY.AUDIO_TOO_LONG'),
  audio_too_big: () => t('ACTIVITY_LOG.RATING.WHY.AUDIO_TOO_BIG'),
  audio_format: () => t('ACTIVITY_LOG.RATING.WHY.AUDIO_FORMAT'),
  audio_unreadable: () => t('ACTIVITY_LOG.RATING.WHY.AUDIO_UNREADABLE'),
  audio_unsupported: () => t('ACTIVITY_LOG.RATING.WHY.AUDIO_UNSUPPORTED'),
};
const why = computed(() => {
  const { status, call_data: call } = rating.value;
  return (WHY_AUDIO[call?.reason] || WHY_STATUS[status])?.() || '';
});

const texts = computed(() =>
  [
    { label: t('ACTIVITY_LOG.RATING.SUMMARY'), text: rating.value.summary },
    { label: t('ACTIVITY_LOG.RATING.IMPROVE'), text: rating.value.improvement },
    { label: t('ACTIVITY_LOG.RATING.EXCERPT'), text: rating.value.excerpt },
  ].filter(({ text }) => text)
);

const criteria = computed(() =>
  rating.value.criteria.map(row => {
    const isYes = row.score >= YES;
    return {
      ...row,
      yesNo: row.scale === 'yes_no',
      answer: isYes
        ? t('ACTIVITY_LOG.RATING.YES')
        : t('ACTIVITY_LOG.RATING.NO'),
      isYes,
    };
  })
);

const handler = computed(() => {
  if (rating.value.agent_name) return rating.value.agent_name;
  return rating.value.handled_by === 'ai'
    ? t('ACTIVITY_LOG.RATING.AI')
    : t('ACTIVITY_LOG.RATING.NOBODY');
});
const callText = computed(() => {
  const { missed, duration_seconds: duration } = rating.value.call_data || {};
  if (!isCall.value) return '';
  return missed
    ? t('ACTIVITY_LOG.RATING.MISSED')
    : durationText(t, duration || 0);
});
const details = computed(() =>
  [
    { label: t('ACTIVITY_LOG.RATING.HANDLED_BY'), text: handler.value },
    {
      label: t('ACTIVITY_LOG.RATING.CONTACT'),
      text: rating.value.contact_name,
    },
    { label: t('ACTIVITY_LOG.RATING.INBOX'), text: rating.value.inbox_name },
    {
      label: t('ACTIVITY_LOG.RATING.DAY'),
      text: dayText(rating.value.date, locale.value),
    },
    {
      label: rating.value.call_data?.missed
        ? t('ACTIVITY_LOG.RATING.CALL')
        : t('ACTIVITY_LOG.RATING.DURATION'),
      text: callText.value,
    },
    {
      label: t('ACTIVITY_LOG.RATING.CALLBACK'),
      text:
        rating.value.call_data?.callback &&
        t('ACTIVITY_LOG.RATING.CALLBACK_DONE'),
    },
    {
      label: t('ACTIVITY_LOG.RATING.RATED_AT'),
      text:
        rating.value.status === 'rated' &&
        formatDate(rating.value.rated_at, locale.value),
    },
  ].filter(({ text }) => text)
);

const conversationLink = computed(
  () =>
    rating.value.conversation_id &&
    accountScopedRoute('inbox_conversation', {
      conversation_id: rating.value.conversation_id,
    })
);
const callLink = computed(
  () =>
    rating.value.call &&
    accountScopedRoute(
      CALL_LOG_ROUTE,
      {},
      { search: `#${rating.value.call.display_id}` }
    )
);
const LINK_CLASS =
  'inline-flex items-center gap-2 px-3 py-1.5 text-sm font-medium rounded-lg bg-n-alpha-2 hover:bg-n-alpha-3 text-n-slate-12';
</script>

<template>
  <CrmPageLayout :title="title" :back-url="back.to" :back-label="back.label">
    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <CrmEmptyState
      v-else-if="problem"
      :icon="problem === 'missing' ? 'i-lucide-search-x' : 'i-lucide-cloud-off'"
      :title="
        problem === 'missing'
          ? t('ACTIVITY_LOG.RATING.NOT_FOUND')
          : t('ACTIVITY_LOG.RATING.LOAD_ERROR')
      "
      data-testid="rating-problem"
    >
      <Button
        v-if="problem === 'load'"
        :label="t('ACTIVITY_LOG.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </CrmEmptyState>
    <template v-else>
      <section
        class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
        data-testid="rating-score"
      >
        <div class="flex flex-wrap items-center gap-3">
          <AiAuditScore :score="rating.score" large />
          <span class="text-base font-medium text-n-slate-12">
            {{
              rating.score === null
                ? t('ACTIVITY_LOG.RATING.NO_SCORE')
                : t('ACTIVITY_LOG.RATING.SCORE')
            }}
          </span>
          <span
            v-if="rating.marked"
            class="px-2 py-0.5 text-xs font-medium break-words rounded-md bg-n-amber-3 text-n-amber-11"
          >
            {{ t('ACTIVITY_LOG.RATING.MARKED') }}
          </span>
        </div>
        <p
          v-if="why"
          class="m-0 text-sm break-words text-n-slate-11"
          data-testid="rating-why"
        >
          {{ why }}
        </p>
        <div class="flex flex-wrap gap-2">
          <RouterLink
            v-if="conversationLink"
            :to="conversationLink"
            :class="LINK_CLASS"
            data-testid="rating-conversation"
          >
            <span class="i-lucide-message-circle size-4" aria-hidden="true" />
            {{ t('ACTIVITY_LOG.RATING.OPEN_CONVERSATION') }}
          </RouterLink>
          <RouterLink
            v-if="callLink"
            :to="callLink"
            :class="LINK_CLASS"
            data-testid="rating-call"
          >
            <span class="i-lucide-phone size-4" aria-hidden="true" />
            {{ t('ACTIVITY_LOG.RATING.OPEN_CALL') }}
          </RouterLink>
        </div>
      </section>

      <section
        v-for="block in texts"
        :key="block.label"
        class="flex flex-col gap-1"
        data-testid="rating-text"
      >
        <h2 class="m-0 text-sm font-medium text-n-slate-12">
          {{ block.label }}
        </h2>
        <p class="m-0 text-sm break-words whitespace-pre-line text-n-slate-11">
          {{ block.text }}
        </p>
      </section>

      <section v-if="criteria.length" class="flex flex-col gap-2">
        <h2 class="m-0 text-sm font-medium text-n-slate-12">
          {{ t('ACTIVITY_LOG.RATING.CRITERIA') }}
        </h2>
        <ul
          class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        >
          <li
            v-for="row in criteria"
            :key="row.id"
            class="flex items-start min-w-0 gap-3 px-4 py-3"
            data-testid="rating-criterion"
          >
            <span class="flex flex-col flex-1 min-w-0 gap-0.5">
              <span class="text-sm break-words text-n-slate-12">
                {{ row.name }}
              </span>
              <span class="text-xs text-n-slate-11">
                {{ t('ACTIVITY_LOG.RATING.WEIGHT', { n: row.weight }) }}
              </span>
            </span>
            <span
              v-if="row.yesNo"
              class="px-2 py-0.5 text-xs font-medium rounded-md shrink-0"
              :class="
                row.isYes
                  ? 'bg-n-teal-3 text-n-teal-11'
                  : 'bg-n-ruby-3 text-n-ruby-11'
              "
            >
              {{ row.answer }}
            </span>
            <AiAuditScore v-else :score="row.score" />
          </li>
        </ul>
      </section>

      <section class="flex flex-col gap-2">
        <h2 class="m-0 text-sm font-medium text-n-slate-12">
          {{ t('ACTIVITY_LOG.RATING.DETAILS') }}
        </h2>
        <dl
          class="grid grid-cols-1 p-4 m-0 border gap-x-6 gap-y-3 rounded-xl sm:grid-cols-2 border-n-weak"
          data-testid="rating-details"
        >
          <div
            v-for="row in details"
            :key="row.label"
            class="flex flex-col min-w-0 gap-0.5"
          >
            <dt class="text-xs font-normal text-n-slate-11">{{ row.label }}</dt>
            <dd class="m-0 text-sm break-words text-n-slate-12">
              {{ row.text }}
            </dd>
          </div>
        </dl>
      </section>
    </template>
  </CrmPageLayout>
</template>
