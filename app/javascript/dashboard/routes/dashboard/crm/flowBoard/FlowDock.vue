<script setup>
import Button from 'dashboard/components-next/button/Button.vue';

// The form of a block (or of the start), docked beside the board.
defineProps({
  title: { type: String, required: true },
  doneLabel: { type: String, required: true },
  // Without it there is no delete button.
  deleteLabel: { type: String, default: '' },
});
const emit = defineEmits(['close', 'remove']);
</script>

<template>
  <aside
    class="flex flex-col flex-shrink-0 w-[24rem] max-w-[50%] min-h-0 border-e border-n-weak bg-n-solid-1"
    :aria-label="title"
    data-test="canvas-panel"
  >
    <header
      class="flex items-center justify-between gap-2 px-4 py-3 border-b border-n-weak"
    >
      <h2 class="mb-0 text-sm font-medium truncate text-n-slate-12">
        {{ title }}
      </h2>
      <Button
        icon="i-lucide-x"
        size="sm"
        color="slate"
        variant="ghost"
        type="button"
        :aria-label="doneLabel"
        @click="emit('close')"
      />
    </header>
    <div class="flex flex-col flex-1 min-h-0 gap-4 p-4 overflow-y-auto">
      <slot />
    </div>
    <footer
      class="flex items-center justify-between gap-2 px-4 py-3 border-t border-n-weak"
    >
      <Button
        v-if="deleteLabel"
        :label="deleteLabel"
        icon="i-lucide-trash-2"
        size="sm"
        color="slate"
        variant="ghost"
        type="button"
        @click="emit('remove')"
      />
      <Button
        :label="doneLabel"
        size="sm"
        type="button"
        class="ms-auto"
        @click="emit('close')"
      />
    </footer>
  </aside>
</template>
