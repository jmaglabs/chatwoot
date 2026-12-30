<script setup>
// One place of the rail: icon, name and how many things wait there.
import Icon from 'next/icon/Icon.vue';
import SidebarUnreadBadge from './SidebarUnreadBadge.vue';

defineProps({
  label: { type: String, required: true },
  icon: { type: [String, Object], required: true },
  to: { type: Object, required: true },
  count: { type: Number, default: 0 },
  isActive: { type: Boolean, default: false },
});
</script>

<template>
  <li class="w-full min-w-0">
    <RouterLink
      :to="to"
      :aria-current="isActive ? 'true' : undefined"
      class="relative flex flex-col items-center w-full min-w-0 gap-1 pt-2 pb-1.5 text-center rounded-[10px] focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
      :class="
        isActive
          ? 'bg-n-blue-4 text-n-blue-11 font-medium'
          : 'text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12'
      "
      draggable="false"
    >
      <Icon :icon="icon" class="flex-shrink-0 size-5" />
      <span
        class="max-w-full text-[11px] leading-[1.2] tracking-tight break-words"
      >
        {{ label }}
      </span>
      <SidebarUnreadBadge
        :count="count"
        class="absolute top-[3px] start-[calc(50%+6px)] !h-4 !min-w-4"
      />
    </RouterLink>
  </li>
</template>
