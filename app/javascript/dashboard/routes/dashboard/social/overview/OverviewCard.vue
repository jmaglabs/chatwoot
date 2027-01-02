<script setup>
// A card of the overview: what it shows, one line on what to take from it
// and the content.
defineProps({
  title: { type: String, required: true },
  note: { type: String, default: '' },
});
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-3 p-4 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
  >
    <header class="flex flex-col min-w-0 gap-1">
      <h4 class="m-0 text-sm font-medium break-words text-n-slate-12">
        {{ title }}
      </h4>
      <p v-if="note" class="m-0 text-xs break-words text-n-slate-11">
        {{ note }}
      </p>
    </header>
    <slot />
  </section>
</template>
