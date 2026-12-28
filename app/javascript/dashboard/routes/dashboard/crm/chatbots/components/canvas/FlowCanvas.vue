<script setup>
import { computed, inject } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import FlowBoard from '../../../flowBoard/FlowBoard.vue';
import FlowBlockNode from './FlowBlockNode.vue';
import FlowStartNode from './FlowStartNode.vue';
import { useBlockText } from '../../composables/useBlockText';
import { blockExits } from '../../helpers/flow';
import { START_NODE, startPosition } from '../../helpers/layout';
import {
  BLOCK_EXITS,
  BLOCK_ICONS,
  BLOCK_TYPES,
  LIMITS,
} from '../../helpers/constants';

// The chatbot as a board (see FlowBoard). Lines are drawn, moved and removed
// there; the form of a block opens on the page ("edit").
const props = defineProps({
  // The block (or START_NODE) whose form is open.
  openId: { type: String, default: null },
  // The block the test is on.
  currentBlockId: { type: String, default: null },
  isTesting: { type: Boolean, default: false },
});
const emit = defineEmits(['edit', 'toggleTest']);
const { t } = useI18n();
const editor = inject('chatbotEditor');
const text = useBlockText(editor);

const blockIds = computed(
  () => new Set(editor.blocks.value.map(block => block.id))
);

const start = computed(() => {
  const { flow } = editor;
  return {
    position: startPosition(flow.value),
    ariaLabel: t('CRM_CHATBOTS.TRIGGERS.TITLE'),
    data: {
      triggers: flow.value.triggers,
      hasStart: Boolean(flow.value.start),
      isSelected: props.openId === START_NODE,
    },
  };
});

const boxes = computed(() =>
  editor.blocks.value.map((block, index) => ({
    id: block.id,
    position: block.position || { x: 0, y: 0 },
    ariaLabel: editor.blockName(block.id),
    data: {
      block,
      number: index + 1,
      isStart: editor.flow.value.start === block.id,
      isSelected: props.openId === block.id,
      isCurrent: props.currentBlockId === block.id,
    },
  }))
);

const exitName = (source, key) => {
  if (source === START_NODE) return t('CRM_CHATBOTS.EDITOR.START_HERE');
  const block = editor.blocks.value.find(item => item.id === source);
  return `${editor.blockName(source)}, ${text.exitLabel(block, key)}`;
};

const links = computed(() => {
  const list = [
    { source: START_NODE, key: 'start', target: editor.flow.value.start },
    ...editor.blocks.value.flatMap(block =>
      blockExits(block).map(exit => ({ source: block.id, ...exit }))
    ),
  ];
  return list
    .filter(({ target }) => target && blockIds.value.has(target))
    .map(link => ({
      ...link,
      label: `${exitName(link.source, link.key)} → ${editor.blockName(link.target)}`,
    }));
});

const kinds = computed(() =>
  BLOCK_TYPES.map(type => ({
    type,
    label: t(`CRM_CHATBOTS.BLOCKS.${type}`),
    icon: BLOCK_ICONS[type],
  }))
);

const addBlock = (type, from, position) => {
  let block;
  if (from) {
    block = editor.add(type, from.id === START_NODE ? null : from.id, {
      x: position.x,
      y: position.y - 20,
    });
    editor.connect(from.id, from.key, block.id);
  } else {
    // From the "+": next to the open block, following it when nothing did.
    const after = editor.blocks.value.find(item => item.id === props.openId);
    block = editor.add(type, after?.id || null);
    if (
      after &&
      (BLOCK_EXITS[after.type] || []).includes('next') &&
      !after.next
    ) {
      editor.connect(after.id, 'next', block.id);
    }
  }
  emit('edit', block.id);
};
</script>

<template>
  <FlowBoard
    board-id="chatbot-flow"
    text-scope="CRM_CHATBOTS.CANVAS"
    :start="start"
    :blocks="boxes"
    :links="links"
    :kinds="kinds"
    :add-label="t('CRM_CHATBOTS.EDITOR.ADD_BLOCK')"
    :can-add="editor.blocks.value.length < LIMITS.MAX_BLOCKS"
    :open-id="openId"
    :has-minimap="!isTesting"
    @edit="emit('edit', $event)"
    @connect="editor.connect"
    @remove="editor.remove"
    @move="editor.setPosition"
    @add="addBlock"
    @arrange="editor.arrange"
  >
    <template #start="nodeProps">
      <FlowStartNode v-bind="nodeProps" />
    </template>
    <template #block="nodeProps">
      <FlowBlockNode v-bind="nodeProps" />
    </template>
    <template #actions>
      <Button
        :label="t('CRM_CHATBOTS.CANVAS.TEST')"
        icon="i-lucide-message-circle"
        size="sm"
        color="slate"
        :variant="isTesting ? 'solid' : 'faded'"
        type="button"
        :aria-pressed="isTesting"
        data-test="canvas-test"
        @click="emit('toggleTest')"
      />
    </template>
  </FlowBoard>
</template>
