<script setup>
import { computed } from 'vue';
import {
  BaseEdge,
  EdgeLabelRenderer,
  getBezierPath,
  getSmoothStepPath,
} from '@vue-flow/core';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// A line from an exit to the next block. Once selected (a click on it), it
// shows a button that removes it. A line that goes back is dashed and passes
// under the blocks, so it is seen whole.
const props = defineProps({
  id: { type: String, required: true },
  sourceX: { type: Number, required: true },
  sourceY: { type: Number, required: true },
  targetX: { type: Number, required: true },
  targetY: { type: Number, required: true },
  sourcePosition: { type: String, required: true },
  targetPosition: { type: String, required: true },
  selected: { type: Boolean, default: false },
  markerEnd: { type: String, default: undefined },
  // { dashed, removeLabel }; without the label the line stays.
  data: { type: Object, default: () => ({}) },
});
const emit = defineEmits(['remove']);
// Vue Flow also passes the state of the line; it is not for the page.
defineOptions({ inheritAttrs: false });

// From the point of an exit to below the box.
const UNDER_BOX = 76;

const path = computed(() => {
  const ends = {
    sourceX: props.sourceX,
    sourceY: props.sourceY,
    sourcePosition: props.sourcePosition,
    targetX: props.targetX,
    targetY: props.targetY,
    targetPosition: props.targetPosition,
  };
  if (!props.data.dashed) return getBezierPath(ends);
  return getSmoothStepPath({
    ...ends,
    borderRadius: 12,
    centerY: Math.max(props.sourceY, props.targetY) + UNDER_BOX,
  });
});
</script>

<template>
  <BaseEdge
    :id="id"
    :path="path[0]"
    :marker-end="markerEnd"
    class="flow-edge"
    :class="{
      'flow-edge--selected': selected,
      'flow-edge--dashed': data.dashed,
    }"
    :interaction-width="24"
  />
  <EdgeLabelRenderer>
    <button
      v-if="selected && data.removeLabel"
      type="button"
      class="absolute flex items-center justify-center p-0 border rounded-full shadow-sm pointer-events-auto nodrag nopan size-6 border-n-weak bg-n-solid-1 text-n-slate-11 hover:text-n-ruby-11"
      :style="{
        transform: `translate(-50%, -50%) translate(${path[1]}px, ${path[2]}px)`,
      }"
      :aria-label="data.removeLabel"
      :title="data.removeLabel"
      data-test="remove-link"
      @click.stop="emit('remove', id)"
    >
      <Icon icon="i-lucide-x" class="size-3.5" />
    </button>
  </EdgeLabelRenderer>
</template>
