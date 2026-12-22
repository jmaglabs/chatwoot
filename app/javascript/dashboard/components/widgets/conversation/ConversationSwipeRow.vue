<script setup>
// Touch swipe for one row of the conversation list (phones and tablets only).
// Swipe left shows "More" and, if the role allows, "Delete" and "Resolve"/"Reopen".
// Swipe right shows "Read"/"Unread"; a long swipe right runs it at once.
// Vertical scroll stays with the browser (touch-action: pan-y) and a touch
// that starts at the left edge is left to the iPhone back gesture.
import { computed, ref, watch, onBeforeUnmount } from 'vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { openSwipeRowId, closeSwipeRows } from './swipeRowState';

const props = defineProps({
  rowId: { type: [Number, String], required: true },
  enabled: { type: Boolean, default: false },
  isResolved: { type: Boolean, default: false },
  hasUnread: { type: Boolean, default: false },
  canDelete: { type: Boolean, default: false },
  canUpdate: { type: Boolean, default: true },
});

const emit = defineEmits([
  'more',
  'delete',
  'toggleStatus',
  'toggleRead',
  'longPress',
]);

const BUTTON_WIDTH = 72;
const EDGE_GUARD = 24;
const SLOP = 10;
const LONG_PRESS_MS = 550;
const FULL_SWIPE_RATIO = 0.55;

const rootRef = ref(null);
const offset = ref(0);
const dragging = ref(false);

const leftWidth = computed(
  () => BUTTON_WIDTH * (1 + Number(props.canDelete) + Number(props.canUpdate))
);
const rightWidth = BUTTON_WIDTH + 8;
const isOpen = computed(() => offset.value !== 0);
const showLeftActions = computed(() => offset.value < 0);
const showRightActions = computed(() => offset.value > 0);

let gesture = null;
let longPressTimer = null;
let suppressClickUntil = 0;

const clearLongPress = () => {
  if (longPressTimer) clearTimeout(longPressTimer);
  longPressTimer = null;
};

const onOutsidePointer = event => {
  if (rootRef.value && !rootRef.value.contains(event.target)) {
    closeSwipeRows();
  }
};

const stopOutsideListener = () => {
  document.removeEventListener('pointerdown', onOutsidePointer, true);
};

const close = () => {
  offset.value = 0;
  if (openSwipeRowId.value === props.rowId) openSwipeRowId.value = null;
  stopOutsideListener();
};

const settleOpen = value => {
  offset.value = value;
  openSwipeRowId.value = props.rowId;
  document.addEventListener('pointerdown', onOutsidePointer, true);
};

const rowWidth = () => rootRef.value?.offsetWidth || window.innerWidth;

const clampOffset = value => {
  const min = -leftWidth.value;
  if (value < min) return min + (value - min) * 0.3;
  const max = rowWidth() * 0.9;
  return Math.min(value, max);
};

const onPointerDown = event => {
  if (!props.enabled || !event.isPrimary) return;
  if (event.pointerType !== 'touch' && event.pointerType !== 'pen') return;
  if (openSwipeRowId.value !== null && openSwipeRowId.value !== props.rowId) {
    closeSwipeRows();
  }
  // Leave the edge to the browser back gesture (unless the row is open).
  if (!isOpen.value && event.clientX < EDGE_GUARD) return;

  gesture = {
    pointerId: event.pointerId,
    startX: event.clientX,
    startY: event.clientY,
    startTime: event.timeStamp,
    base: offset.value,
    axis: null,
  };
  clearLongPress();
  if (!isOpen.value) {
    const { clientX, clientY } = event;
    longPressTimer = setTimeout(() => {
      longPressTimer = null;
      if (!gesture || gesture.axis) return;
      gesture = null;
      suppressClickUntil = Date.now() + 700;
      emit('longPress', { x: clientX, y: clientY });
    }, LONG_PRESS_MS);
  }
};

const onPointerMove = event => {
  if (!gesture || event.pointerId !== gesture.pointerId) return;
  const dx = event.clientX - gesture.startX;
  const dy = event.clientY - gesture.startY;

  if (!gesture.axis) {
    if (Math.abs(dx) > SLOP && Math.abs(dx) > Math.abs(dy) * 1.5) {
      gesture.axis = 'x';
      clearLongPress();
      dragging.value = true;
      openSwipeRowId.value = props.rowId;
      rootRef.value?.setPointerCapture?.(event.pointerId);
    } else if (Math.abs(dy) > SLOP || Math.abs(dx) > SLOP) {
      // Vertical scroll (or an unclear move): hand it back to the browser.
      clearLongPress();
      gesture = null;
      return;
    } else {
      return;
    }
  }
  offset.value = clampOffset(gesture.base + dx);
};

const finishGesture = event => {
  clearLongPress();
  if (!gesture || event.pointerId !== gesture.pointerId) return;
  const { axis, startX, startTime, base } = gesture;
  gesture = null;
  if (axis !== 'x') return;

  dragging.value = false;
  suppressClickUntil = Date.now() + 400;
  const value = offset.value;
  const elapsed = Math.max(event.timeStamp - startTime, 1);
  const velocity = (event.clientX - startX) / elapsed;
  const flickLeft = velocity < -0.5;
  const flickRight = velocity > 0.5;

  if (value > rowWidth() * FULL_SWIPE_RATIO && base >= 0) {
    close();
    emit('toggleRead');
    return;
  }
  if (value < 0 && (value < -leftWidth.value / 2 || (flickLeft && base >= 0))) {
    settleOpen(-leftWidth.value);
    return;
  }
  if (value > 0 && (value > rightWidth / 2 || (flickRight && base <= 0))) {
    settleOpen(rightWidth);
    return;
  }
  close();
};

