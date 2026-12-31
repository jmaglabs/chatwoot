<script setup>
import { computed, reactive, ref, useId, useTemplateRef, watch } from 'vue';
import { useElementSize } from '@vueuse/core';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { mapLayout } from '../knowledgeMap';

// The Cérebro as a mind map, in our own SVG: the centre with the total, one
// curved branch per part, a soft glow and one dot per item. Drag to move,
// pinch (or Ctrl + wheel) and the buttons to zoom.
const props = defineProps({
  // [{ id, label, count, attention }]: attention marks what waits for someone.
  branches: { type: Array, required: true },
  total: { type: Number, required: true },
});
// A branch id, or '' for the centre.
const emit = defineEmits(['select']);

const { t } = useI18n();
const uid = useId();

// The colours run from teal to violet along the branches.
const TONES = ['text-n-teal-9', 'text-n-blue-9', 'text-n-iris-9'].concat(
  'text-n-violet-9'
);
const ATTENTION_TONE = TONES.length;
const PALETTE = [...TONES, 'text-n-amber-9'];
const DELAYS = [
  '[animation-delay:0ms]',
  '[animation-delay:400ms]',
  '[animation-delay:800ms]',
  '[animation-delay:1200ms]',
];

const items = computed(() => {
  const regular = props.branches.filter(branch => !branch.attention).length;
  return props.branches.map((branch, index) => ({
    ...branch,
    text: `${branch.label}\u00a0·\u00a0${branch.count}`,
    tone: branch.attention
      ? ATTENTION_TONE
      : Math.floor((index * TONES.length) / Math.max(regular, TONES.length)),
  }));
});

const canvas = useTemplateRef('canvas');
const { width } = useElementSize(canvas);
const layout = computed(() => mapLayout(items.value, width.value));

const MIN_ZOOM = 0.6;
const MAX_ZOOM = 2.5;
const view = reactive({ x: 0, y: 0, scale: 1 });
const reset = () => Object.assign(view, { x: 0, y: 0, scale: 1 });
watch(() => [layout.value.width, layout.value.height], reset);

const transform = computed(
  () => `translate(${view.x} ${view.y}) scale(${view.scale})`
);

// Zooms keeping the point (px, py) of the canvas where it is.
const zoomBy = (
  factor,
  px = layout.value.width / 2,
  py = layout.value.height / 2
) => {
  const scale = Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, view.scale * factor));
  const ratio = scale / view.scale;
  Object.assign(view, {
    x: px - (px - view.x) * ratio,
    y: py - (py - view.y) * ratio,
    scale,
  });
};

const DRAG_THRESHOLD = 6;
const pointers = new Map();
let travelled = 0;
// True from the moment a drag starts until the next press: the click that the
// browser fires at the end of a drag opens nothing.
const dragged = ref(false);
// The view when the first finger touched.
let origin = { ...view };

const local = event => {
  const box = canvas.value.getBoundingClientRect();
  return { x: event.clientX - box.left, y: event.clientY - box.top };
};
const spread = () => {
  const [a, b] = [...pointers.values()];
  return {
    x: (a.x + b.x) / 2,
    y: (a.y + b.y) / 2,
    distance: Math.hypot(a.x - b.x, a.y - b.y),
  };
};

const onPointerDown = event => {
  if (event.button > 0) return;
  if (!pointers.size) {
    travelled = 0;
    dragged.value = false;
    origin = { ...view };
  }
  pointers.set(event.pointerId, local(event));
};

const onPointerMove = event => {
  const previous = pointers.get(event.pointerId);
  if (!previous) return;
  const point = local(event);
  const before = pointers.size > 1 ? spread() : null;
  pointers.set(event.pointerId, point);
  if (before) {
    const after = spread();
    dragged.value = true;
    view.x += after.x - before.x;
    view.y += after.y - before.y;
    if (before.distance) {
      zoomBy(after.distance / before.distance, after.x, after.y);
    }
    return;
  }
  travelled += Math.hypot(point.x - previous.x, point.y - previous.y);
  if (travelled > DRAG_THRESHOLD && !dragged.value) {
    dragged.value = true;
    // Only now: capturing on press would take the click from the branches.
    event.currentTarget.setPointerCapture?.(event.pointerId);
  }
  if (dragged.value) {
    view.x += point.x - previous.x;
    view.y += point.y - previous.y;
  }
};

const onPointerEnd = event => pointers.delete(event.pointerId);

// The page took the gesture to scroll: what had moved before that is undone.
const onPointerCancel = event => {
  if (pointers.delete(event.pointerId)) Object.assign(view, origin);
};

