<script setup>
// The narrow strip that is always on the screen: the overview, one icon per
// area and, at the bottom, the settings and the person's menu. A system
// without areas lists its screens in `entries`.
import SidebarRailItem from './SidebarRailItem.vue';

defineProps({
  // Entries outside the areas: { label, icon, to, count, isActive }.
  overview: { type: Object, default: null },
  needsYou: { type: Object, default: null },
  // The same, with a `key` each: the screens of a system without areas.
  entries: { type: Array, default: () => [] },
  // Absent for someone who may not open any settings.
  settings: { type: Object, default: null },
  // [{ name, label, icon, to, count }]
  areas: { type: Array, required: true },
  activeArea: { type: String, default: '' },
  label: { type: String, required: true },
});

// `hover` carries the area under the mouse, or null outside of them.
const emit = defineEmits(['hover', 'select']);
</script>

<template>
  <div
    class="flex flex-col flex-shrink-0 items-center w-24 h-full px-1.5 pt-3 pb-1.5 gap-1 bg-n-slate-2 border-e border-n-weak"
    data-area-rail
  >
    <div class="flex flex-shrink-0 justify-center mb-1.5">
      <slot name="top" />
    </div>
    <!-- The way to the other systems, above the menu of this one. -->
    <div
      v-if="$slots.system"
      class="flex-shrink-0 w-full"
      @mouseenter="emit('hover', null)"
    >
      <slot name="system" />
    </div>
    <nav
      class="flex-1 w-full min-h-0 overflow-y-auto no-scrollbar"
      :aria-label="label"
    >
      <ul class="flex flex-col gap-1 p-0 m-0 list-none">
        <SidebarRailItem
          v-if="overview"
          v-bind="overview"
          data-rail-item="overview"
          @mouseenter="emit('hover', null)"
        />
        <SidebarRailItem
          v-if="needsYou"
          v-bind="needsYou"
          data-rail-item="needs-you"
          @mouseenter="emit('hover', null)"
        />
        <SidebarRailItem
          v-for="entry in entries"
          :key="entry.key"
          :label="entry.label"
          :icon="entry.icon"
          :to="entry.to"
          :count="entry.count"
          :is-active="entry.isActive"
          :data-rail-item="entry.key"
          @mouseenter="emit('hover', null)"
        />
        <SidebarRailItem
          v-for="area in areas"
          :key="area.name"
          :label="area.label"
          :icon="area.icon"
          :to="area.to"
          :count="area.count"
          :is-active="area.name === activeArea"
          :data-rail-item="area.name"
          @mouseenter="emit('hover', area.name)"
          @click="emit('select', area.name)"
        />
      </ul>
    </nav>
    <div
      class="flex flex-col flex-shrink-0 items-center w-full gap-1 pt-1"
      @mouseenter="emit('hover', null)"
    >
      <slot name="tools" />
      <ul v-if="settings" class="w-full p-0 m-0 list-none">
        <SidebarRailItem v-bind="settings" data-rail-item="settings" />
      </ul>
      <slot name="profile" />
    </div>
  </div>
</template>
