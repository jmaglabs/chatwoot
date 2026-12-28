<script setup>
import { useId } from 'vue';

// One choice among a few, each with its explanation.
defineProps({
  label: { type: String, required: true },
  // [{ value, label, hint }]
  options: { type: Array, required: true },
});

const modelValue = defineModel({
  type: [String, Boolean],
  default: null,
});
const name = useId();
</script>

<template>
  <fieldset class="flex flex-col gap-2 p-0 m-0 border-0">
    <legend class="p-0 mb-2 text-sm font-medium text-n-slate-12">
      {{ label }}
    </legend>
    <label
      v-for="option in options"
      :key="String(option.value)"
      class="flex items-start gap-3 p-3 border cursor-pointer rounded-xl has-[:focus-visible]:ring-2 has-[:focus-visible]:ring-n-brand"
      :class="
        option.value === modelValue
          ? 'border-n-brand bg-n-alpha-2'
          : 'border-n-weak'
      "
    >
      <input
        v-model="modelValue"
        type="radio"
        class="m-0 mt-1 shrink-0"
        :name="name"
        :value="option.value"
      />
      <span class="flex flex-col flex-1 min-w-0 gap-0.5">
        <span class="text-sm break-words text-n-slate-12">
          {{ option.label }}
        </span>
        <span v-if="option.hint" class="text-xs break-words text-n-slate-11">
          {{ option.hint }}
        </span>
      </span>
    </label>
  </fieldset>
</template>