// Trackpad pinch arrives as Ctrl + wheel; a plain wheel scrolls the page.
const onWheel = event => {
  if (!event.ctrlKey && !event.metaKey) return;
  event.preventDefault();
  const point = local(event);
  zoomBy(Math.exp(-event.deltaY / 200), point.x, point.y);
};

const select = id => {
  if (!dragged.value) emit('select', id);
};
// The keyboard never drags.
const open = id => emit('select', id);
</script>

<template>
  <div class="flex flex-col gap-3 lg:flex-row lg:items-start">
    <div
      class="relative flex-1 min-w-0 overflow-hidden rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-surface-1"
    >
      <div ref="canvas" class="w-full">
        <svg
          role="group"
          :aria-label="t('CRM_AI_KNOWLEDGE.MAP.ARIA')"
          width="100%"
          :height="layout.height"
          class="block select-none cursor-grab active:cursor-grabbing"
          :class="view.scale > 1 ? 'touch-none' : 'touch-pan-y'"
          data-testid="knowledge-map-canvas"
          @pointerdown="onPointerDown"
          @pointermove="onPointerMove"
          @pointerup="onPointerEnd"
          @pointercancel="onPointerCancel"
          @pointerleave="onPointerEnd"
          @wheel="onWheel"
        >
          <defs>
            <pattern
              :id="`${uid}-grid`"
              width="18"
              height="18"
              patternUnits="userSpaceOnUse"
              :patternTransform="transform"
            >
              <circle cx="1" cy="1" r="1" fill="currentColor" />
            </pattern>
            <radialGradient
              v-for="(tone, index) in PALETTE"
              :id="`${uid}-glow-${index}`"
              :key="tone"
              :class="tone"
            >
              <stop offset="0" stop-color="currentColor" stop-opacity="0.4" />
              <stop offset="1" stop-color="currentColor" stop-opacity="0" />
            </radialGradient>
            <linearGradient
              v-for="branch in layout.nodes"
              :id="`${uid}-line-${branch.id}`"
              :key="branch.id"
              gradientUnits="userSpaceOnUse"
              :x1="layout.center.x"
              :y1="layout.center.y"
              :x2="branch.x"
              :y2="branch.y"
            >
              <stop
                offset="0"
                class="text-n-teal-9"
                stop-color="currentColor"
              />
              <stop
                offset="1"
                :class="PALETTE[branch.tone]"
                stop-color="currentColor"
              />
            </linearGradient>
            <linearGradient :id="`${uid}-core`" x1="0" y1="0" x2="1" y2="1">
              <stop
                offset="0"
                class="text-n-teal-9"
                stop-color="currentColor"
              />
              <stop
                offset="1"
                class="text-n-violet-9"
                stop-color="currentColor"
              />
            </linearGradient>
          </defs>

          <rect
            width="100%"
            height="100%"
            class="text-n-slate-6"
            :fill="`url(#${uid}-grid)`"
          />

          <g :transform="transform">
            <path
              v-for="branch in layout.nodes"
              :key="branch.id"
              :d="branch.path"
              fill="none"
              :stroke="`url(#${uid}-line-${branch.id})`"
              stroke-width="2"
              stroke-linecap="round"
              :stroke-dasharray="branch.attention ? '5 5' : null"
              opacity="0.75"
            />

            <g
              v-for="(branch, index) in layout.nodes"
              :key="branch.id"
              role="button"
              tabindex="0"
              :aria-label="`${branch.label}: ${branch.count}`"
              class="cursor-pointer group focus:outline-none"
              :class="PALETTE[branch.tone]"
              :data-testid="`knowledge-map-branch-${branch.id}`"
              @click="select(branch.id)"
              @keydown.enter.prevent="open(branch.id)"
              @keydown.space.prevent="open(branch.id)"
            >
              <circle
                :cx="branch.x"
                :cy="branch.y"
                r="38"
                :fill="`url(#${uid}-glow-${branch.tone})`"
                class="animate-pulse motion-reduce:animate-none"
                :class="DELAYS[index % DELAYS.length]"
              />
              <circle
                v-for="(dot, position) in branch.dots"
                :key="position"
                :cx="dot.x"
                :cy="dot.y"
                :r="dot.r"
                fill="currentColor"
                opacity="0.75"
              />
              <circle
                :cx="branch.x"
                :cy="branch.y"
                r="7"
                fill="none"
                stroke="currentColor"
                stroke-width="2"
              />
              <circle
                :cx="branch.x"
                :cy="branch.y"
                r="2.5"
                fill="currentColor"
              />
              <circle
                :cx="branch.x"
                :cy="branch.y"
                r="14"
                fill="none"
                stroke="currentColor"
                stroke-width="2"
                class="opacity-0 group-hover:opacity-50 group-focus-visible:opacity-100"
              />
              <text
                :x="branch.x"
                :y="branch.y + 42"
                text-anchor="middle"
                paint-order="stroke"
                stroke-width="4"
                stroke-linejoin="round"
                class="text-xs font-medium fill-n-slate-12 stroke-n-surface-1"
              >
                <tspan
                  v-for="(line, position) in branch.lines"
                  :key="position"
                  :x="branch.x"
                  :dy="position ? 15 : 0"
                >
                  {{ line }}
                </tspan>
              </text>
            </g>

            <g
              role="button"
              tabindex="0"
              :aria-label="`${t('CRM_AI_KNOWLEDGE.PAGE_TITLE')}: ${total}`"
              class="cursor-pointer group focus:outline-none"
              data-testid="knowledge-map-center"
              @click="select('')"
              @keydown.enter.prevent="open('')"
              @keydown.space.prevent="open('')"
            >
              <circle
                :cx="layout.center.x"
                :cy="layout.center.y"
                :r="layout.center.r + 22"
                :fill="`url(#${uid}-glow-2)`"
                class="animate-pulse motion-reduce:animate-none"
              />
              <circle
                :cx="layout.center.x"
                :cy="layout.center.y"
                :r="layout.center.r"
                :fill="`url(#${uid}-core)`"
              />
              <circle
                :cx="layout.center.x"
                :cy="layout.center.y"
                :r="layout.center.r + 5"
                fill="none"
                stroke="currentColor"
                stroke-width="2"
                class="opacity-0 text-n-iris-9 group-hover:opacity-50 group-focus-visible:opacity-100"
              />
              <text
                :x="layout.center.x"
                :y="layout.center.y - 5"
                text-anchor="middle"
                class="text-xs font-medium fill-white"
              >
                {{ t('CRM_AI_KNOWLEDGE.PAGE_TITLE') }}
              </text>
              <text
                :x="layout.center.x"
                :y="layout.center.y + 15"
                text-anchor="middle"
                class="text-lg font-semibold tabular-nums fill-white"
              >
                {{ total }}
              </text>
            </g>
          </g>
        </svg>
      </div>

      <div class="absolute flex gap-1 bottom-2 start-2">
        <Button
          type="button"
          icon="i-lucide-minus"
          variant="faded"
          color="slate"
          size="sm"
          :aria-label="t('CRM_AI_KNOWLEDGE.MAP.ZOOM_OUT')"
          :title="t('CRM_AI_KNOWLEDGE.MAP.ZOOM_OUT')"
          data-testid="knowledge-map-zoom-out"
          @click="zoomBy(1 / 1.25)"
        />
        <Button
          type="button"
          icon="i-lucide-plus"
          variant="faded"
          color="slate"
          size="sm"
          :aria-label="t('CRM_AI_KNOWLEDGE.MAP.ZOOM_IN')"
          :title="t('CRM_AI_KNOWLEDGE.MAP.ZOOM_IN')"
          data-testid="knowledge-map-zoom-in"
          @click="zoomBy(1.25)"
        />
        <Button
          type="button"
          icon="i-lucide-locate-fixed"
          variant="faded"
          color="slate"
          size="sm"
          :aria-label="t('CRM_AI_KNOWLEDGE.MAP.CENTER')"
          :title="t('CRM_AI_KNOWLEDGE.MAP.CENTER')"
          data-testid="knowledge-map-center-view"
          @click="reset"
        />
      </div>
    </div>

    <section
      v-if="layout.nodes.length"
      class="flex flex-col gap-1 lg:w-52 lg:shrink-0"
      data-testid="knowledge-map-legend"
    >
      <h2 class="m-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_KNOWLEDGE.MAP.LEGEND') }}
      </h2>
      <ul class="grid grid-cols-2 gap-x-3 p-0 m-0 list-none lg:grid-cols-1">
        <li v-for="branch in items" :key="branch.id" class="min-w-0">
          <button
            type="button"
            class="flex items-center w-full gap-2 px-1.5 py-1.5 text-sm bg-transparent border-0 rounded-md text-start text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            :data-testid="`knowledge-map-legend-${branch.id}`"
            @click="open(branch.id)"
          >
            <span
              class="bg-current rounded-full size-2 shrink-0"
              :class="PALETTE[branch.tone]"
              aria-hidden="true"
            />
            <span class="flex-1 min-w-0 break-words">{{ branch.label }}</span>
            <span class="tabular-nums text-n-slate-10">{{ branch.count }}</span>
          </button>
        </li>
      </ul>
    </section>
  </div>
</template>
