<script setup>
// The tabs of an AI page whose open tab is in the address (?aba=).
// Not the shared TabBar: its fixed height cuts or pushes the long pt-BR names
// off a 320px screen. Here each name may wrap.
defineProps({
  tabs: { type: Array, required: true },
  active: { type: String, required: true },
  testidPrefix: { type: String, required: true },
});
const emit = defineEmits(['select']);
</script>

<template>
  <div
    role="tablist"
    class="grid w-full grid-cols-2 gap-1 p-0.5 rounded-lg sm:w-auto bg-n-alpha-1 dark:bg-n-solid-1"
  >
    <button
      v-for="tab in tabs"
      :key="tab.key"
      type="button"
      role="tab"
      :aria-selected="tab.key === active"
      :data-testid="`${testidPrefix}-${tab.key}`"
      class="px-3 py-1.5 text-sm leading-tight text-center break-words rounded-md border-0 outline outline-1 transition-colors duration-200 hover:text-n-brand"
      :class="
        tab.key === active
          ? 'bg-n-solid-active text-n-blue-11 shadow-sm outline-n-container'
          : 'bg-transparent text-n-slate-10 outline-transparent'
      "
      @click="emit('select', tab.key)"
    >
      {{ tab.label }}
    </button>
  </div>
</template>
