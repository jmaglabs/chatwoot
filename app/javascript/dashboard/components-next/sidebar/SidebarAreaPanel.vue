<script setup>
// The screens of one area: its daily screens and "See all" at the end.
import { onMounted } from 'vue';
import { useSidebarContext } from './provider';
import SidebarGroup from './SidebarGroup.vue';

const props = defineProps({
  label: { type: String, required: true },
  items: { type: Array, required: true },
  // The phone shows the name of the area next to the way back.
  hideTitle: { type: Boolean, default: false },
});

// The person chose a screen: a link was opened, not just a group unfolded.
const emit = defineEmits(['choose']);

const { expandedItem, setExpandedItem } = useSidebarContext();

const onClick = event => {
  const link = event.target.closest?.('a[href]');
  if (!link || link.hasAttribute('aria-expanded')) return;
  if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
  // Only after the link handled the click: on a real one Vue re-renders between
  // listeners, and a panel closed by then never gets to open the screen.
  setTimeout(() => emit('choose'));
};

// The conversation lists come first in their area and start open.
onMounted(() => {
  const [first] = props.items;
  const hasOpenItem = props.items.some(
    ({ name }) => name === expandedItem.value
  );
  if (first?.children && !hasOpenItem) setExpandedItem(first.name);
});
</script>

<template>
  <nav :aria-label="label" @click.capture="onClick">
    <h2
      v-if="!hideTitle"
      class="px-2 pt-0.5 pb-2 m-0 text-[15px] font-semibold break-words text-n-slate-12"
    >
      {{ label }}
    </h2>
    <ul class="flex flex-col gap-0.5 p-0 m-0 list-none min-w-0">
      <SidebarGroup v-for="item in items" :key="item.name" v-bind="item" />
    </ul>
  </nav>
</template>
