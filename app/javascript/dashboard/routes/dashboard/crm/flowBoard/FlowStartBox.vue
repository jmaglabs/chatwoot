<script setup>
import { Handle, Position } from '@vue-flow/core';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// Where a flow starts: what starts it, and one point to pull a line from to
// the first block.
defineProps({
  title: { type: String, required: true },
  lines: { type: Array, default: () => [] },
  // Shown in red.
  problems: { type: Array, default: () => [] },
  startLabel: { type: String, required: true },
  hasStart: { type: Boolean, default: false },
  isSelected: { type: Boolean, default: false },
});
</script>

<template>
  <article
    class="relative flex flex-col w-56 border shadow-sm rounded-xl bg-n-solid-1"
    :class="
      isSelected ? 'border-n-blue-9 ring-2 ring-n-blue-9/20' : 'border-n-teal-8'
    "
    data-test="flow-start"
  >
    <header class="flex items-center gap-2 p-3 pb-2">
      <span
        class="flex items-center justify-center flex-shrink-0 rounded-lg size-7 bg-n-teal-3 text-n-teal-11"
      >
        <Icon icon="i-lucide-zap" class="size-4" />
      </span>
      <span class="text-sm font-medium truncate text-n-slate-12">
        {{ title }}
      </span>
    </header>
    <ul class="flex flex-col gap-0.5 px-3 pb-2 m-0 text-xs list-none">
      <li
        v-for="(line, index) in lines"
        :key="index"
        class="break-words text-n-slate-11 line-clamp-2"
      >
        {{ line }}
      </li>
      <li v-for="problem in problems" :key="problem" class="text-n-ruby-11">
        {{ problem }}
      </li>
    </ul>
    <div
      class="relative flex items-center py-1.5 ps-3 pe-4 text-xs font-medium border-t border-n-weak text-n-slate-12"
    >
      {{ startLabel }}
      <Handle
        id="start"
        type="source"
        :position="Position.Right"
        class="flow-handle"
        :class="{ 'flow-handle--empty': !hasStart }"
      />
    </div>
  </article>
</template>
