<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { BaseEdge, EdgeLabelRenderer, getBezierPath } from '@vue-flow/core';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// A line from an exit to the next block. Once selected (a click on it), it
// shows a button that removes it.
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
});
const emit = defineEmits(['remove']);
// Vue Flow also passes the state of the line; it is not for the page.
defineOptions({ inheritAttrs: false });
const { t } = useI18n();

const path = computed(() =>
  getBezierPath({
    sourceX: props.sourceX,
    sourceY: props.sourceY,
    sourcePosition: props.sourcePosition,
    targetX: props.targetX,
    targetY: props.targetY,
    targetPosition: props.targetPosition,
  })
);
</script>

<template>
  <BaseEdge
    :id="id"
    :path="path[0]"
    :marker-end="markerEnd"
    class="chatbot-edge"
    :class="{ 'chatbot-edge--selected': selected }"
    :interaction-width="24"
  />
  <EdgeLabelRenderer>
    <button
      v-if="selected"
      type="button"
      class="absolute flex items-center justify-center p-0 border rounded-full shadow-sm pointer-events-auto nodrag nopan size-6 border-n-weak bg-n-solid-1 text-n-slate-11 hover:text-n-ruby-11"
      :style="{
        transform: `translate(-50%, -50%) translate(${path[1]}px, ${path[2]}px)`,
      }"
      :aria-label="t('CRM_CHATBOTS.CANVAS.REMOVE_LINK')"
      :title="t('CRM_CHATBOTS.CANVAS.REMOVE_LINK')"
      data-test="remove-link"
      @click.stop="emit('remove', id)"
    >
      <Icon icon="i-lucide-x" class="size-3.5" />
    </button>
  </EdgeLabelRenderer>
</template>
