<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { dayText } from '../audit';

// The day of a report: the recent days with reviews, plus the one open.
const props = defineProps({
  days: { type: Array, default: () => [] },
  modelValue: { type: String, default: '' },
});
const emit = defineEmits(['update:modelValue']);

const { t, locale } = useI18n();

const options = computed(() =>
  [...new Set([props.modelValue, ...props.days].filter(Boolean))]
    .sort()
    .reverse()
    .map(value => ({
      value,
      label: dayText(value, locale.value, {
        weekday: 'short',
        day: '2-digit',
        month: '2-digit',
        year: 'numeric',
      }),
    }))
);
</script>

<template>
  <label
    class="flex flex-col w-full min-w-0 gap-1 text-xs sm:w-56 text-n-slate-11"
  >
    {{ t('CRM_AI_AUDIT.REPORT.DAY') }}
    <select
      data-testid="audit-day"
      :value="modelValue"
      class="w-full h-9 py-0 mb-0 text-sm border rounded-lg ltr:pr-6 rtl:pl-6 bg-n-alpha-black2 border-n-weak text-n-slate-12"
      @change="emit('update:modelValue', $event.target.value)"
    >
      <option
        v-for="option in options"
        :key="option.value"
        :value="option.value"
      >
        {{ option.label }}
      </option>
    </select>
  </label>
</template>
