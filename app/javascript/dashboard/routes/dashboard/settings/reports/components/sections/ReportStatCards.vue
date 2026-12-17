<script setup>
defineProps({
  cards: { type: Array, required: true },
  columns: { type: String, default: 'sm:grid-cols-3' },
});

// Numbers at the top of a report, in the same cards as the CRM pages.
// card: { key, label, value, hint?, tone? }. Tone "danger" paints the value
// red (failures only) and "warning" amber (something still pending).
const TONES = { danger: 'text-n-ruby-11', warning: 'text-n-amber-11' };
</script>

<template>
  <dl class="grid grid-cols-2 gap-3 m-0" :class="columns">
    <div
      v-for="card in cards"
      :key="card.key"
      class="flex flex-col min-w-0 gap-1 p-3 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
      :data-testid="`stat-${card.key}`"
    >
      <dt class="text-sm break-words text-n-slate-11">{{ card.label }}</dt>
      <dd
        class="m-0 break-words text-heading-2 tabular-nums"
        :class="TONES[card.tone] || 'text-n-slate-12'"
      >
        {{ card.value }}
      </dd>
      <span v-if="card.hint" class="text-xs break-words text-n-slate-11">
        {{ card.hint }}
      </span>
    </div>
  </dl>
</template>
