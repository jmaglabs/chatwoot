<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { onClickOutside } from '@vueuse/core';
import { MarkerType, Panel, VueFlow, useVueFlow } from '@vue-flow/core';
import { Background } from '@vue-flow/background';
import { MiniMap } from '@vue-flow/minimap';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import FlowEdge from './FlowEdge.vue';
import { START_NODE } from './layout';
import '@vue-flow/core/dist/style.css';
import '@vue-flow/minimap/dist/style.css';

// A flow as a board, for chatbots and follow-ups: blocks are boxes, each exit
// is a point on the right that a line goes from to the next block. The board
// draws and reports what the person did; the page that owns the flow changes
// it. The boxes come in the "start" and "block" slots.
const props = defineProps({
  // One per kind of flow: Vue Flow keeps its state under this name.
  boardId: { type: String, required: true },
  // Where the texts of the board are ("CRM_CHATBOTS.CANVAS").
  textScope: { type: String, required: true },
  // { position, ariaLabel, data }
  start: { type: Object, required: true },
  // [{ id, position, ariaLabel, data }]
  blocks: { type: Array, required: true },
  // [{ source, key, target, label, dashed }]
  links: { type: Array, required: true },
  // Kinds of block to add: [{ type, label, icon }].
  kinds: { type: Array, required: true },
  addLabel: { type: String, required: true },
  canAdd: { type: Boolean, default: true },
  // False for an exit that cannot lead to a new block: (id, key) => Boolean.
  canAddFrom: { type: Function, default: () => true },
  // The block (or START_NODE) whose form is open.
  openId: { type: String, default: null },
  isReadOnly: { type: Boolean, default: false },
  hasMinimap: { type: Boolean, default: true },
});
const emit = defineEmits([
  // (id): open the form of a block.
  'edit',
  // (id, key, target): an exit goes to another block; '' removes the line.
  'connect',
  // (id)
  'remove',
  // (id, position)
  'move',
  // (type, from, position): from is { id, key } when a line was dropped.
  'add',
  'arrange',
]);
const { t } = useI18n();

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
} = useVueFlow(props.boardId);

const root = ref(null);
const menu = ref(null);
// The menu of block kinds: from the "+" button, or where a line was dropped.
const addMenu = ref(null);
const canAddNow = computed(() => props.canAdd && !props.isReadOnly);

const nodes = computed(() => [
  {
    id: START_NODE,
    type: 'start',
    draggable: false,
    deletable: false,
    ...props.start,
  },
  ...props.blocks.map(block => ({ type: 'block', ...block })),
]);

const edges = computed(() =>
  props.links.map(({ source, key, target, label, dashed = false }) => ({
    id: `${source}:${key}`,
    ariaLabel: label,
    type: 'flow',
    source,
    sourceHandle: key,
    target,
    targetHandle: 'in',
    markerEnd: { type: MarkerType.ArrowClosed, width: 16, height: 16 },
    data: {
      dashed,
      removeLabel: props.isReadOnly ? '' : t(`${props.textScope}.REMOVE_LINK`),
    },
  }))
);

// --- lines ---
const removeLine = id => {
  const edge = edges.value.find(item => item.id === id);
  if (edge) emit('connect', edge.source, edge.sourceHandle, '');
};

const onConnect = connection => {
  emit(
    'connect',
    connection.source,
    connection.sourceHandle,
    connection.target
  );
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
    emit('connect', from.id, from.key, targetId);
    return;
  }
  if (!target && canAddNow.value && props.canAddFrom(from.id, from.key)) {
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
    emit('connect', edge.source, edge.sourceHandle, '');
  }
  emit(
    'connect',
    connection.source,
    connection.sourceHandle,
    connection.target
  );
};
const onEdgeUpdateEnd = ({ edge }) => {
  if (!moved) emit('connect', edge.source, edge.sourceHandle, '');
};

// The Delete key: Vue Flow says what goes; the flow is changed by the page.
// With a block it also sends the lines that touch it, first: those are not
// lines the person removed, so they are left to whoever removes the block.
let removedLines = [];
const onEdgesChange = changes => {
  const lines = changes.filter(change => change.type === 'remove');
  if (!lines.length) return;
  removedLines.push(...lines);
  nextTick(() => {
    removedLines.forEach(line => removeLine(line.id));
    removedLines = [];
  });
};
const onNodesChange = changes => {
  const ids = changes
    .filter(change => change.type === 'remove' && change.id !== START_NODE)
    .map(change => change.id);
  removedLines = removedLines.filter(
    line => !ids.includes(line.source) && !ids.includes(line.target)
  );
  ids.forEach(id => emit('remove', id));
};

// --- blocks ---
const onNodeDragStop = ({ nodes: dragged }) => {
  dragged
    .filter(node => node.id !== START_NODE)
    .forEach(node => emit('move', node.id, node.position));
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
  emit('add', type, from || null, from ? position : null);
};

onClickOutside(menu, closeMenu);

