<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';
import AiAuditScore from '../../crm/aiAgents/components/AiAuditScore.vue';
import { dayText, scoreText } from '../../crm/aiAgents/audit';
import { ACTIVITY_LOG_ROUTES } from '../activityLog.routes';
import { useRatingWhy } from '../useRatingWhy';

// The ratings of conversations and calls, newest day first. Each one opens a
// page of its own.
const props = defineProps({
  // The filters, as the API takes them.
  params: { type: Object, required: true },
  // For a page without filters, its own words for an empty list.
  emptyTitle: { type: String, default: '' },
  emptyHint: { type: String, default: '' },
});
// authors: the people and the AI agents to choose from in "Quem atendeu".
const emit = defineEmits(['page', 'authors']);

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();
const whyUnrated = useRatingWhy();

const rows = ref([]);
const meta = ref({ count: 0, average: null, page: 1, pages: 0 });
const isLoading = ref(false);
const hasError = ref(false);
let lastRequest = 0;

const load = async () => {
  lastRequest += 1;
  const request = lastRequest;
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiAuditAPI.reviews(props.params);
    if (request !== lastRequest) return;
    rows.value = data.payload;
    meta.value = data.meta;
    if (data.meta.authors) emit('authors', data.meta.authors);
  } catch (error) {
    if (request === lastRequest) hasError.value = true;
  } finally {
    if (request === lastRequest) isLoading.value = false;
  }
};

watch(
  () => JSON.stringify(props.params),
  () => load(),
  { immediate: true }
);

const titleOf = row => {
  if (row.channel === 'call') return t('ACTIVITY_LOG.RATINGS.CALL');
  return row.conversation_id
    ? t('ACTIVITY_LOG.RATINGS.CONVERSATION', { id: row.conversation_id })
    : t('ACTIVITY_LOG.RATINGS.CONVERSATION_DELETED');
};

const handlerOf = row =>
  row.agent_name || (row.handled_by === 'ai' ? t('ACTIVITY_LOG.ACTOR.AI') : '');

const items = computed(() =>
  rows.value.map(row => ({
    id: row.id,
    score: row.score,
    icon: row.channel === 'call' ? 'i-lucide-phone' : 'i-lucide-message-circle',
    title: [titleOf(row), row.contact_name].filter(Boolean).join(' · '),
    details: [
      dayText(row.date, locale.value, { day: '2-digit', month: '2-digit' }),
      handlerOf(row),
      row.inbox_name,
    ]
      .filter(Boolean)
      .join(' · '),
    // Without a score, why.
    summary: row.summary || whyUnrated(row),
    to: accountScopedRoute(ACTIVITY_LOG_ROUTES.RATING, { reviewId: row.id }),
  }))
);
</script>

<template>
  <div class="flex flex-col min-w-0 gap-3" :aria-busy="isLoading">
    <div v-if="isLoading" class="flex justify-center py-8">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      role="alert"
      class="flex flex-wrap items-center gap-3 text-sm text-n-ruby-11"
      data-testid="ratings-error"
    >
      {{ t('ACTIVITY_LOG.RATINGS.LOAD_ERROR') }}
      <Button
        :label="t('ACTIVITY_LOG.RETRY')"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <CrmEmptyState
      v-else-if="!items.length"
      icon="i-lucide-star"
      :title="emptyTitle || t('ACTIVITY_LOG.RATINGS.EMPTY')"
      :hint="emptyHint || t('ACTIVITY_LOG.RATINGS.EMPTY_HINT')"
    />
    <template v-else>
      <p class="m-0 text-sm text-n-slate-11" data-testid="ratings-count">
        {{ t('ACTIVITY_LOG.RATINGS.COUNT', { n: meta.count }, meta.count) }}
        <template v-if="meta.average !== null">
          {{ '·' }}
          {{
            t('ACTIVITY_LOG.RATINGS.AVERAGE', {
              score: scoreText(meta.average, locale),
            })
          }}
        </template>
      </p>
      <ul
        class="flex flex-col m-0 overflow-hidden list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li v-for="item in items" :key="item.id">
          <RouterLink
            :to="item.to"
            class="flex items-start gap-3 px-4 py-3 hover:bg-n-alpha-1"
            data-testid="rating-row"
          >
            <span
              class="flex items-center justify-center rounded-lg size-8 shrink-0 bg-n-alpha-2 text-n-slate-11"
            >
              <span :class="item.icon" class="size-4" aria-hidden="true" />
            </span>
            <span class="flex flex-col flex-1 min-w-0 gap-0.5">
              <span class="text-sm font-medium break-words text-n-slate-12">
                {{ item.title }}
              </span>
              <span class="text-xs break-words text-n-slate-11">
                {{ item.details }}
              </span>
              <span
                v-if="item.summary"
                class="text-sm break-words text-n-slate-11"
              >
                {{ item.summary }}
              </span>
            </span>
            <AiAuditScore :score="item.score" />
          </RouterLink>
        </li>
      </ul>
      <div
        v-if="meta.pages > 1"
        class="flex flex-wrap items-center justify-center gap-3"
      >
        <Button
          :label="t('ACTIVITY_LOG.RATINGS.PREVIOUS')"
          :disabled="meta.page <= 1"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          data-testid="ratings-previous"
          @click="emit('page', meta.page - 1)"
        />
        <span class="text-sm text-n-slate-11">
          {{
            t('ACTIVITY_LOG.RATINGS.PAGE', {
              page: meta.page,
              pages: meta.pages,
            })
          }}
        </span>
        <Button
          :label="t('ACTIVITY_LOG.RATINGS.NEXT')"
          :disabled="meta.page >= meta.pages"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          data-testid="ratings-next"
          @click="emit('page', meta.page + 1)"
        />
      </div>
    </template>
  </div>
</template>
