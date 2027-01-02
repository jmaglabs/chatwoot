<script setup>
// A few amounts side by side, each as a thin bar against the largest one:
// the reviews by rating, who answered, the automations that ran the most.
// The panel has a list of rows with numbers, but none with bars.
//   items: [{ key, label, value, text (the number as shown), to (its page) }]
import { computed } from 'vue';
import { RouterLink } from 'vue-router';

const props = defineProps({
  items: { type: Array, required: true },
  tone: { type: String, default: 'blue' },
});

const TONES = {
  blue: 'bg-n-blue-9',
  amber: 'bg-n-amber-9',
  teal: 'bg-n-teal-9',
  iris: 'bg-n-iris-9',
};
// A small amount still shows a sliver.
const SMALLEST = 2;

const largest = computed(() =>
  Math.max(0, ...props.items.map(item => item.value || 0))
);
const widthOf = value => {
  if (!value || !largest.value) return '0%';
  return `${Math.max((value / largest.value) * 100, SMALLEST)}%`;
};
</script>

<template>
  <ul class="flex flex-col gap-3 p-0 m-0 list-none">
    <li
      v-for="item in items"
      :key="item.key"
      class="flex flex-col min-w-0 gap-1"
      :data-bar="item.key"
    >
      <span class="flex items-baseline justify-between min-w-0 gap-3 text-sm">
        <RouterLink
          v-if="item.to"
          :to="item.to"
          class="min-w-0 break-words text-n-slate-12 hover:underline"
        >
          {{ item.label }}
        </RouterLink>
        <span v-else class="min-w-0 break-words text-n-slate-12">
          {{ item.label }}
        </span>
        <span class="flex-shrink-0 font-medium tabular-nums text-n-slate-12">
          {{ item.text ?? item.value }}
        </span>
      </span>
      <span class="block h-2 rounded-e bg-n-alpha-2" aria-hidden="true">
        <span
          class="block h-full rounded-e"
          :class="TONES[tone]"
          :style="{ width: widthOf(item.value) }"
        />
      </span>
    </li>
  </ul>
</template>
