<script setup>
// A report split by inbox, person, stage...: one row per item, with its
// numbers in a grid that fits a phone screen.
// row: { key, title, subtitle?, metrics: [{ key, label, value }] }
defineProps({
  title: { type: String, required: true },
  rows: { type: Array, required: true },
  emptyText: { type: String, default: '' },
  note: { type: String, default: '' },
});
</script>

<template>
  <section class="flex flex-col min-w-0 gap-2">
    <h2 class="mb-0 text-base font-medium break-words text-n-slate-12">
      {{ title }}
    </h2>
    <ul v-if="rows.length" class="flex flex-col gap-2 p-0 m-0 list-none">
      <li
        v-for="row in rows"
        :key="row.key"
        class="flex gap-3 p-3 rounded-xl sm:flex-row sm:items-center bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
        :class="row.metrics.length === 1 ? 'flex-row items-center' : 'flex-col'"
        data-testid="breakdown-row"
      >
        <div class="flex flex-col flex-1 min-w-0 gap-0.5">
          <span class="font-medium break-words text-n-slate-12">
            {{ row.title }}
          </span>
          <span
            v-if="row.subtitle"
            class="text-xs text-n-slate-11 [overflow-wrap:anywhere]"
          >
            {{ row.subtitle }}
          </span>
        </div>
        <!-- Two columns on phones: four short columns at 320 px broke
             words like "Recebidos" in the middle. A single number stays on
             the side of the title, right-aligned. -->
        <dl v-if="row.metrics.length === 1" class="flex-shrink-0 m-0 text-end">
          <div class="flex flex-col">
            <dt class="text-xs text-n-slate-11">
              {{ row.metrics[0].label }}
            </dt>
            <dd class="m-0 font-medium tabular-nums text-n-slate-12">
              {{ row.metrics[0].value }}
            </dd>
          </div>
        </dl>
        <dl
          v-else
          class="grid flex-shrink-0 grid-cols-2 gap-3 m-0 sm:w-96 sm:grid-cols-[repeat(var(--metric-cols),minmax(0,1fr))]"
          :style="{ '--metric-cols': row.metrics.length }"
        >
          <div
            v-for="metric in row.metrics"
            :key="metric.key"
            class="flex flex-col min-w-0"
          >
            <dt class="text-xs break-words text-n-slate-11">
              {{ metric.label }}
            </dt>
            <dd class="m-0 font-medium tabular-nums text-n-slate-12">
              {{ metric.value }}
            </dd>
          </div>
        </dl>
      </li>
    </ul>
    <p v-else-if="emptyText" class="mb-0 text-sm text-n-slate-11">
      {{ emptyText }}
    </p>
    <p v-if="note && rows.length" class="mb-0 text-xs text-n-slate-11">
      {{ note }}
    </p>
  </section>
</template>
