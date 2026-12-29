<script setup>
// A compact picker of the Atendimento toolbar ("Espera", "Atendente",
// "Time", "Caixa"),
// drawn like the "Tipo" one: a label and a native select inside one pill, so
// it never wraps on a 320px phone. value '' means "all".
defineProps({
  label: { type: String, required: true },
  value: { type: String, default: '' },
  allLabel: { type: String, required: true },
  options: { type: Array, default: () => [] },
});

const emit = defineEmits(['change']);

// data-testid and the like go to the select.
defineOptions({ inheritAttrs: false });
</script>

<template>
  <label
    class="relative inline-flex items-center h-8 max-w-full min-w-0 gap-1 mb-0 text-sm rounded-lg ps-3 bg-n-alpha-2 text-n-slate-11 hover:bg-n-alpha-3 focus-within:outline focus-within:outline-1 focus-within:outline-n-brand"
  >
    <span class="shrink-0">{{ label }}</span>
    <select
      v-bind="$attrs"
      :value="value"
      :aria-label="label"
      class="!w-auto min-w-0 max-w-full !h-8 !p-0 ltr:!pr-8 rtl:!pl-8 !m-0 !border-0 !rounded-lg !bg-transparent !bg-none !shadow-none !outline-none appearance-none text-sm font-medium text-n-slate-12 cursor-pointer"
      @change="emit('change', $event.target.value)"
    >
      <option value="">{{ allLabel }}</option>
      <option
        v-for="option in options"
        :key="option.id"
        :value="String(option.id)"
      >
        {{ option.name }}
      </option>
    </select>
    <span
      aria-hidden="true"
      class="absolute pointer-events-none i-lucide-chevron-down size-4 end-2.5 text-n-slate-11"
    />
  </label>
</template>
