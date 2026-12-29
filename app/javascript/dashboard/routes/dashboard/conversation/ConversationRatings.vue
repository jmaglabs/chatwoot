<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { ACTIVITY_LOG_ROUTES } from '../activityLog/activityLog.routes';
import { useRatingWhy } from '../activityLog/useRatingWhy';
import AiAuditScore from '../crm/aiAgents/components/AiAuditScore.vue';
import { dayText } from '../crm/aiAgents/audit';
import ConversationAiAnalysis from './ConversationAiAnalysis.vue';

// "Avaliações" of the contact panel: the scores the AI gave to this
// conversation and to its calls, newest first (each one opens its page), and
// below them the AI analysis of what is left to do. Without a score, why.
const props = defineProps({
  // Display id of the conversation, as in the address of the page.
  conversationId: { type: [Number, String], required: true },
});

const LISTED = 2;
const NOT_ALLOWED = [401, 403];

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();
const whyUnrated = useRatingWhy();
const currentRole = useMapGetter('getCurrentRole');
const isAdmin = computed(() => currentRole.value === 'administrator');

const rows = ref([]);
const unrated = ref(null);
const isLoading = ref(false);
// 'not_allowed' (the administrator does not share the scores) or 'load'.
const problem = ref('');
const showsAll = ref(false);
let lastRequest = 0;

const fetchRows = async score => {
  const { data } = await CrmAiAuditAPI.reviews({
    conversation_id: props.conversationId,
    score,
  });
  return data.payload;
};

const load = async () => {
  lastRequest += 1;
  const request = lastRequest;
  rows.value = [];
  unrated.value = null;
  showsAll.value = false;
  problem.value = '';
  isLoading.value = true;
  try {
    const rated = await fetchRows('rated');
    const [last = null] = rated.length ? [] : await fetchRows('unrated');
    if (request !== lastRequest) return;
    rows.value = rated;
    unrated.value = last;
  } catch (error) {
    if (request !== lastRequest) return;
    problem.value = NOT_ALLOWED.includes(error?.response?.status)
      ? 'not_allowed'
      : 'load';
  } finally {
    if (request === lastRequest) isLoading.value = false;
  }
};

watch(() => props.conversationId, load, { immediate: true });

const dayOf = row => dayText(row.date, locale.value);
const handlerOf = row =>
  row.agent_name || (row.handled_by === 'ai' ? t('ACTIVITY_LOG.ACTOR.AI') : '');

const items = computed(() =>
  (showsAll.value ? rows.value : rows.value.slice(0, LISTED)).map(row => ({
    id: row.id,
    score: row.score,
    summary: row.summary,
    details: [
      row.channel === 'call' && t('ACTIVITY_LOG.RATINGS.CALL'),
      dayOf(row),
      handlerOf(row),
    ]
      .filter(Boolean)
      .join(' · '),
    to: accountScopedRoute(ACTIVITY_LOG_ROUTES.RATING, { reviewId: row.id }),
  }))
);
const hidden = computed(() => rows.value.length - items.value.length);

const emptyText = computed(() => {
  if (problem.value === 'not_allowed') {
    return t('ACTIVITY_LOG.PANEL.NOT_SHARED');
  }
  if (unrated.value) {
    return t('ACTIVITY_LOG.PANEL.UNRATED', {
      day: dayOf(unrated.value),
      why: whyUnrated(unrated.value),
    });
  }
  return isAdmin.value
    ? t('ACTIVITY_LOG.PANEL.EMPTY')
    : t('ACTIVITY_LOG.PANEL.EMPTY_MINE');
});
</script>

<template>
  <div class="flex flex-col divide-y divide-n-weak">
    <section
      class="flex flex-col items-start min-w-0 gap-2 p-3"
      :aria-busy="isLoading"
      data-testid="conversation-ratings"
    >
      <Spinner v-if="isLoading" :size="16" class="text-n-slate-10" />
      <div
        v-else-if="problem === 'load'"
        role="alert"
        class="flex flex-wrap items-center gap-2 text-sm text-n-ruby-11"
      >
        {{ t('ACTIVITY_LOG.RATINGS.LOAD_ERROR') }}
        <Button
          :label="t('ACTIVITY_LOG.RETRY')"
          variant="faded"
          color="slate"
          size="xs"
          type="button"
          data-testid="conversation-ratings-retry"
          @click="load"
        />
      </div>
      <template v-else-if="!items.length">
        <p
          class="mb-0 text-sm break-words text-n-slate-11"
          data-testid="conversation-ratings-empty"
        >
          {{ emptyText }}
        </p>
        <p
          v-if="isAdmin && !unrated"
          class="mb-0 text-xs break-words text-n-slate-11"
        >
          {{ t('ACTIVITY_LOG.PANEL.EMPTY_HINT') }}
        </p>
      </template>
      <template v-else>
        <ul class="flex flex-col w-full gap-1 m-0 list-none">
          <li v-for="item in items" :key="item.id">
            <RouterLink
              :to="item.to"
              class="flex items-start gap-2 p-1.5 -mx-1.5 rounded-lg hover:bg-n-alpha-1"
              data-testid="conversation-rating"
            >
              <AiAuditScore :score="item.score" />
              <span class="flex flex-col flex-1 min-w-0 gap-0.5">
                <span class="text-xs break-words text-n-slate-11">
                  {{ item.details }}
                </span>
                <span
                  v-if="item.summary"
                  class="text-sm break-words text-n-slate-12"
                >
                  {{ item.summary }}
                </span>
              </span>
              <span
                class="i-lucide-chevron-right rtl:rotate-180 size-4 shrink-0 text-n-slate-10"
                aria-hidden="true"
              />
            </RouterLink>
          </li>
        </ul>
        <Button
          v-if="hidden"
          :label="t('ACTIVITY_LOG.PANEL.SHOW_ALL', { n: hidden }, hidden)"
          variant="link"
          size="xs"
          type="button"
          data-testid="conversation-ratings-all"
          @click="showsAll = true"
        />
      </template>
    </section>
    <ConversationAiAnalysis :conversation-id="conversationId" class="p-3" />
  </div>
</template>
