<script setup>
// A titled block of the sidebar (Service, CRM, AI agent, Channels,
// Analysis). Expanded sidebar: a small header that folds the block.
// Icon-only sidebar: a thin line between blocks, items always visible.
import { useSidebarContext } from './provider';

defineProps({
  name: { type: String, required: true },
  label: { type: String, required: true },
  isFolded: { type: Boolean, default: false },
});

const emit = defineEmits(['toggle']);

const { isCollapsed } = useSidebarContext();
</script>

<template>
  <li class="grid gap-1 min-w-0" :data-sidebar-section="name">
    <div
      v-if="isCollapsed"
      role="separator"
      class="w-6 h-px mx-auto my-1 bg-n-weak"
    />
    <button
      v-else
      type="button"
      class="flex items-center justify-between w-full h-6 gap-2 px-1.5 mt-1 text-xs font-medium rounded-md text-n-slate-10 hover:text-n-slate-12 hover:bg-n-alpha-1"
      :aria-expanded="!isFolded"
      @click="emit('toggle', name)"
    >
      <span class="truncate">{{ label }}</span>
      <span
        class="flex-shrink-0 size-3"
        :class="isFolded ? 'i-lucide-chevron-right' : 'i-lucide-chevron-down'"
      />
    </button>
    <ul
      v-show="isCollapsed || !isFolded"
      class="flex flex-col gap-1 m-0 list-none min-w-0"
      :class="{ 'items-center': isCollapsed }"
    >
      <slot />
    </ul>
  </li>
</template>