const fit = () => fitView({ padding: 0.2, maxZoom: 1, duration: 200 });
const arrange = async () => {
  emit('arrange');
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
    [`vue-flow__node-desc-${props.boardId}`]: t(
      `${props.textScope}.HINT_BLOCK`
    ),
    [`vue-flow__edge-desc-${props.boardId}`]: t(`${props.textScope}.HINT_LINK`),
  };
  Object.entries(hints).forEach(([id, hint]) => {
    const element = document.getElementById(id);
    if (element) element.textContent = hint;
  });
};
watch(ariaLiveMessage, message => {
  if (message?.startsWith('Moved')) {
    ariaLiveMessage.value = t(`${props.textScope}.MOVED`);
  }
});

const onPaneReady = () => {
  translateHints();
  showFlow();
};

const controls = computed(() =>
  [
    { icon: 'i-lucide-plus', label: 'ZOOM_IN', action: () => zoomIn() },
    { icon: 'i-lucide-minus', label: 'ZOOM_OUT', action: () => zoomOut() },
    { icon: 'i-lucide-maximize', label: 'FIT', action: fit },
    !props.isReadOnly && {
      icon: 'i-lucide-layout-grid',
      label: 'ARRANGE',
      action: arrange,
    },
  ].filter(Boolean)
);
</script>

<template>
  <div ref="root" class="relative w-full h-full flow-board">
    <VueFlow
      :id="boardId"
      :nodes="nodes"
      :edges="edges"
      :min-zoom="0.2"
      :max-zoom="1.5"
      snap-to-grid
      :snap-grid="[8, 8]"
      :nodes-draggable="!isReadOnly"
      :nodes-connectable="!isReadOnly"
      :edges-updatable="isReadOnly ? false : 'target'"
      :delete-key-code="isReadOnly ? null : 'Delete'"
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
        <slot name="start" v-bind="nodeProps" />
      </template>
      <template #node-block="nodeProps">
        <slot name="block" v-bind="nodeProps" />
      </template>
      <template #edge-flow="edgeProps">
        <FlowEdge v-bind="edgeProps" @remove="removeLine" />
      </template>

      <Background :gap="20" :size="2.4" />
      <MiniMap
        v-if="hasMinimap"
        pannable
        zoomable
        class="flow-minimap"
        :node-border-radius="8"
        :aria-label="t(`${textScope}.MINIMAP`)"
      />

      <Panel position="top-right" class="flex items-center gap-2 !m-3">
        <Button
          v-if="canAddNow"
          :label="addLabel"
          icon="i-lucide-plus"
          size="sm"
          type="button"
          :aria-expanded="Boolean(addMenu && !addMenu.from)"
          data-test="canvas-add"
          @click.stop="openAddMenu"
        />
        <slot name="actions" />
      </Panel>

      <Panel
        position="bottom-left"
        class="flex flex-col gap-1 p-1 !m-3 border shadow-sm rounded-lg border-n-weak bg-n-solid-1"
      >
        <button
          v-for="control in controls"
          :key="control.label"
          type="button"
          class="flex items-center justify-center p-0 rounded-md size-8 text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12"
          :aria-label="t(`${textScope}.${control.label}`)"
          :title="t(`${textScope}.${control.label}`)"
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
        v-for="kind in kinds"
        :key="kind.type"
        type="button"
        role="menuitem"
        class="flex items-center gap-2 px-2 py-2 text-xs rounded-lg text-start hover:bg-n-alpha-2 text-n-slate-12"
        :data-test="`canvas-add-${kind.type}`"
        @click="addBlock(kind.type)"
      >
        <Icon :icon="kind.icon" class="flex-shrink-0 size-4 text-n-slate-11" />
        <span class="min-w-0 break-words">{{ kind.label }}</span>
      </button>
    </div>
  </div>
</template>

<style>
.flow-board .vue-flow__node {
  @apply rounded-xl;
}

.flow-board .flow-handle {
  @apply size-3 rounded-full border-2 border-solid border-n-solid-1 bg-n-blue-9;
}

.flow-board .vue-flow__handle-right.flow-handle {
  right: -6px;
}

.flow-board .vue-flow__handle-left.flow-handle {
  left: -6px;
}

.flow-board .flow-handle--empty {
  @apply bg-n-slate-8;
}

.flow-board .flow-edge {
  stroke: rgb(var(--slate-9));
  stroke-width: 2;
}

.flow-board .flow-edge--dashed {
  stroke-dasharray: 6 4;
}

.flow-board .flow-edge--selected,
.flow-board .vue-flow__edge:hover .flow-edge {
  stroke: rgb(var(--blue-9));
}

/* The arrow sets its color inline; the theme color wins here. */
.flow-board .vue-flow__arrowhead polyline {
  stroke: rgb(var(--slate-9)) !important;
  fill: rgb(var(--slate-9)) !important;
}

/* The button that removes a line shows over a block the line passes behind. */
.flow-board .vue-flow__edge-labels {
  z-index: 1001;
}

.flow-board .vue-flow__connection-path {
  stroke: rgb(var(--blue-9));
  stroke-width: 2;
}

/* SVG colors come as attributes, which cannot read the theme: set here. */
.flow-board .vue-flow__background circle {
  fill: rgb(var(--slate-7));
}

.flow-board .flow-minimap {
  @apply m-3 overflow-hidden border rounded-lg border-n-weak;
  background-color: rgb(var(--solid-1));
}

.flow-board .vue-flow__minimap-node {
  fill: rgb(var(--slate-6));
}

.flow-board .vue-flow__minimap-mask {
  fill: rgb(var(--slate-3) / 0.6);
}
</style>
