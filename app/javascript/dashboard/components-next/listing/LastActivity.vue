<script setup>
import { computed } from 'vue';
import { useLocale } from 'shared/composables/useLocale';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';
import { relativeTime } from './relativeTime';

const props = defineProps({
  time: { type: Number, required: true },
});

const exactTimestamp = useExactTimestamp();
const { resolvedLocale } = useLocale();
const text = computed(() => relativeTime(props.time, resolvedLocale.value));
</script>

<template>
  <span v-tooltip.top="{ content: exactTimestamp(time), delay: { show: 500 } }">
    {{ text }}
  </span>
</template>
