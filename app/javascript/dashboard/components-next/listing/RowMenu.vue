<script setup>
import { nextTick, ref } from 'vue';

import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Popover from 'dashboard/components-next/popover/Popover.vue';

// items: [{ key, label, icon, isDanger, isActive }]. `isActive` turns the menu into a
// choice, with a mark on the present value. The `trigger` slot replaces the three dots.
defineProps({
  items: { type: Array, required: true },
  label: { type: String, required: true },
  showLabel: { type: Boolean, default: false },
  icon: { type: String, default: 'i-lucide-ellipsis-vertical' },
  disabled: { type: Boolean, default: false },
});

const emit = defineEmits(['select']);

const triggerRef = ref(null);
const menuRef = ref(null);

const options = () => [...(menuRef.value?.querySelectorAll('button') || [])];

const focusFirst = async () => {
  await nextTick();
  options()[0]?.focus();
};

const move = step => {
  const all = options();
  const next = all.indexOf(document.activeElement) + step;
  all.at(next % all.length)?.focus();
};

// Runs while the menu is still on the page, after a choice or Escape.
const returnFocus = () => {
  if (menuRef.value?.contains(document.activeElement)) {
    triggerRef.value?.$el?.focus?.();
  }
};

const choose = (item, hide) => {
  hide();
  emit('select', item.key);
};
</script>

<template>
  <Popover disable-mobile-view @show="focusFirst" @hide="returnFocus">
    <template #default="{ isOpen }">
      <Button
        ref="triggerRef"
        :icon="$slots.trigger ? '' : icon"
        variant="ghost"
        color="slate"
        size="sm"
        type="button"
        :label="showLabel ? label : ''"
        :class="{ '!h-7 !px-1 !gap-1': $slots.trigger }"
        :aria-label="label"
        :aria-expanded="isOpen"
        :disabled="disabled"
        aria-haspopup="menu"
      >
        <template v-if="$slots.trigger" #default>
          <slot name="trigger" />
        </template>
      </Button>
    </template>
    <template #content="{ hide }">
      <div
        ref="menuRef"
        role="menu"
        :aria-label="label"
        class="flex flex-col p-1.5 min-w-44"
        @keydown.down.prevent="move(1)"
        @keydown.up.prevent="move(-1)"
        @keydown.tab="hide()"
      >
        <button
          v-for="item in items"
          :key="item.key"
          type="button"
          :role="'isActive' in item ? 'menuitemradio' : 'menuitem'"
          :aria-checked="item.isActive"
          class="flex items-center w-full gap-2 px-2 py-2 text-sm rounded-lg text-start hover:bg-n-alpha-2 focus-visible:bg-n-alpha-2"
          :class="item.isDanger ? 'text-n-ruby-11' : 'text-n-slate-12'"
          @click="choose(item, hide)"
        >
          <Icon :icon="item.icon" class="size-4 shrink-0" />
          <span class="flex-1">{{ item.label }}</span>
          <Icon
            v-if="item.isActive"
            icon="i-lucide-check"
            class="size-4 shrink-0"
          />
        </button>
      </div>
    </template>
  </Popover>
</template>
