<script setup>
import { ref } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// The "add" button under the list of blocks, with the kinds to pick from.
defineProps({
  label: { type: String, required: true },
  // [{ type, label, icon }]
  kinds: { type: Array, required: true },
});
const emit = defineEmits(['add']);
const isOpen = ref(false);

const add = type => {
  isOpen.value = false;
  emit('add', type);
};
</script>

<template>
  <div class="flex flex-col gap-2">
    <Button
      :label="label"
      icon="i-lucide-plus"
      size="sm"
      color="slate"
      variant="faded"
      type="button"
      class="self-start"
      :aria-expanded="isOpen"
      data-test="add-block"
      @click="isOpen = !isOpen"
    />
    <div
      v-if="isOpen"
      class="grid grid-cols-2 gap-2 sm:grid-cols-5"
      data-test="block-types"
    >
      <button
        v-for="kind in kinds"
        :key="kind.type"
        type="button"
        class="flex flex-col items-center gap-1 p-3 text-xs border rounded-lg border-n-weak hover:bg-n-alpha-1 text-n-slate-12"
        :data-test="`add-${kind.type}`"
        @click="add(kind.type)"
      >
        <Icon :icon="kind.icon" class="size-5 text-n-slate-11" />
        {{ kind.label }}
      </button>
    </div>
  </div>
</template>
