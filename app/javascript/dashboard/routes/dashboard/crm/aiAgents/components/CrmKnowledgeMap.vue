<script setup>
import {
  computed,
  nextTick,
  onMounted,
  reactive,
  ref,
  shallowRef,
  useTemplateRef,
  watch,
} from 'vue';
import {
  useDebounceFn,
  useDocumentVisibility,
  useElementSize,
  useIntersectionObserver,
  useMediaQuery,
  useMutationObserver,
  useRafFn,
} from '@vueuse/core';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { brainLayout, NARROW_WIDTH } from '../brainLayout';
import {
  brainWiring,
  createSynapses,
  paintStill,
  readPalette,
} from '../brainPainter';
import { relateItems, relatedTo } from '../knowledgeRelations';
import { useKnowledgeSubjects } from '../composables/useKnowledgeSubjects';

// The Cérebro drawn as a brain: one region per subject, one neuron per piece,
// synapses running between the pieces that have to do with each other. Tap a
// neuron to see it, a label to open that part of the list. Drag to move, pinch
// (or Ctrl + wheel) and the buttons to zoom.
const props = defineProps({
  // [{ id, label, count, attention }]: attention marks what waits for someone.
  branches: { type: Array, required: true },
  // [{ key, branch, kind, id, title, content, source, subject, active }]
  items: { type: Array, default: () => [] },
  total: { type: Number, required: true },
});
// select: a branch id, or '' for the centre. open: one of the items.
const emit = defineEmits(['select', 'open']);

const { t } = useI18n();
const { subjectName } = useKnowledgeSubjects();

// The colours run from teal to violet along the branches.
const DOTS = [
  'bg-n-teal-9',
  'bg-n-blue-9',
  'bg-n-iris-9',
  'bg-n-violet-9',
  'bg-n-amber-9',
];
const ATTENTION_TONE = DOTS.length - 1;
// The label of a region wears its colour.
const EDGES = [
  'outline-n-teal-9/60',
  'outline-n-blue-9/60',
  'outline-n-iris-9/60',
  'outline-n-violet-9/60',
  'outline-dashed outline-n-amber-9',
];

const tinted = computed(() => {
  const regular = props.branches.filter(branch => !branch.attention).length;
  return props.branches.map((branch, index) => ({
    ...branch,
    // `label` of a region is where it is written.
    name: branch.label,
    tone: branch.attention
      ? ATTENTION_TONE
      : Math.floor(
          (index * ATTENTION_TONE) / Math.max(regular, ATTENTION_TONE)
        ),
  }));
});

const stage = useTemplateRef('stage');
const canvas = useTemplateRef('canvas');
const { width } = useElementSize(stage);
const links = computed(() => relateItems(props.items));
const scene = computed(() => {
  const layout = brainLayout({
    branches: tinted.value,
    items: props.items,
    width: Math.round(width.value) || 360,
  });
  layout.neurons.forEach(neuron => {
    neuron.dimmed = props.items[neuron.item]?.active === false;
  });
  return { layout, edges: brainWiring(layout, links.value) };
});
const layout = computed(() => scene.value.layout);
const isNarrow = computed(() => layout.value.width < NARROW_WIDTH);

// The neuron picked, kept by the key of its item.
const pickedKey = ref(null);
const pickedIndex = computed(() =>
  props.items.findIndex(item => item.key === pickedKey.value)
);
const picked = computed(() => props.items[pickedIndex.value] || null);
const pickedNeuron = computed(() => {
  if (!picked.value) return null;
  const index = layout.value.neurons.findIndex(
    neuron => neuron.item === pickedIndex.value
  );
  return index < 0 ? null : index;
});
const titleOf = item => {
  if (item.title) return item.title;
  return item.content.length > 70
    ? `${item.content.slice(0, 70).trim()}…`
    : item.content;
};
const linked = computed(() =>
  picked.value
    ? relatedTo(links.value, pickedIndex.value)
        .slice(0, 5)
        .map(index => props.items[index])
    : []
);
const KINDS = computed(() => ({
  text: t('CRM_AI_KNOWLEDGE.MAP.KIND.TEXT'),
  file: t('CRM_AI_KNOWLEDGE.MAP.KIND.FILE'),
  fact: t('CRM_AI_KNOWLEDGE.MAP.KIND.FACT'),
}));
const detail = useTemplateRef('detail');
// The card sits under the drawing: on a phone it may be out of sight.
const pick = async item => {
  pickedKey.value = item ? item.key : null;
  if (!item) return;
  await nextTick();
  detail.value?.scrollIntoView?.({ block: 'nearest', behavior: 'smooth' });
};

