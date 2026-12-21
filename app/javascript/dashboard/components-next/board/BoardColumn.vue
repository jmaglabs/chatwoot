<script setup>
import { computed } from 'vue';
import Draggable from 'vuedraggable';
import Button from 'dashboard/components-next/button/Button.vue';

// One column of a board (funnels, leads): header, cards that move between the columns of
// the same `group` and "load more". Slots: marker, badges, meta and item (one card).
const props = defineProps({
  title: { type: String, required: true },
  items: { type: Array, required: true }, // changed in place while a card is dragged
  total: { type: Number, required: true },
  totalLabel: { type: String, default: '' },
  emptyText: { type: String, required: true },
  loadMoreLabel: { type: String, required: true },
  isLoadingMore: { type: Boolean, default: false },
  group: { type: String, required: true },
  // Off when the order inside the column is not the person's to choose.
  canSort: { type: Boolean, default: true },
  canMove: { type: Boolean, default: true },
});

const emit = defineEmits(['move', 'loadMore']);

// On touch, a hold starts the drag, so that a swipe still scrolls the board. As plain
// attributes the booleans would reach vuedraggable as '', which means false.
const TOUCH_OPTIONS = {
  delay: 250,
  delayOnTouchOnly: true,
  touchStartThreshold: 5,
};

const hasMore = computed(() => props.items.length < props.total);

// vuedraggable already moved the card in the arrays; the board saves it.
const onChange = ({ added, moved }) => {
  const change = added || moved;
  if (change) emit('move', change);
};
</script>

<template>
  <section
    class="flex flex-col flex-shrink-0 w-72 max-h-full rounded-xl bg-n-alpha-1"
    :aria-label="title"
  >
    <header class="flex flex-col gap-1 px-3 pt-3 pb-2">
      <div class="flex items-center min-w-0 gap-2">
        <slot name="marker" />
        <h2 class="text-sm font-medium truncate text-n-slate-12 mb-0">
          {{ title }}
        </h2>
        <span class="text-xs tabular-nums text-n-slate-11" :title="totalLabel">
          {{ total }}
        </span>
        <slot name="badges" />
      </div>
      <slot name="meta" />
    </header>
    <div class="relative flex flex-col flex-1 min-h-0 overflow-y-auto">
      <Draggable
        :list="items"
        item-key="id"
        :group="group"
        :sort="canSort"
        :disabled="!canMove"
        ghost-class="opacity-40"
        :animation="150"
        v-bind="TOUCH_OPTIONS"
        filter="[data-no-drag]"
        :prevent-on-filter="false"
        class="flex flex-col flex-grow flex-shrink-0 gap-2 px-2 pb-2 min-h-24"
        @change="onChange"
      >
        <!-- vuedraggable marks the div as draggable; it cannot mark a slot. -->
        <template #item="{ element }">
          <div>
            <slot name="item" :element="element" />
          </div>
        </template>
      </Draggable>
      <p
        v-if="!items.length"
        class="absolute p-3 text-xs text-center border border-dashed rounded-lg pointer-events-none inset-x-2 top-0 border-n-weak text-n-slate-10 mb-0"
      >
        {{ emptyText }}
      </p>
      <div v-if="hasMore" class="px-2 pb-2">
        <Button
          :label="loadMoreLabel"
          size="xs"
          color="slate"
          variant="faded"
          type="button"
          class="w-full justify-center"
          :is-loading="isLoadingMore"
          :disabled="isLoadingMore"
          @click="emit('loadMore')"
        />
      </div>
      <!-- On phones the menu button floats over the bottom of the screen; this
      space lets the last card scroll above it. -->
      <div class="flex-shrink-0 h-16 md:hidden" aria-hidden="true" />
    </div>
  </section>
</template>
