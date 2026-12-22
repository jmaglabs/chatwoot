<script setup>
import { useNumberFormatter } from 'shared/composables/useNumberFormatter';

// Quick filter at the top of a list. tabs: [{ value, label, hint, count }]
defineProps({
  tabs: { type: Array, required: true },
  label: { type: String, required: true },
});

const active = defineModel({ type: String, default: '' });

const { formatFullNumber } = useNumberFormatter();
</script>

<template>
  <!-- One line that scrolls on phones, so the list keeps its room. -->
  <div
    role="group"
    :aria-label="label"
    class="flex gap-1.5 p-0.5 -m-0.5 overflow-x-auto no-scrollbar sm:flex-wrap"
  >
    <button
      v-for="tab in tabs"
      :key="tab.value"
      v-tooltip="tab.hint"
      type="button"
      class="h-8 px-3 shrink-0 text-sm rounded-lg outline outline-1 -outline-offset-1 focus-visible:outline-2 focus-visible:outline-n-brand"
      :class="
        active === tab.value
          ? 'bg-n-blue-3 text-n-blue-11 outline-n-blue-6 font-medium'
          : 'text-n-slate-11 outline-n-weak hover:bg-n-alpha-2'
      "
      :aria-pressed="active === tab.value"
      @click="active = tab.value"
    >
      {{ tab.label }}
      <span v-if="tab.count !== undefined" class="tabular-nums ms-1">
        {{ formatFullNumber(tab.count) }}
      </span>
    </button>
  </div>
</template>