const MIN_ZOOM = 0.8;
const MAX_ZOOM = 3;
// Two fingers never rest perfectly still: this close to the normal size is the
// normal size, and one finger keeps scrolling the page.
const LOOSE_ZOOM = 0.15;
const view = reactive({ x: 0, y: 0, scale: 1 });
const reset = () => Object.assign(view, { x: 0, y: 0, scale: 1 });
watch(() => [layout.value.width, layout.value.height], reset);

// Zooms keeping the point (px, py) of the stage where it is.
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

// Where a point of the drawing is on the stage.
const placed = (x, y) => ({
  left: `${view.x + x * view.scale}px`,
  top: `${view.y + y * view.scale}px`,
});
const hubStyle = computed(() => {
  const { x, y, r } = layout.value.hub;
  const size = `${r * 2 * view.scale}px`;
  return { ...placed(x, y), width: size, height: size };
});

// The drawing. A still picture is kept aside and each frame puts the synapses
// over it.
const reducedMotion = useMediaQuery('(prefers-reduced-motion: reduce)');
let context = null;
let still = null;
const synapses = shallowRef(null);
let palette = null;
// The view the still picture was painted with.
let painted = { x: 0, y: 0, scale: 1 };

const onStage = (target, ratio) =>
  target.setTransform(
    ratio * view.scale,
    0,
    0,
    ratio * view.scale,
    ratio * view.x,
    ratio * view.y
  );
const ratioOfScreen = () => Math.min(2, window.devicePixelRatio || 1);

const paintFrame = () => {
  // A repaint asked for just before leaving the screen finds no canvas.
  if (!context || !canvas.value) return;
  context.setTransform(1, 0, 0, 1, 0, 0);
  context.clearRect(0, 0, canvas.value.width, canvas.value.height);
  const ratio = ratioOfScreen();
  // While the view moves, the picture painted before is moved with it.
  const grown = view.scale / painted.scale;
  context.setTransform(
    grown,
    0,
    0,
    grown,
    ratio * (view.x - painted.x * grown),
    ratio * (view.y - painted.y * grown)
  );
  context.drawImage(still, 0, 0);
  onStage(context, ratio);
  synapses.value?.paint(context, palette);
};

const paint = () => {
  if (!context || !canvas.value) return;
  const ratio = ratioOfScreen();
  const size = {
    width: Math.round(layout.value.width * ratio),
    height: Math.round(layout.value.height * ratio),
  };
  [canvas.value, still].forEach(target => {
    if (target.width !== size.width) target.width = size.width;
    if (target.height !== size.height) target.height = size.height;
  });
  palette = readPalette(stage.value);
  const background = still.getContext('2d');
  background.setTransform(1, 0, 0, 1, 0, 0);
  background.clearRect(0, 0, size.width, size.height);
  onStage(background, ratio);
  painted = { x: view.x, y: view.y, scale: view.scale };
  paintStill(
    background,
    layout.value,
    scene.value.edges,
    palette,
    pickedNeuron.value
  );
  paintFrame();
};

const rewire = () => {
  synapses.value = createSynapses(
    layout.value,
    scene.value.edges,
    pickedNeuron.value,
    isNarrow.value ? 26 : 40
  );
  paint();
};

// At most 30 frames a second: enough for light, kind to the battery.
let waited = 0;
const { pause, resume } = useRafFn(
  ({ delta }) => {
    waited += delta;
    if (waited < 32) return;
    synapses.value?.step(Math.min(waited, 100) / 1000);
    waited = 0;
    paintFrame();
  },
  { immediate: false }
);

const onScreen = ref(true);
useIntersectionObserver(stage, ([entry]) => {
  onScreen.value = entry.isIntersecting;
});
const visibility = useDocumentVisibility();
const animates = computed(
  () => onScreen.value && visibility.value === 'visible' && !reducedMotion.value
);
watch(animates, value => (value && context ? resume() : pause()));

watch([scene, pickedNeuron], rewire);
// Painted again, sharp, once the hand stops.
const sharpen = useDebounceFn(() => paint(), 120);
watch(view, () => {
  paintFrame();
  sharpen();
});
// The theme is a class of the page.
useMutationObserver([document.documentElement, document.body], () => paint(), {
  attributes: true,
  attributeFilter: ['class'],
});

onMounted(() => {
  // No canvas (tests, very old browsers): the labels and the list still work.
  if (!window.CanvasRenderingContext2D) return;
  context = canvas.value.getContext('2d');
  still = document.createElement('canvas');
  rewire();
  if (animates.value) resume();
});

const DRAG_THRESHOLD = 6;
const pointers = new Map();
let travelled = 0;
// True from the moment a drag starts until the next press: the click that the
// browser fires at the end of a drag opens nothing.
const dragged = ref(false);
// The view when the first finger touched.
let origin = { ...view };