const onClickCapture = event => {
  if (event.target.closest?.('[data-swipe-action]')) return;
  // The click that ends a drag or a long press must not open the conversation.
  if (Date.now() < suppressClickUntil) {
    event.preventDefault();
    event.stopPropagation();
    return;
  }
  // A tap on the open row closes it instead of opening the conversation.
  if (isOpen.value) {
    event.preventDefault();
    event.stopPropagation();
    close();
  }
};

const runAction = (name, event) => {
  const rect = event?.currentTarget?.getBoundingClientRect?.();
  close();
  if (name === 'more') {
    emit('more', {
      x: rect ? rect.left : event?.clientX,
      y: rect ? rect.bottom : event?.clientY,
    });
    return;
  }
  if (name === 'delete') emit('delete');
  else if (name === 'toggleStatus') emit('toggleStatus');
  else if (name === 'toggleRead') emit('toggleRead');
};

watch(openSwipeRowId, id => {
  if (id !== props.rowId && (offset.value !== 0 || dragging.value)) {
    offset.value = 0;
    dragging.value = false;
    gesture = null;
    stopOutsideListener();
  }
});

// The virtual list reuses rows for other conversations.
watch(
  () => [props.rowId, props.enabled],
  () => {
    offset.value = 0;
    dragging.value = false;
    gesture = null;
    clearLongPress();
    stopOutsideListener();
  }
);

onBeforeUnmount(() => {
  clearLongPress();
  stopOutsideListener();
  if (openSwipeRowId.value === props.rowId) openSwipeRowId.value = null;
});

defineExpose({ close, offset });
</script>

<template>
  <div
    ref="rootRef"
    class="swipe-row relative overflow-hidden"
    :class="{ 'swipe-row--enabled': enabled }"
    data-test-id="conversation-swipe-row"
    @pointerdown="onPointerDown"
    @pointermove="onPointerMove"
    @pointerup="finishGesture"
    @pointercancel="finishGesture"
    @click.capture="onClickCapture"
  >
    <div
      v-if="showRightActions"
      class="absolute inset-y-0 left-0 flex"
      :style="{ width: `${Math.max(offset, rightWidth)}px` }"
      role="group"
      :aria-label="$t('CONVERSATION.SWIPE_ACTIONS.LABEL')"
    >
      <button
        type="button"
        data-swipe-action="toggle-read"
        class="swipe-action flex-1 bg-n-brand"
        @click.stop="runAction('toggleRead', $event)"
      >
        <Icon
          :icon="hasUnread ? 'i-lucide-mail-open' : 'i-lucide-mail'"
          class="size-5"
        />
        <span>
          {{
            hasUnread
              ? $t('CONVERSATION.SWIPE_ACTIONS.MARK_AS_READ')
              : $t('CONVERSATION.SWIPE_ACTIONS.MARK_AS_UNREAD')
          }}
        </span>
      </button>
    </div>
    <div
      v-if="showLeftActions"
      class="absolute inset-y-0 right-0 flex"
      :style="{ width: `${Math.max(-offset, leftWidth)}px` }"
      role="group"
      :aria-label="$t('CONVERSATION.SWIPE_ACTIONS.LABEL')"
    >
      <button
        type="button"
        data-swipe-action="more"
        class="swipe-action flex-1 bg-n-slate-9"
        @click.stop="runAction('more', $event)"
      >
        <Icon icon="i-lucide-ellipsis" class="size-5" />
        <span>{{ $t('CONVERSATION.SWIPE_ACTIONS.MORE') }}</span>
      </button>
      <button
        v-if="canDelete"
        type="button"
        data-swipe-action="delete"
        class="swipe-action flex-1 bg-n-ruby-9"
        @click.stop="runAction('delete', $event)"
      >
        <Icon icon="i-lucide-trash-2" class="size-5" />
        <span>{{ $t('CONVERSATION.SWIPE_ACTIONS.DELETE') }}</span>
      </button>
      <button
        v-if="canUpdate"
        type="button"
        data-swipe-action="toggle-status"
        class="swipe-action flex-1"
        :class="isResolved ? 'bg-n-iris-9' : 'bg-n-teal-9'"
        @click.stop="runAction('toggleStatus', $event)"
      >
        <Icon
          :icon="isResolved ? 'i-lucide-rotate-ccw' : 'i-lucide-check-check'"
          class="size-5"
        />
        <span>
          {{
            isResolved
              ? $t('CONVERSATION.SWIPE_ACTIONS.REOPEN')
              : $t('CONVERSATION.SWIPE_ACTIONS.RESOLVE')
          }}
        </span>
      </button>
    </div>
    <div
      class="swipe-row__front relative"
      :class="{
        'bg-n-surface-1': isOpen || dragging,
        'transition-transform duration-200 ease-out': !dragging,
      }"
      :style="
        isOpen || dragging ? { transform: `translateX(${offset}px)` } : {}
      "
    >
      <slot />
    </div>
  </div>
</template>

<style scoped lang="scss">
.swipe-row--enabled .swipe-row__front {
  touch-action: pan-y;
  -webkit-touch-callout: none;
  -webkit-user-select: none;
  user-select: none;
}

.swipe-action {
  @apply flex flex-col items-center justify-center gap-1 min-w-0 px-1 rounded-none text-white text-xs font-medium leading-4 text-center break-words;
  min-width: 4.5rem;
}
</style>
