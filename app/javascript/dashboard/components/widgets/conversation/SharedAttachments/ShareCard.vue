<script setup>
// How the location or the contact will look, before it is sent.
defineProps({
  icon: { type: String, required: true },
  title: { type: String, required: true },
  lines: { type: Array, default: () => [] },
});
</script>

<template>
  <div
    class="flex items-start gap-3 p-3 min-w-0 rounded-xl border border-n-weak bg-n-alpha-1"
    data-test-id="share-preview"
  >
    <span
      class="grid rounded-lg size-8 shrink-0 place-content-center bg-n-alpha-2"
    >
      <span class="size-4 text-n-slate-11" :class="[icon]" aria-hidden="true" />
    </span>
    <div class="flex flex-col flex-1 gap-0.5 min-w-0">
      <span class="text-sm font-medium break-words text-n-slate-12">
        {{ title }}
      </span>
      <span
        v-for="line in lines"
        :key="line"
        class="text-sm [overflow-wrap:anywhere] text-n-slate-11"
      >
        {{ line }}
      </span>
      <slot />
    </div>
  </div>
</template>
