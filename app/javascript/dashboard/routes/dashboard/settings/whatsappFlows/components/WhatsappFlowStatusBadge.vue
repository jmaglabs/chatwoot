<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

// Published is green; draft and limited are pending (amber); blocked is a
// failure (red); deprecated is neutral.
const props = defineProps({
  status: {
    type: String,
    default: 'DRAFT',
  },
});

const { t } = useI18n();

const COLORS = {
  PUBLISHED: 'bg-n-teal-3 text-n-teal-11',
  DRAFT: 'bg-n-amber-3 text-n-amber-11',
  THROTTLED: 'bg-n-amber-3 text-n-amber-11',
  BLOCKED: 'bg-n-ruby-3 text-n-ruby-11',
  DEPRECATED: 'bg-n-slate-3 text-n-slate-11',
};

const colorClass = computed(() => COLORS[props.status] || COLORS.DEPRECATED);
const label = computed(() =>
  t(`WHATSAPP_FLOWS.STATUS.${props.status}`, props.status)
);
</script>

<template>
  <span
    class="inline-flex px-2 py-0.5 text-xs font-medium rounded-md whitespace-nowrap"
    :class="colorClass"
    data-test-id="flow-status"
  >
    {{ label }}
  </span>
</template>
