<script setup>
import { computed } from 'vue';
import { useLeadMark } from 'dashboard/composables/useLeadMark';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { LEAD_STYLES } from './lead';

// Situation or temperature of a lead, always with its icon and its name.
const props = defineProps({
  field: { type: String, required: true }, // status or temperature
  value: { type: String, default: '' },
});

const { valueText } = useLeadMark();

const key = computed(() => props.value || 'none');
const style = computed(() => LEAD_STYLES[props.field][key.value]);
</script>

<template>
  <span
    v-if="style"
    class="inline-flex items-center gap-1 px-2 py-0.5 text-xs font-medium rounded-full whitespace-nowrap"
    :class="style.badge"
    :data-testid="`lead-${field}-badge`"
  >
    <Icon :icon="style.icon" class="size-3 shrink-0" />
    {{ valueText(field, key) }}
  </span>
</template>
