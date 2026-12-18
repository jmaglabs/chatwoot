<script setup>
import { computed } from 'vue';
import { dynamicTime } from 'shared/helpers/timeHelper';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';

const props = defineProps({
  time: { type: [Number, String], required: true },
});

const exactTimestamp = useExactTimestamp();
const text = computed(() => dynamicTime(props.time));
</script>

<template>
  <span v-tooltip.top="{ content: exactTimestamp(time), delay: { show: 500 } }">
    {{ text }}
  </span>
</template>
