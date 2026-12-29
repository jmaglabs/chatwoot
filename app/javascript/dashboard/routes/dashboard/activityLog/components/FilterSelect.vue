<script setup>
// One compact filter: the native picker of the phone, with its label kept for
// screen readers. Options may come in groups: [{ label, options }].
defineProps({
  modelValue: { type: String, default: '' },
  label: { type: String, required: true },
  options: { type: Array, required: true },
  groups: { type: Array, default: () => [] },
});
const emit = defineEmits(['update:modelValue']);
</script>

<template>
  <label
    class="relative flex items-center w-full h-9 min-w-0 mb-0 text-sm rounded-lg sm:inline-flex sm:w-auto sm:h-8 sm:max-w-full bg-n-alpha-2 hover:bg-n-alpha-3 focus-within:outline focus-within:outline-1 focus-within:outline-n-brand"
  >
    <select
      :value="modelValue"
      :aria-label="label"
      :title="label"
      class="!w-full sm:!w-auto min-w-0 !h-full !py-0 ltr:!pl-3 rtl:!pr-3 ltr:!pr-8 rtl:!pl-8 !m-0 !border-0 !rounded-lg !bg-transparent !bg-none !shadow-none !outline-none appearance-none text-sm font-medium text-n-slate-12 cursor-pointer"
      @change="emit('update:modelValue', $event.target.value)"
    >
      <option
        v-for="option in options"
        :key="option.value"
        :value="option.value"
      >
        {{ option.label }}
      </option>
      <template v-for="group in groups" :key="group.label">
        <optgroup v-if="group.options.length" :label="group.label">
          <option
            v-for="option in group.options"
            :key="option.value"
            :value="option.value"
          >
            {{ option.label }}
          </option>
        </optgroup>
      </template>
    </select>
    <span
      aria-hidden="true"
      class="absolute pointer-events-none i-lucide-chevron-down size-4 end-2.5 text-n-slate-11"
    />
  </label>
</template>
