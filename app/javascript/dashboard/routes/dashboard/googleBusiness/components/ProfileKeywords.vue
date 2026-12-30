<script setup>
// What people searched on Google when the profile showed up.
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { useNumberFormatter } from 'shared/composables/useNumberFormatter';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';

import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import { formatReportDate } from '../../settings/reports/helpers/reportDates';
import { errorText } from '../../instagramComments/errors';

const props = defineProps({
  profileId: { type: Number, required: true },
});

const { t, locale } = useI18n();
const { formatFullNumber } = useNumberFormatter();
const { run, isPending } = useAbortableRequest();

const found = ref(null);
const loadError = ref('');

const month = date =>
  formatReportDate(new Date(`${date}T12:00:00`), locale.value, 'monthYear');
const dates = computed(() =>
  t('GOOGLE_BUSINESS.NUMBERS.KEYWORDS.DATES', {
    from: month(found.value.from),
    to: month(found.value.to),
  })
);
const countOf = ({ count, below }) =>
  below
    ? t('GOOGLE_BUSINESS.NUMBERS.KEYWORDS.BELOW', {
        count: formatFullNumber(count),
      })
    : formatFullNumber(count);

const load = async () => {
  loadError.value = '';
  try {
    const response = await run(signal =>
      GoogleBusinessAPI.getKeywords(props.profileId, { signal })
    );
    if (response) found.value = response.data;
  } catch (error) {
    loadError.value = errorText(
      error,
      t('GOOGLE_BUSINESS.NUMBERS.KEYWORDS.LOAD_ERROR')
    );
  }
};
onMounted(load);
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-3 p-4 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
    data-testid="google-keywords"
  >
    <div class="flex flex-col gap-1">
      <h2 class="mb-0 text-base font-medium text-n-slate-12">
        {{ t('GOOGLE_BUSINESS.NUMBERS.KEYWORDS.TITLE') }}
      </h2>
      <p v-if="found" class="mb-0 text-xs text-n-slate-11">{{ dates }}</p>
    </div>
    <ListingState
      v-if="!found?.keywords.length"
      :is-loading="isPending"
      :error="loadError"
      :message="t('GOOGLE_BUSINESS.NUMBERS.KEYWORDS.EMPTY')"
      @retry="load"
    />
    <ol v-else class="p-0 m-0 list-none divide-y divide-n-weak">
      <li
        v-for="word in found.keywords"
        :key="word.term"
        class="flex items-baseline justify-between gap-4 py-2 text-sm"
        data-testid="google-keyword"
      >
        <span class="min-w-0 text-n-slate-12 [overflow-wrap:anywhere]">
          {{ word.term }}
        </span>
        <span class="shrink-0 text-n-slate-11 tabular-nums">
          {{ countOf(word) }}
        </span>
      </li>
    </ol>
  </section>
</template>
