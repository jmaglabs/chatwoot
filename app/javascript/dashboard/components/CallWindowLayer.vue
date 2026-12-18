<script setup>
import { useOpenDialogs } from 'dashboard/composables/useOpenDialogs';

// Keeps the ringing popup visible and clickable while a window is open: it
// moves into that window, the only place the browser still accepts clicks.
const { topDialog } = useOpenDialogs();
</script>

<template>
  <Teleport :to="topDialog || 'body'" :disabled="!topDialog">
    <div
      data-call-layer
      class="flex flex-col-reverse items-end gap-2 empty:hidden"
      :class="
        topDialog
          ? 'fixed z-[60] bottom-4 ltr:right-4 rtl:left-4 pointer-events-none text-start [&>*]:pointer-events-auto'
          : ''
      "
    >
      <slot />
    </div>
  </Teleport>
</template>
