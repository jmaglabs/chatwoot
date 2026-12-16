<script setup>
// Empty list message in the native settings style (SettingsLayout
// "no records"), with an icon tile and an optional hint.
defineProps({
  icon: { type: String, default: 'i-lucide-inbox' },
  title: { type: String, required: true },
  hint: { type: String, default: '' },
});
</script>

<template>
  <div
    class="flex flex-col items-center justify-center gap-3 px-4 py-20 text-center"
  >
    <span
      class="flex items-center justify-center rounded-xl size-12 bg-n-alpha-2 outline outline-1 -outline-offset-1 outline-n-container"
    >
      <span :class="icon" class="size-6 text-n-slate-11" />
    </span>
    <p class="mb-0 text-base font-medium text-n-slate-12">{{ title }}</p>
    <p v-if="hint" class="max-w-md mb-0 text-body-main text-n-slate-11">
      {{ hint }}
    </p>
    <slot />
  </div>
</template>
