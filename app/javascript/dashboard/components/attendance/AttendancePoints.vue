<script setup>
// What changes with the choice, before the person confirms it.
defineProps({
  points: { type: Array, required: true },
  isWarning: { type: Boolean, default: false },
});
</script>

<template>
  <ul
    data-testid="attendance-points"
    class="flex flex-col min-w-0 gap-2 p-3 m-0 text-sm list-none rounded-lg"
    :class="
      isWarning
        ? 'bg-n-amber-3 text-n-amber-12'
        : 'bg-n-alpha-2 text-n-slate-12'
    "
  >
    <li
      v-for="point in points"
      :key="point"
      class="flex items-start min-w-0 gap-2"
    >
      <span
        aria-hidden="true"
        class="size-4 mt-0.5 shrink-0"
        :class="
          isWarning
            ? 'i-lucide-triangle-alert text-n-amber-11'
            : 'i-lucide-info text-n-slate-11'
        "
      />
      <span class="min-w-0 break-words">{{ point }}</span>
    </li>
  </ul>
</template>
