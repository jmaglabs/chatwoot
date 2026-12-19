<script setup>
import { computed, inject } from 'vue';
import Select from 'dashboard/components-next/select/Select.vue';

// Where an exit of a block goes: another block or, empty, what `emptyLabel`
// says (the AI or the team, or the end).
const props = defineProps({
  label: { type: String, required: true },
  blockId: { type: String, required: true },
  emptyLabel: { type: String, required: true },
});
const target = defineModel({ type: String, default: '' });
const editor = inject('chatbotEditor');

const options = computed(() =>
  editor.exitOptions(props.blockId, props.emptyLabel)
);
</script>

<template>
  <label class="flex flex-col gap-1 text-sm text-n-slate-12">
    {{ label }}
    <Select
      :model-value="target || ''"
      :options="options"
      class="max-w-full"
      data-test="exit-select"
      @update:model-value="target = $event"
    />
  </label>
</template>
