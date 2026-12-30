<script setup>
// The two times of one opening: { opens, closes }, as "09:00".
import { useI18n } from 'vue-i18n';
import { endsNextDay, isWholeDay } from '../details';

defineProps({
  // The day it is about, for who does not see the row.
  day: { type: String, required: true },
});
const row = defineModel({ type: Object, required: true });

const { t } = useI18n();

const change = (edge, event) => {
  // An empty box is a time half typed.
  if (event.target.value)
    row.value = { ...row.value, [edge]: event.target.value };
};
const fieldClass =
  '!px-1.5 !mb-0 !h-9 w-full min-w-0 text-sm rounded-lg border-0 outline outline-1 -outline-offset-1 outline-n-weak bg-n-alpha-black2 text-n-slate-12 focus:outline-n-brand disabled:opacity-50 dark:[color-scheme:dark] [&::-webkit-calendar-picker-indicator]:ms-0';
</script>

<template>
  <div class="flex flex-wrap items-center min-w-0 gap-x-3 gap-y-1">
    <div
      class="grid items-center w-[17rem] max-w-full gap-1 grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)]"
    >
      <input
        type="time"
        required
        :aria-label="t('GOOGLE_BUSINESS.DETAILS.HOURS.OPENS', { day })"
        :value="row.opens"
        :class="fieldClass"
        data-testid="opens"
        @change="change('opens', $event)"
      />
      <span class="text-sm text-n-slate-11" aria-hidden="true">-</span>
      <input
        type="time"
        required
        :aria-label="t('GOOGLE_BUSINESS.DETAILS.HOURS.CLOSES', { day })"
        :value="row.closes"
        :class="fieldClass"
        data-testid="closes"
        @change="change('closes', $event)"
      />
    </div>
    <span v-if="isWholeDay(row)" class="text-xs text-n-slate-11">
      {{ t('GOOGLE_BUSINESS.DETAILS.HOURS.WHOLE_DAY') }}
    </span>
    <span v-else-if="endsNextDay(row)" class="text-xs text-n-slate-11">
      {{ t('GOOGLE_BUSINESS.DETAILS.HOURS.NEXT_DAY') }}
    </span>
  </div>
</template>
