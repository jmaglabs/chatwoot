<script setup>
import { nextTick, onBeforeUnmount, useTemplateRef, watch } from 'vue';
import { useResizeObserver } from '@vueuse/core';
import { useOpenDialogs } from 'dashboard/composables/useOpenDialogs';

// Distance of the popup from the bottom of the screen, plus the same gap above it.
const MARGINS = 32;

// Keeps the ringing popup visible and clickable while a window is open: it
// moves into that window, the only place the browser still accepts clicks.
const { topDialog } = useOpenDialogs();
const layerRef = useTemplateRef('layerRef');

const setSpace = (dialog, space) => {
  if (!dialog) return;
  dialog.style.setProperty('--call-space', `${space}px`);
  dialog.style.overflowY = space ? 'auto' : '';
};

// Gives the open window room at the end of its scroll, so the popup never
// hides its buttons. Each window turns --call-space into padding.
const reserveSpace = () => {
  const layer = layerRef.value?.getBoundingClientRect();
  const space = layer?.height ? Math.ceil(layer.height) + MARGINS : 0;
  document.documentElement.style.setProperty('--call-space', `${space}px`);

  const dialog = topDialog.value?.getBoundingClientRect();
  if (!dialog) return;
  const overlaps = layer.left < dialog.right && layer.right > dialog.left;
  setSpace(topDialog.value, overlaps ? space : 0);
};

useResizeObserver([layerRef, topDialog], reserveSpace);

watch(
  topDialog,
  async (dialog, previousDialog) => {
    setSpace(previousDialog, 0);
    await nextTick();
    // The top layer keeps it fixed to the screen even in windows with blur,
    // which would otherwise scroll it away with their content.
    if (dialog?.isConnected) layerRef.value?.showPopover?.();
  },
  { flush: 'post' }
);

onBeforeUnmount(() => {
  setSpace(topDialog.value, 0);
  document.documentElement.style.removeProperty('--call-space');
});
</script>

<template>
  <Teleport :to="topDialog || 'body'" :disabled="!topDialog">
    <div
      ref="layerRef"
      data-call-layer
      :popover="topDialog ? 'manual' : null"
      class="flex flex-col-reverse items-end gap-2 empty:hidden"
      :class="
        topDialog
          ? 'fixed z-[60] inset-auto bottom-4 ltr:right-4 rtl:left-4 m-0 p-0 border-0 overflow-visible bg-transparent text-inherit pointer-events-none text-start [&>*]:pointer-events-auto'
          : ''
      "
    >
      <slot />
    </div>
  </Teleport>
</template>
