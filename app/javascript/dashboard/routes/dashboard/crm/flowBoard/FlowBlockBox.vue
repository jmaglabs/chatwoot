<script setup>
import { computed } from 'vue';
import { Handle, Position } from '@vue-flow/core';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// One block on the board. A line comes in on the left; each exit has its own
// point on the right to pull a line from. The texts come ready from the page.
const props = defineProps({
  id: { type: String, required: true },
  icon: { type: String, required: true },
  title: { type: String, required: true },
  // [{ label, class }]
  badges: { type: Array, default: () => [] },
  summary: { type: String, default: '' },
  // Shown in amber: the flow can be saved with it.
  warnings: { type: Array, default: () => [] },
  // Shown in red, with the frame.
  problems: { type: Array, default: () => [] },
  // [{ key, target, label, emptyLabel, title }]
  exits: { type: Array, default: () => [] },
  isSelected: { type: Boolean, default: false },
  isCurrent: { type: Boolean, default: false },
  isReadOnly: { type: Boolean, default: false },
  duplicateLabel: { type: String, required: true },
  deleteLabel: { type: String, required: true },
});
const emit = defineEmits(['duplicate', 'remove']);

const frameClass = computed(() => {
  if (props.problems.length) return 'border-n-ruby-8';
  if (props.isSelected) return 'border-n-blue-9 ring-2 ring-n-blue-9/20';
  if (props.isCurrent) return 'border-n-teal-9 ring-2 ring-n-teal-9/20';
  return 'border-n-weak';
});
</script>

<template>
  <article
    class="relative flex flex-col w-64 border shadow-sm group rounded-xl bg-n-solid-1"
    :class="frameClass"
    :data-block="id"
    data-test="flow-node"
  >
    <Handle
      id="in"
      type="target"
      :position="Position.Left"
      class="flow-handle"
    />
    <header class="flex items-start gap-2 p-3 pb-2">
      <span
        class="flex items-center justify-center flex-shrink-0 rounded-lg size-7 bg-n-alpha-2 text-n-slate-12"
      >
        <Icon :icon="icon" class="size-4" />
      </span>
      <span class="flex flex-col flex-1 min-w-0 gap-1">
        <span class="text-sm font-medium truncate text-n-slate-12">
          {{ title }}
        </span>
        <span v-if="badges.length" class="flex flex-wrap gap-1">
          <span
            v-for="badge in badges"
            :key="badge.label"
            class="px-2 py-0.5 text-xs rounded-full"
            :class="badge.class"
          >
            {{ badge.label }}
          </span>
        </span>
      </span>
      <span
        v-if="!isReadOnly"
        class="flex gap-0.5 transition-opacity opacity-0 nodrag group-hover:opacity-100 focus-within:opacity-100"
        :class="{ 'opacity-100': isSelected }"
      >
        <button
          type="button"
          class="flex items-center justify-center flex-shrink-0 p-0 rounded-md size-6 text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12"
          :aria-label="duplicateLabel"
          :title="duplicateLabel"
          data-test="node-duplicate"
          @click.stop="emit('duplicate')"
        >
          <Icon icon="i-lucide-copy" class="flex-shrink-0 size-3.5" />
        </button>
        <button
          type="button"
          class="flex items-center justify-center flex-shrink-0 p-0 rounded-md size-6 text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-ruby-11"
          :aria-label="deleteLabel"
          :title="deleteLabel"
          data-test="node-delete"
          @click.stop="emit('remove')"
        >
          <Icon icon="i-lucide-trash-2" class="flex-shrink-0 size-3.5" />
        </button>
      </span>
    </header>
    <div
      v-if="summary || warnings.length || problems.length"
      class="flex flex-col gap-2 px-3 pb-2 text-xs"
    >
      <p
        v-if="summary"
        class="m-0 text-xs break-words text-n-slate-11 line-clamp-3"
      >
        {{ summary }}
      </p>
      <p
        v-for="warning in warnings"
        :key="warning"
        class="m-0 text-xs text-n-amber-11"
        data-test="node-warning"
      >
        {{ warning }}
      </p>
      <ul
        v-if="problems.length"
        class="flex flex-col gap-0.5 m-0 list-none text-n-ruby-11"
        role="alert"
        data-test="node-problems"
      >
        <li v-for="problem in problems" :key="problem" class="line-clamp-2">
          {{ problem }}
        </li>
      </ul>
    </div>
    <ul
      v-if="exits.length"
      class="flex flex-col m-0 text-xs list-none border-t border-n-weak"
    >
      <li
        v-for="exit in exits"
        :key="exit.key"
        class="relative flex items-center justify-between min-w-0 gap-2 py-1.5 ps-3 pe-4"
        :title="exit.title"
        data-test="node-exit"
      >
        <span class="font-medium truncate text-n-slate-12">
          {{ exit.label }}
        </span>
        <span v-if="!exit.target" class="truncate text-n-slate-10">
          {{ exit.emptyLabel }}
        </span>
        <Handle
          :id="exit.key"
          type="source"
          :position="Position.Right"
          class="flow-handle"
          :class="{ 'flow-handle--empty': !exit.target }"
        />
      </li>
    </ul>
  </article>
</template>
