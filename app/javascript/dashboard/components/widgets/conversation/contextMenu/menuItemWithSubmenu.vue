<script>
import { ref } from 'vue';

// Touch screens have no hover: one submenu opens on tap, shared by all items.
const openTouchSubmenu = ref(null);
</script>

<script setup>
import { computed, useTemplateRef, onBeforeUnmount } from 'vue';
import { useWindowSize, useElementBounding, useMediaQuery } from '@vueuse/core';

const props = defineProps({
  option: {
    type: Object,
    default: () => {},
  },
  subMenuAvailable: {
    type: Boolean,
    default: true,
  },
});

const menuRef = useTemplateRef('menuRef');
const { width: windowWidth, height: windowHeight } = useWindowSize();
const { bottom, right, left } = useElementBounding(menuRef);

const SUBMENU_WIDTH = 240;
const SUBMENU_HEIGHT = 240; // 15rem in pixels

// On a phone there is no room beside the menu: open the submenu under the item.
const opensBelowItem = computed(
  () =>
    windowWidth.value - right.value < SUBMENU_WIDTH &&
    left.value < SUBMENU_WIDTH
);

// Vertical position
const verticalPosition = computed(() => {
  const spaceBelow = windowHeight.value - bottom.value;
  if (opensBelowItem.value) {
    return spaceBelow < SUBMENU_HEIGHT ? 'bottom-full' : 'top-full';
  }
  return spaceBelow < SUBMENU_HEIGHT ? 'bottom-0' : 'top-0';
});

// Horizontal position
const horizontalPosition = computed(() => {
  if (opensBelowItem.value) return 'left-0 z-10';
  const spaceRight = windowWidth.value - right.value;
  return spaceRight < SUBMENU_WIDTH ? 'right-full' : 'left-full';
});

const isTouchWithoutHover = useMediaQuery('(hover: none)');
const isOpenByTap = computed(
  () => isTouchWithoutHover.value && openTouchSubmenu.value === props.option
);

const toggleByTap = () => {
  if (!isTouchWithoutHover.value || !props.subMenuAvailable) return;
  openTouchSubmenu.value = isOpenByTap.value ? null : props.option;
};

onBeforeUnmount(() => {
  if (openTouchSubmenu.value === props.option) openTouchSubmenu.value = null;
});

// Opaque when it opens over the menu: the blur cannot hide the items behind.
const submenuBackground = computed(() =>
  opensBelowItem.value
    ? 'bg-n-solid-2 outline outline-1 outline-n-weak'
    : 'bg-n-alpha-3 backdrop-blur-[100px]'
);

// Each menu row has a blur, so later rows paint over a submenu that opens
// under its item. Lift the open item above its siblings.
const itemLayer = computed(() => {
  if (!opensBelowItem.value) return '';
  return isOpenByTap.value ? 'z-20' : 'hover:z-20';
});

const submenuPosition = computed(() => [
  verticalPosition.value,
  horizontalPosition.value,
  submenuBackground.value,
  { '!block': isOpenByTap.value },
]);
</script>

<template>
  <div
    ref="menuRef"
    class="text-n-slate-12 menu-with-submenu min-width-calc w-full p-1 flex items-center h-7 rounded-md relative bg-n-alpha-3/50 backdrop-blur-[100px] justify-between hover:bg-n-brand/10 cursor-pointer dark:hover:bg-n-solid-3"
    :class="[
      !subMenuAvailable ? 'opacity-50 cursor-not-allowed' : '',
      itemLayer,
    ]"
    @click="toggleByTap"
  >
    <div class="flex items-center h-4">
      <fluent-icon :icon="option.icon" size="14" class="menu-icon" />
      <p class="my-0 mx-2 text-xs">{{ option.label }}</p>
    </div>
    <fluent-icon icon="chevron-right" size="12" />
    <div
      v-if="subMenuAvailable"
      class="submenu p-1 shadow-lg rounded-md absolute hidden max-h-[15rem] overflow-y-auto overflow-x-hidden cursor-pointer"
      :class="submenuPosition"
      @click.stop
    >
      <slot />
    </div>
  </div>
</template>

<style scoped lang="scss">
.menu-with-submenu {
  min-width: calc(6.25rem * 2);

  &:hover {
    .submenu {
      @apply block;
    }
  }
}
</style>
