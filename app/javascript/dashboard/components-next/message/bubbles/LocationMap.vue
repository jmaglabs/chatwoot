<script setup>
// A small map of the point, built from OpenStreetMap tiles: no key, no cost
// and no map library. The tiles load only when the bubble is on the screen
// (usage policy of tile.openstreetmap.org), and a tile that fails to load
// hides the map, so the bubble falls back to its icon.
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import Icon from 'next/icon/Icon.vue';

const props = defineProps({
  lat: { type: Number, required: true },
  long: { type: Number, required: true },
  href: { type: String, required: true },
  label: { type: String, default: '' },
});

const emit = defineEmits(['failed']);

const ZOOM = 15;
const TILE = 256;
// Half of the largest map that a bubble shows: the map is h-32 (128 px) tall
// and at most 512 px wide.
const HALF_WIDTH = 256;
const HALF_HEIGHT = 64;

const root = ref(null);
const visible = ref(false);

const ATTRIBUTION = '© OpenStreetMap';

let observer = null;
onMounted(() => {
  // Without IntersectionObserver (old browsers), load right away.
  if (!window.IntersectionObserver) {
    visible.value = true;
    return;
  }
  observer = new window.IntersectionObserver(entries => {
    if (!entries.some(entry => entry.isIntersecting)) return;
    visible.value = true;
    observer.disconnect();
  });
  observer.observe(root.value);
});
onBeforeUnmount(() => observer?.disconnect());

// Web Mercator position of the point, in pixels of the world map at ZOOM.
const point = computed(() => {
  const size = TILE * 2 ** ZOOM;
  const latRad = (props.lat * Math.PI) / 180;
  return {
    x: ((props.long + 180) / 360) * size,
    y:
      ((1 - Math.log(Math.tan(latRad) + 1 / Math.cos(latRad)) / Math.PI) / 2) *
      size,
  };
});

const tiles = computed(() => {
  const count = 2 ** ZOOM;
  const { x, y } = point.value;
  const list = [];
  const firstY = Math.max(0, Math.floor((y - HALF_HEIGHT) / TILE));
  const lastY = Math.min(count - 1, Math.floor((y + HALF_HEIGHT) / TILE));
  for (let ty = firstY; ty <= lastY; ty += 1) {
    const firstX = Math.floor((x - HALF_WIDTH) / TILE);
    const lastX = Math.floor((x + HALF_WIDTH) / TILE);
    for (let tx = firstX; tx <= lastX; tx += 1) {
      const wrappedX = ((tx % count) + count) % count;
      list.push({
        key: `${tx}/${ty}`,
        src: `https://tile.openstreetmap.org/${ZOOM}/${wrappedX}/${ty}.png`,
        style: {
          left: `${Math.round(tx * TILE - x)}px`,
          top: `${Math.round(ty * TILE - y)}px`,
        },
      });
    }
  }
  return list;
});
</script>

<template>
  <div
    ref="root"
    class="relative h-32 w-full overflow-hidden rounded-lg bg-n-alpha-2"
    data-test-id="location-map"
  >
    <a
      :href="href"
      :aria-label="label"
      target="_blank"
      rel="noreferrer noopener nofollow"
      class="absolute inset-0"
    >
      <div
        v-if="visible"
        class="absolute left-1/2 top-1/2 dark:brightness-90"
        aria-hidden="true"
      >
        <img
          v-for="tile in tiles"
          :key="tile.key"
          :src="tile.src"
          :style="tile.style"
          alt=""
          width="256"
          height="256"
          draggable="false"
          class="absolute max-w-none size-64 select-none"
          @error="emit('failed')"
        />
      </div>
      <Icon
        icon="i-ph-map-pin-fill"
        class="absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-full size-8 text-n-ruby-9 drop-shadow"
        aria-hidden="true"
      />
    </a>
    <a
      href="https://www.openstreetmap.org/copyright"
      target="_blank"
      rel="noreferrer noopener nofollow"
      class="absolute bottom-0 right-0 rounded-tl bg-white/80 px-1 text-[10px] leading-4 text-[#333]"
    >
      {{ ATTRIBUTION }}
    </a>
  </div>
</template>
