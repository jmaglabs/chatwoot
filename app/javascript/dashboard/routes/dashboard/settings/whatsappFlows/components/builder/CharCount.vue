<script setup>
import { computed } from 'vue';

// "12/20" next to an input; red when the text is longer than Meta allows.
// Long limits (body text) only show once the text gets close (`showFrom`).
const props = defineProps({
  value: { type: String, default: '' },
  max: { type: Number, default: null },
  showFrom: { type: Number, default: 0 },
});

const count = computed(() => String(props.value ?? '').length);
const visible = computed(
  () => Boolean(props.max) && count.value >= props.showFrom
);
const over = computed(() => Boolean(props.max) && count.value > props.max);
</script>

<template>
  <span
    v-if="visible"
    class="flex-shrink-0 text-xs tabular-nums"
    :class="over ? 'font-medium text-n-ruby-11' : 'text-n-slate-10'"
    data-test-id="flow-builder-char-count"
  >
    {{ count }}/{{ max }}
  </span>
</template>
