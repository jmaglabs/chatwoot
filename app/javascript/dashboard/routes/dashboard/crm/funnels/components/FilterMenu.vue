<script setup>
import { ref } from 'vue';
import { vOnClickOutside } from '@vueuse/components';
import Button from 'dashboard/components-next/button/Button.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';

// A button that opens a menu of choices (filters, funnel switcher). Not a form
// select: nothing is chosen until the user picks an item.
defineProps({
  label: { type: String, required: true },
  icon: { type: String, default: '' },
  items: { type: Array, default: () => [] },
  active: { type: Boolean, default: false },
  showSearch: { type: Boolean, default: false },
  alignEnd: { type: Boolean, default: false },
  title: { type: String, default: '' },
});

const emit = defineEmits(['select']);

const isOpen = ref(false);

const close = () => {
  isOpen.value = false;
};

const onAction = item => {
  close();
  emit('select', item);
};
</script>

<template>
  <div v-on-click-outside="close" class="relative" @keydown.esc="close">
    <Button
      :label="label"
      :icon="icon"
      size="sm"
      color="slate"
      :variant="active ? 'faded' : 'ghost'"
      :title="title || undefined"
      type="button"
      aria-haspopup="menu"
      :aria-expanded="isOpen"
      @click="isOpen = !isOpen"
    />
    <DropdownMenu
      v-if="isOpen"
      :menu-items="items"
      :show-search="showSearch"
      class="mt-1 top-full w-64 max-h-80"
      :class="alignEnd ? 'ltr:right-0 rtl:left-0' : 'ltr:left-0 rtl:right-0'"
      @action="onAction"
    />
  </div>
</template>
