<script setup>
import { computed, inject, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { onClickOutside } from '@vueuse/core';
import { MarkerType, Panel, VueFlow, useVueFlow } from '@vue-flow/core';
import { Background } from '@vue-flow/background';
import { MiniMap } from '@vue-flow/minimap';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import FlowBlockNode from './FlowBlockNode.vue';
import FlowEdge from './FlowEdge.vue';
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
import '@vue-flow/core/dist/style.css';
import '@vue-flow/minimap/dist/style.css';

// The flow as a board: blocks are boxes, each exit is a point on the right
// that a line goes from to the next block. Lines are drawn, moved and removed
// here; the form of a block opens on the page ("edit").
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

const FLOW_ID = 'chatbot-flow';
const {
  fitView,
  zoomIn,
  zoomOut,
  setViewport,
  setCenter,
  findNode,
  getNodes,
  viewport,
  dimensions,
  screenToFlowCoordinate,
  ariaLiveMessage,
} = useVueFlow(FLOW_ID);

const root = ref(null);
const menu = ref(null);
// The menu of block kinds: from the "+" button, or where a line was dropped.
const addMenu = ref(null);

const blockIds = computed(
  () => new Set(editor.blocks.value.map(block => block.id))
);

const nodes = computed(() => {
  const { flow } = editor;
  return [
    {
      id: START_NODE,
      type: 'start',
      position: startPosition(flow.value),
      draggable: false,
      deletable: false,
      ariaLabel: t('CRM_CHATBOTS.TRIGGERS.TITLE'),
      data: {
        triggers: flow.value.triggers,
        hasStart: Boolean(flow.value.start),
        isSelected: props.openId === START_NODE,
      },
    },
    ...editor.blocks.value.map((block, index) => ({
      id: block.id,
      type: 'block',
      position: block.position || { x: 0, y: 0 },
      ariaLabel: editor.blockName(block.id),
      data: {
        block,
        number: index + 1,
        isStart: flow.value.start === block.id,
        isSelected: props.openId === block.id,
        isCurrent: props.currentBlockId === block.id,
      },
    })),
  ];
});

const exitName = (source, key) => {
  if (source === START_NODE) return t('CRM_CHATBOTS.EDITOR.START_HERE');
  const block = editor.blocks.value.find(item => item.id === source);
  return `${editor.blockName(source)}, ${text.exitLabel(block, key)}`;
};

const line = (source, key, target) => ({
  id: `${source}:${key}`,
  ariaLabel: `${exitName(source, key)} → ${editor.blockName(target)}`,
  type: 'chatbot',
  source,
  sourceHandle: key,
  target,
  targetHandle: 'in',
  markerEnd: { type: MarkerType.ArrowClosed, width: 16, height: 16 },
});

const edges = computed(() => {
  const { start } = editor.flow.value;
  const list =
    start && blockIds.value.has(start)
      ? [line(START_NODE, 'start', start)]
      : [];
  editor.blocks.value.forEach(block => {
    blockExits(block)
      .filter(exit => exit.target && blockIds.value.has(exit.target))
      .forEach(exit => list.push(line(block.id, exit.key, exit.target)));
  });
  return list;
});

// --- lines ---
const removeLine = id => {
  const edge = edges.value.find(item => item.id === id);
  if (edge) editor.connect(edge.source, edge.sourceHandle, '');
};

const onConnect = connection => {
  editor.connect(connection.source, connection.sourceHandle, connection.target);
};

// A line dropped on a box (not on its point) still goes to that block; dropped
// on the empty board, it opens the menu to add the next block there.
let pulling = null;
let connected = false;
const onConnectStart = ({ nodeId, handleId, handleType }) => {
  pulling = handleType === 'source' ? { id: nodeId, key: handleId } : null;
  connected = false;
};

const pointOf = event => {
  const touch = event?.changedTouches?.[0];
  if (touch) return { x: touch.clientX, y: touch.clientY };
  return event ? { x: event.clientX, y: event.clientY } : null;
};

// Letting go of a line also sends a click to the board, which would close the
// menu it just opened.
let openedAt = 0;
const closeMenu = () => {
  if (Date.now() - openedAt > 300) addMenu.value = null;
};

const openMenuAt = (point, from) => {
  const box = root.value.getBoundingClientRect();
  openedAt = Date.now();
  addMenu.value = {
    left: Math.min(point.x - box.left, box.width - 304),
    top: Math.min(point.y - box.top, box.height - 280),
    position: screenToFlowCoordinate(point),
    from,
  };
};

const onConnectEnd = event => {
  const from = pulling;
  pulling = null;
  if (!from || connected) return;
  const point = pointOf(event);
  if (!point) return;
  const target = document
    .elementFromPoint(point.x, point.y)
    ?.closest('.vue-flow__node');
  const targetId = target?.dataset?.id;
  if (targetId && targetId !== START_NODE) {
    editor.connect(from.id, from.key, targetId);
    return;
  }
  if (!target && editor.blocks.value.length < LIMITS.MAX_BLOCKS) {
    openMenuAt(point, from);
  }
};

const onConnectDone = connection => {
  connected = true;
  onConnect(connection);
};

// Moving the end of a line to another block. Dropped on the empty board, the
// line goes away.
let moved = false;
const onEdgeUpdateStart = () => {
  moved = false;
};
const onEdgeUpdate = ({ edge, connection }) => {
  moved = true;
  if (
    connection.source !== edge.source ||
    connection.sourceHandle !== edge.sourceHandle
  ) {
    editor.connect(edge.source, edge.sourceHandle, '');
  }
  editor.connect(connection.source, connection.sourceHandle, connection.target);
};
const onEdgeUpdateEnd = ({ edge }) => {
  if (!moved) editor.connect(edge.source, edge.sourceHandle, '');
};

// The Delete key: Vue Flow says what goes; the flow is changed here.
const onEdgesChange = changes => {
  changes
    .filter(change => change.type === 'remove')
    .forEach(change => removeLine(change.id));
};
const onNodesChange = changes => {
  changes
    .filter(change => change.type === 'remove' && change.id !== START_NODE)
    .forEach(change => editor.remove(change.id));
};

// --- blocks ---
const onNodeDragStop = ({ nodes: dragged }) => {
  dragged
    .filter(node => node.id !== START_NODE)
    .forEach(node => editor.setPosition(node.id, node.position));
};

const onNodeClick = ({ node }) => emit('edit', node.id);

const openAddMenu = () => {
  if (addMenu.value) {
    addMenu.value = null;
    return;
  }
  addMenu.value = { from: null };
};

const addBlock = type => {
  const { from, position } = addMenu.value || {};
  addMenu.value = null;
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

onClickOutside(menu, closeMenu);

const fit = () => fitView({ padding: 0.2, maxZoom: 1, duration: 200 });
const arrange = async () => {
  editor.arrange();
  await nextTick();
  fit();
};

// On opening, a big flow would fit only with tiny text: it starts readable
// instead, from the left, and "fit to screen" shows it all.
const READABLE_ZOOM = 0.75;
const showFlow = async () => {
  await fitView({ padding: 0.2, maxZoom: 1 });
  if (viewport.value.zoom >= READABLE_ZOOM) return;
  const placed = getNodes.value;
  const left = Math.min(...placed.map(node => node.position.x));
  const top = Math.min(...placed.map(node => node.position.y));
  const bottom = Math.max(
    ...placed.map(node => node.position.y + (node.dimensions?.height || 0))
  );
  const height = (bottom - top) * READABLE_ZOOM;
  setViewport({
    x: 48 - left * READABLE_ZOOM,
    y:
      Math.max(72, (dimensions.value.height - height) / 2) -
      top * READABLE_ZOOM,
    zoom: READABLE_ZOOM,
  });
};

// The block whose form opens comes into view when the board hides it.
const MARGIN = 24;
watch(
  () => props.openId,
  id => {
    if (!id) return;
    setTimeout(() => {
      const node = findNode(id);
      if (!node) return;
      const { x, y, zoom } = viewport.value;
      const width = (node.dimensions?.width || 256) * zoom;
      const height = (node.dimensions?.height || 120) * zoom;
      const left = node.position.x * zoom + x;
      const top = node.position.y * zoom + y;
      const hidden =
        left < MARGIN ||
        top < MARGIN ||
        left + width > dimensions.value.width - MARGIN ||
        top + height > dimensions.value.height - MARGIN;
      if (!hidden) return;
      setCenter(
        node.position.x + width / zoom / 2,
        node.position.y + height / zoom / 2,
        { zoom, duration: 200 }
      );
    }, 80);
  },
  { flush: 'post' }
);

// Vue Flow writes its hints for screen readers in English only.
const translateHints = () => {
  const hints = {
    [`vue-flow__node-desc-${FLOW_ID}`]: t('CRM_CHATBOTS.CANVAS.HINT_BLOCK'),
    [`vue-flow__edge-desc-${FLOW_ID}`]: t('CRM_CHATBOTS.CANVAS.HINT_LINK'),
  };
  Object.entries(hints).forEach(([id, hint]) => {
    const element = document.getElementById(id);
    if (element) element.textContent = hint;
  });
};
watch(ariaLiveMessage, message => {
  if (message?.startsWith('Moved')) {
    ariaLiveMessage.value = t('CRM_CHATBOTS.CANVAS.MOVED');
  }
});

const onPaneReady = () => {
  translateHints();
  showFlow();
};
</script>

<template>
  <div ref="root" class="relative w-full h-full chatbot-canvas">
    <VueFlow
      :id="FLOW_ID"
      :nodes="nodes"
      :edges="edges"
      :min-zoom="0.2"
      :max-zoom="1.5"
      snap-to-grid
      :snap-grid="[8, 8]"
      edges-updatable="target"
      delete-key-code="Delete"
      :zoom-on-double-click="false"
      @pane-ready="onPaneReady"
      @pane-click="closeMenu"
      @connect="onConnectDone"
      @connect-start="onConnectStart"
      @connect-end="onConnectEnd"
      @edge-update-start="onEdgeUpdateStart"
      @edge-update="onEdgeUpdate"
      @edge-update-end="onEdgeUpdateEnd"
      @edges-change="onEdgesChange"
      @nodes-change="onNodesChange"
      @node-drag-stop="onNodeDragStop"
      @node-click="onNodeClick"
    >
      <template #node-start="nodeProps">
        <FlowStartNode v-bind="nodeProps" />
      </template>
      <template #node-block="nodeProps">
        <FlowBlockNode v-bind="nodeProps" />
      </template>
      <template #edge-chatbot="edgeProps">
        <FlowEdge v-bind="edgeProps" @remove="removeLine" />
      </template>

      <Background :gap="20" :size="2.4" />
      <MiniMap
        v-if="!isTesting"
        pannable
        zoomable
        class="chatbot-minimap"
        :node-border-radius="8"
        :aria-label="t('CRM_CHATBOTS.CANVAS.MINIMAP')"
      />

      <Panel position="top-right" class="flex items-center gap-2 !m-3">
        <Button
          v-if="editor.blocks.value.length < LIMITS.MAX_BLOCKS"
          :label="t('CRM_CHATBOTS.EDITOR.ADD_BLOCK')"
          icon="i-lucide-plus"
          size="sm"
          type="button"
          :aria-expanded="Boolean(addMenu && !addMenu.from)"
          data-test="canvas-add"
          @click.stop="openAddMenu"
        />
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
      </Panel>

      <Panel
        position="bottom-left"
        class="flex flex-col gap-1 p-1 !m-3 border shadow-sm rounded-lg border-n-weak bg-n-solid-1"
      >
        <button
          v-for="control in [
            { icon: 'i-lucide-plus', label: 'ZOOM_IN', action: () => zoomIn() },
            {
              icon: 'i-lucide-minus',
              label: 'ZOOM_OUT',
              action: () => zoomOut(),
            },
            { icon: 'i-lucide-maximize', label: 'FIT', action: fit },
            {
              icon: 'i-lucide-layout-grid',
              label: 'ARRANGE',
              action: arrange,
            },
          ]"
          :key="control.label"
          type="button"
          class="flex items-center justify-center p-0 rounded-md size-8 text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12"
          :aria-label="t(`CRM_CHATBOTS.CANVAS.${control.label}`)"
          :title="t(`CRM_CHATBOTS.CANVAS.${control.label}`)"
          :data-test="`canvas-${control.label.toLowerCase()}`"
          @click="control.action"
        >
          <Icon :icon="control.icon" class="size-4" />
        </button>
      </Panel>
    </VueFlow>

    <div
      v-if="addMenu"
      ref="menu"
      class="absolute z-10 grid w-72 grid-cols-2 gap-1 p-2 border shadow-lg rounded-xl border-n-weak bg-n-solid-1"
      :class="addMenu.from ? '' : 'top-14 end-3'"
      :style="
        addMenu.from
          ? { left: `${addMenu.left}px`, top: `${addMenu.top}px` }
          : {}
      "
      role="menu"
      data-test="canvas-block-types"
    >
      <button
        v-for="type in BLOCK_TYPES"
        :key="type"
        type="button"
        role="menuitem"
        class="flex items-center gap-2 px-2 py-2 text-xs rounded-lg text-start hover:bg-n-alpha-2 text-n-slate-12"
        :data-test="`canvas-add-${type}`"
        @click="addBlock(type)"
      >
        <Icon
          :icon="BLOCK_ICONS[type]"
          class="flex-shrink-0 size-4 text-n-slate-11"
        />
        <span class="truncate">{{ t(`CRM_CHATBOTS.BLOCKS.${type}`) }}</span>
      </button>
    </div>
  </div>
</template>

<style>
.chatbot-canvas .vue-flow__node {
  @apply rounded-xl;
}

.chatbot-canvas .chatbot-handle {
  @apply size-3 rounded-full border-2 border-solid border-n-solid-1 bg-n-blue-9;
}

.chatbot-canvas .vue-flow__handle-right.chatbot-handle {
  right: -6px;
}

.chatbot-canvas .vue-flow__handle-left.chatbot-handle {
  left: -6px;
}

.chatbot-canvas .chatbot-handle--empty {
  @apply bg-n-slate-8;
}

.chatbot-canvas .chatbot-edge {
  stroke: rgb(var(--slate-9));
  stroke-width: 2;
}

.chatbot-canvas .chatbot-edge--selected,
.chatbot-canvas .vue-flow__edge:hover .chatbot-edge {
  stroke: rgb(var(--blue-9));
}

/* The arrow sets its color inline; the theme color wins here. */
.chatbot-canvas .vue-flow__arrowhead polyline {
  stroke: rgb(var(--slate-9)) !important;
  fill: rgb(var(--slate-9)) !important;
}

.chatbot-canvas .vue-flow__connection-path {
  stroke: rgb(var(--blue-9));
  stroke-width: 2;
}

/* SVG colors come as attributes, which cannot read the theme: set here. */
.chatbot-canvas .vue-flow__background circle {
  fill: rgb(var(--slate-7));
}

.chatbot-canvas .chatbot-minimap {
  @apply m-3 overflow-hidden border rounded-lg border-n-weak;
  background-color: rgb(var(--solid-1));
}

.chatbot-canvas .vue-flow__minimap-node {
  fill: rgb(var(--slate-6));
}

.chatbot-canvas .vue-flow__minimap-mask {
  fill: rgb(var(--slate-3) / 0.6);
}
</style>
