<script setup>
import { computed } from 'vue';
import { useRouter } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store.js';
import Icon from 'next/icon/Icon.vue';
import SidebarUnreadBadge from './SidebarUnreadBadge.vue';

const props = defineProps({
  to: { type: [Object, String], default: '' },
  label: { type: String, default: '' },
  icon: { type: [String, Object], default: '' },
  expandable: { type: Boolean, default: false },
  isExpanded: { type: Boolean, default: false },
  isActive: { type: Boolean, default: false },
  hasActiveChild: { type: Boolean, default: false },
  getterKeys: { type: Object, default: () => ({}) },
  unreadCount: { type: Number, default: 0 },
});

// `toggle`: the name was clicked. `fold`: the arrow of an open group.
const emit = defineEmits(['toggle', 'fold']);

const router = useRouter();
const showBadge = useMapGetter(props.getterKeys.badge);
const dynamicCount = useMapGetter(props.getterKeys.count);
// An open group shows its numbers on its own lists.
const count = computed(() => {
  if (!props.expandable) return dynamicCount.value || 0;
  return props.isExpanded || props.hasActiveChild ? 0 : props.unreadCount;
});

// A real link so Cmd/Ctrl-click opens it in a new tab; a plain click keeps
// the in-app toggle instead of following the href.
const href = computed(() => (props.to ? router.resolve(props.to).href : null));

const onClick = event => {
  if (event.metaKey || event.altKey || event.ctrlKey || event.shiftKey) return;
  event.preventDefault();
  emit('toggle');
};
</script>

<template>
  <component
    :is="to ? 'a' : 'div'"
    class="flex items-center gap-2 px-2 py-1.5 rounded-lg min-h-8 min-w-0 max-md:min-h-11 max-md:gap-3 max-md:px-2.5"
    role="button"
    :aria-expanded="expandable ? isExpanded || hasActiveChild : null"
    draggable="false"
    :href="href"
    :title="label"
    :class="{
      'text-n-blue-11 bg-n-blue-4 font-medium': isActive && !hasActiveChild,
      'text-n-slate-12 font-medium': hasActiveChild,
      'text-n-slate-11 hover:bg-n-alpha-2': !isActive && !hasActiveChild,
    }"
    @click.stop="onClick"
  >
    <div v-if="icon" class="relative flex flex-shrink-0 items-center gap-2">
      <Icon :icon="icon" class="size-4 max-md:size-5" />
      <span
        v-if="showBadge"
        class="size-2 -top-px ltr:-right-px rtl:-left-px bg-n-brand absolute rounded-full border border-n-solid-2"
      />
    </div>
    <span
      class="flex-1 min-w-0 text-sm leading-tight break-words max-md:text-base max-md:leading-tight"
    >
      {{ label }}
    </span>
    <SidebarUnreadBadge :count="count" />
    <span
      v-if="expandable"
      v-show="isExpanded"
      class="flex-shrink-0 i-lucide-chevron-up size-3 max-md:size-4"
      @click.stop.prevent="emit('fold')"
    />
  </component>
</template>
