<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import ActivityLogAPI from 'dashboard/api/activityLog';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';
import { dayText } from '../../crm/aiAgents/audit';
import { daysAgo, isoDay } from '../filters';
import { countedEvents, useActivityText } from '../useActivityText';
import ActivityRow from './ActivityRow.vue';

// Everything done by people and by the AI, newest first and by day.
const props = defineProps({
  // The filters, as the API takes them.
  params: { type: Object, required: true },
  filtered: { type: Boolean, default: false },
});
// The people and the AI agents to choose from in "Quem fez".
const emit = defineEmits(['authors']);

const { t, locale } = useI18n();
const { describe, loadNames } = useActivityText();
loadNames();

const events = ref([]);
const nextCursor = ref(null);
const isLoading = ref(false);
const hasError = ref(false);
let lastRequest = 0;

const load = async ({ more = false } = {}) => {
  lastRequest += 1;
  const request = lastRequest;
  isLoading.value = true;
  hasError.value = false;
  if (!more) {
    events.value = [];
    nextCursor.value = null;
  }
  try {
    const { data } = await ActivityLogAPI.list({
      ...props.params,
      ...(more && { cursor: nextCursor.value }),
    });
    if (request !== lastRequest) return;
    const known = new Set(events.value.map(({ id }) => id));
    events.value = [
      ...events.value,
      ...data.payload.filter(({ id }) => !known.has(id)),
    ];
    nextCursor.value = data.meta.next_cursor;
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

const dayName = day => {
  if (day === daysAgo(0)) return t('ACTIVITY_LOG.DAYS.TODAY');
  if (day === daysAgo(1)) return t('ACTIVITY_LOG.DAYS.YESTERDAY');
  return dayText(day, locale.value, {
    weekday: 'long',
    day: 'numeric',
    month: 'long',
    year: 'numeric',
  });
};

const days = computed(() => {
  const byDay = new Map();
  events.value.forEach(event => {
    const day = isoDay(new Date(event.at));
    byDay.set(day, [...(byDay.get(day) || []), event]);
  });
  return [...byDay].map(([day, list]) => ({
    day,
    name: dayName(day),
    items: countedEvents(list).map(describe),
  }));
});
</script>

<template>
  <div class="flex flex-col min-w-0 gap-4" :aria-busy="isLoading">
    <section
      v-for="{ day, name, items } in days"
      :key="day"
      class="flex flex-col min-w-0 gap-2"
      data-testid="activity-day"
    >
      <h2
        class="m-0 text-sm font-medium first-letter:uppercase text-n-slate-11"
      >
        {{ name }}
      </h2>
      <ul
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <ActivityRow v-for="item in items" :key="item.id" :item="item" />
      </ul>
    </section>

    <div v-if="isLoading" class="flex justify-center py-8">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      role="alert"
      class="flex flex-wrap items-center gap-3 text-sm text-n-ruby-11"
      data-testid="activity-error"
    >
      {{ t('ACTIVITY_LOG.LOAD_ERROR') }}
      <Button
        :label="t('ACTIVITY_LOG.RETRY')"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        @click="load({ more: Boolean(nextCursor) })"
      />
    </div>
    <div v-else-if="nextCursor" class="flex justify-center">
      <Button
        :label="t('ACTIVITY_LOG.LOAD_MORE')"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        data-testid="activity-more"
        @click="load({ more: true })"
      />
    </div>
    <p
      v-else-if="events.length"
      class="m-0 text-sm text-center text-n-slate-11"
      data-testid="activity-end"
    >
      {{ t('ACTIVITY_LOG.END') }}
    </p>
    <CrmEmptyState
      v-else
      icon="i-lucide-scroll-text"
      :title="
        filtered ? t('ACTIVITY_LOG.EMPTY_FILTERED') : t('ACTIVITY_LOG.EMPTY')
      "
      :hint="t('ACTIVITY_LOG.EMPTY_HINT')"
    />
  </div>
</template>
