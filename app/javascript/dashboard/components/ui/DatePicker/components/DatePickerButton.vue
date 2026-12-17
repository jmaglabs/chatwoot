<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { dateRanges } from '../helpers/DatePickerHelper';
import { isValid } from 'date-fns';
import { toIntlLocale } from 'dashboard/routes/dashboard/settings/reports/helpers/reportDates';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  selectedStartDate: Date,
  selectedEndDate: Date,
  selectedRange: {
    type: String,
    default: '',
  },
  showMonthNavigation: {
    type: Boolean,
    default: false,
  },
  canNavigateNext: {
    type: Boolean,
    default: false,
  },
  navigationLabel: {
    type: String,
    default: null,
  },
});

const emit = defineEmits(['open', 'navigateMonth']);

const { t, locale } = useI18n();

// The range follows the interface language ("10 – 17 de dez. de 2026" in
// pt_BR), not the English month names date-fns prints by default.
const formatDateRange = computed(() => {
  const startDate = props.selectedStartDate;
  const endDate = props.selectedEndDate;

  if (!isValid(startDate) || !isValid(endDate)) {
    return t('DATE_PICKER.DATE_RANGE_OPTIONS.TITLE');
  }

  return new Intl.DateTimeFormat(toIntlLocale(locale.value), {
    day: 'numeric',
    month: 'short',
    year: 'numeric',
  }).formatRange(startDate, endDate);
});

const activeDateRange = computed(
  () => dateRanges.find(range => range.value === props.selectedRange).label
);

const openDatePicker = () => {
  emit('open');
};
</script>

<template>
  <div class="inline-flex items-center max-w-full gap-1">
    <button
      class="inline-flex relative items-center rounded-lg gap-2 py-1.5 px-3 min-h-8 min-w-0 max-w-full text-start bg-n-alpha-2 hover:bg-n-alpha-1 active:bg-n-alpha-1"
      @click="openDatePicker"
    >
      <Icon
        icon="i-lucide-calendar-range"
        class="text-n-slate-11 size-3.5 flex-shrink-0"
      />
      <!-- On a phone the range drops below the label instead of widening the page. -->
      <span class="flex flex-wrap min-w-0 gap-x-2">
        <span class="text-sm font-medium break-words text-n-slate-12">
          {{ navigationLabel || $t(activeDateRange) }}
        </span>
        <span class="text-sm font-medium break-words text-n-slate-11">
          {{ formatDateRange }}
        </span>
      </span>
      <Icon
        icon="i-lucide-chevron-down"
        class="text-n-slate-12 size-4 flex-shrink-0"
      />
    </button>
    <NextButton
      v-if="showMonthNavigation"
      v-tooltip.top="$t('DATE_PICKER.PREVIOUS_PERIOD')"
      slate
      faded
      sm
      icon="i-lucide-chevron-left"
      class="rtl:rotate-180"
      @click="emit('navigateMonth', 'prev')"
    />
    <NextButton
      v-if="showMonthNavigation"
      v-tooltip.top="$t('DATE_PICKER.NEXT_PERIOD')"
      slate
      faded
      sm
      icon="i-lucide-chevron-right"
      class="rtl:rotate-180"
      :disabled="!canNavigateNext"
      @click="emit('navigateMonth', 'next')"
    />
  </div>
</template>