const local = event => {
  const box = stage.value.getBoundingClientRect();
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

let pinched = false;

const onPointerDown = event => {
  if (event.button > 0) return;
  if (!pointers.size) {
    travelled = 0;
    dragged.value = false;
    pinched = false;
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
    pinched = true;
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
    // Only now: capturing on press would take the click from the labels.
    event.currentTarget.setPointerCapture?.(event.pointerId);
  }
  if (dragged.value) {
    view.x += point.x - previous.x;
    view.y += point.y - previous.y;
  }
};

const onPointerEnd = event => {
  if (!pointers.delete(event.pointerId) || pointers.size) return;
  if (pinched && Math.abs(view.scale - 1) <= LOOSE_ZOOM) reset();
};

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

// A finger is wider than a neuron: the closest one within reach.
const REACH = 20;
const onClick = event => {
  if (dragged.value) return;
  const point = local(event);
  const x = (point.x - view.x) / view.scale;
  const y = (point.y - view.y) / view.scale;
  let found = null;
  let gap = REACH / view.scale;
  layout.value.neurons.forEach(neuron => {
    const distance = Math.hypot(neuron.x - x, neuron.y - y);
    if (distance < gap) {
      gap = distance;
      found = neuron;
    }
  });
  if (found && found.item === null) {
    emit('select', layout.value.regions[found.region].id);
  } else {
    pick(found ? props.items[found.item] : null);
  }
};

// The arrows walk through the neurons for who does not point.
const walk = step => {
  const own = layout.value.neurons.filter(neuron => neuron.item !== null);
  if (!own.length) return;
  const at = own.findIndex(neuron => neuron.item === pickedIndex.value);
  const start = step > 0 ? 0 : own.length - 1;
  const next = at < 0 ? start : (at + step + own.length) % own.length;
  pick(props.items[own[next].item]);
};

// Someone at the keyboard reached a label the zoom left out of sight.
const reveal = (event, { x, y }) => {
  if (!event.target.matches(':focus-visible')) return;
  const { width: wide, height: tall } = layout.value;
  const px = view.x + x * view.scale;
  const py = view.y + y * view.scale;
  if (px >= 0 && px <= wide && py >= 0 && py <= tall) return;
  Object.assign(view, {
    x: wide / 2 - x * view.scale,
    y: tall / 2 - y * view.scale,
  });
};

const select = id => {
  if (!dragged.value) emit('select', id);
};
// The keyboard never drags.
const open = id => emit('select', id);
</script>

<template>
  <div class="flex flex-col gap-3 lg:flex-row lg:items-start">
    <div class="flex flex-col flex-1 min-w-0 gap-3">
      <div
        class="overflow-hidden rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-surface-1"
      >
        <div
          ref="stage"
          role="group"
          tabindex="0"
          :aria-label="t('CRM_AI_KNOWLEDGE.MAP.ARIA')"
          :style="{ height: `${layout.height}px` }"
          class="relative w-full overflow-clip select-none cursor-grab active:cursor-grabbing focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-brand"
          :class="view.scale > 1 + LOOSE_ZOOM ? 'touch-none' : 'touch-pan-y'"
          data-testid="knowledge-map-canvas"
          @pointerdown="onPointerDown"
          @pointermove="onPointerMove"
          @pointerup="onPointerEnd"
          @pointercancel="onPointerCancel"
          @pointerleave="onPointerEnd"
          @wheel="onWheel"
          @click="onClick"
          @keydown.right.prevent="walk(1)"
          @keydown.left.prevent="walk(-1)"
          @keydown.esc="pick(null)"
        >
          <canvas
            ref="canvas"
            class="absolute inset-0 w-full h-full"
            aria-hidden="true"
          />

          <button
            type="button"
            :style="hubStyle"
            class="absolute flex flex-col items-center justify-center p-0 text-white -translate-x-1/2 -translate-y-1/2 border-0 rounded-full shadow-lg bg-gradient-to-br from-n-teal-9 via-n-iris-9 to-n-violet-9 ring-1 ring-white/40 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            :aria-label="`${t('CRM_AI_KNOWLEDGE.PAGE_TITLE')}: ${total}`"
            data-testid="knowledge-map-center"
            @focus="reveal($event, layout.hub)"
            @click.stop="select('')"
          >
            <span class="text-[0.625rem] font-medium leading-none">
              {{ t('CRM_AI_KNOWLEDGE.PAGE_TITLE') }}
            </span>
            <span class="text-base font-semibold leading-tight tabular-nums">
              {{ total }}
            </span>
          </button>

          <button
            v-for="region in layout.regions"
            :key="region.id"
            type="button"
            :style="{
              ...placed(region.label.x, region.label.y),
              maxWidth: `${region.label.width}px`,
            }"
            class="absolute px-1.5 py-1 text-xs font-medium leading-tight text-center -translate-x-1/2 -translate-y-1/2 border-0 rounded-lg w-max text-n-slate-12 bg-n-solid-1 outline outline-1 -outline-offset-1 hover:bg-n-solid-2 focus-visible:outline-2 focus-visible:outline-n-brand"
            :class="EDGES[region.tone]"
            :aria-label="`${region.name}: ${region.count}`"
            :data-testid="`knowledge-map-branch-${region.id}`"
            @focus="reveal($event, region.label)"
            @click.stop="select(region.id)"
          >
            {{ region.name }}
            <span class="tabular-nums text-n-slate-10">{{ region.count }}</span>
          </button>
        </div>

        <div
          class="flex items-center justify-between gap-2 px-3 py-2 border-t border-n-weak"
        >
          <p class="min-w-0 m-0 text-xs text-n-slate-10">
            {{ t('CRM_AI_KNOWLEDGE.MAP.HINT') }}
          </p>
          <div class="flex gap-1 shrink-0">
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
      </div>

      <article
        v-if="picked"
        ref="detail"
        class="flex flex-col gap-2 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-brand bg-n-solid-1"
        data-testid="knowledge-map-detail"
        aria-live="polite"
      >
        <div class="flex items-start gap-2">
          <p class="flex-1 min-w-0 m-0 text-xs text-n-slate-10">
            {{ KINDS[picked.kind] }} ·
            {{ subjectName(picked.subject || 'none') }}
            <template v-if="picked.active === false">
              · {{ t('CRM_AI_KNOWLEDGE.MAP.OFF') }}
            </template>
          </p>
          <Button
            type="button"
            icon="i-lucide-x"
            variant="ghost"
            color="slate"
            size="xs"
            :aria-label="t('CRM_AI_KNOWLEDGE.MAP.CLOSE')"
            :title="t('CRM_AI_KNOWLEDGE.MAP.CLOSE')"
            data-testid="knowledge-map-detail-close"
            @click="pick(null)"
          />
        </div>
        <h3
          v-if="picked.title"
          class="m-0 text-sm font-medium break-words text-n-slate-12"
        >
          {{ picked.title }}
        </h3>
        <p
          v-if="picked.content"
          class="m-0 text-sm break-words whitespace-pre-line line-clamp-4 text-n-slate-11"
        >
          {{ picked.content.slice(0, 400) }}
        </p>
        <template v-if="linked.length">
          <h4 class="m-0 text-xs font-medium text-n-slate-10">
            {{ t('CRM_AI_KNOWLEDGE.MAP.LINKED') }}
          </h4>
          <ul class="flex flex-col gap-1 p-0 m-0 list-none">
            <li v-for="item in linked" :key="item.key">
              <button
                type="button"
                class="flex items-start w-full gap-2 px-2 py-1.5 text-sm border-0 rounded-md text-start bg-n-alpha-2 text-n-slate-12 hover:bg-n-alpha-3 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
                data-testid="knowledge-map-linked"
                @click="pick(item)"
              >
                <span
                  class="mt-0.5 i-lucide-zap size-3.5 shrink-0 text-n-iris-11"
                  aria-hidden="true"
                />
                <span class="min-w-0 break-words">{{ titleOf(item) }}</span>
              </button>
            </li>
          </ul>
        </template>
        <Button
          type="button"
          class="self-start"
          icon="i-lucide-list"
          variant="faded"
          color="slate"
          size="sm"
          :label="t('CRM_AI_KNOWLEDGE.MAP.OPEN')"
          data-testid="knowledge-map-detail-open"
          @click="emit('open', picked)"
        />
      </article>
    </div>

    <section
      v-if="tinted.length"
      class="flex flex-col gap-1 lg:w-52 lg:shrink-0"
      data-testid="knowledge-map-legend"
    >
      <h2 class="m-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_KNOWLEDGE.MAP.LEGEND') }}
      </h2>
      <ul class="grid grid-cols-2 gap-x-3 p-0 m-0 list-none lg:grid-cols-1">
        <li v-for="branch in tinted" :key="branch.id" class="min-w-0">
          <button
            type="button"
            class="flex items-center w-full gap-2 px-1.5 py-1.5 text-sm bg-transparent border-0 rounded-md text-start text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            :data-testid="`knowledge-map-legend-${branch.id}`"
            @click="open(branch.id)"
          >
            <span
              class="rounded-full size-2 shrink-0"
              :class="DOTS[branch.tone]"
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
