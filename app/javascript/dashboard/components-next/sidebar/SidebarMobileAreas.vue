<script setup>
// The menu on a phone, in two steps: the list of areas and, after a tap, the
// screens of that area with a way back. A system without areas lists its
// screens in `entries`, in a single step.
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'next/icon/Icon.vue';
import SidebarAreaPanel from './SidebarAreaPanel.vue';
import SidebarUnreadBadge from './SidebarUnreadBadge.vue';

const props = defineProps({
  isOpen: { type: Boolean, default: false },
  overview: { type: Object, default: null },
  needsYou: { type: Object, default: null },
  // The same, with a `key` each: the screens of a system without areas.
  entries: { type: Array, default: () => [] },
  // Absent for someone who may not open any settings.
  settings: { type: Object, default: null },
  // [{ name, label, icon, count, items }]
  areas: { type: Array, required: true },
  activeArea: { type: String, default: '' },
});

const emit = defineEmits(['close']);

// The entries outside the areas, above them.
const links = computed(() =>
  [
    { key: 'overview', ...props.overview },
    { key: 'needs-you', ...props.needsYou },
    ...props.entries,
  ].filter(entry => entry.to)
);

const { t } = useI18n();

const openName = ref(null);
const container = ref(null);
const openArea = computed(() =>
  props.areas.find(({ name }) => name === openName.value)
);

// It always opens on the list of areas.
watch(
  () => props.isOpen,
  () => {
    openName.value = null;
  }
);

const focusOn = async selector => {
  await nextTick();
  container.value?.querySelector(selector)?.focus();
};

const openAreaScreens = name => {
  openName.value = name;
  focusOn('[data-areas-back]');
};

const goBack = () => {
  const name = openName.value;
  openName.value = null;
  focusOn(`[data-area="${name}"]`);
};
</script>

<template>
  <div ref="container" class="flex flex-col h-full min-w-0">
    <header class="flex items-center flex-shrink-0 gap-2 px-4 pt-3 pb-2">
      <slot name="account" />
      <button
        type="button"
        class="grid flex-shrink-0 rounded-lg place-content-center size-10 text-n-slate-11 hover:bg-n-alpha-2 ms-auto"
        :aria-label="t('NAV_HUB.AREAS.CLOSE')"
        data-menu-close
        @click="emit('close')"
      >
        <span class="i-lucide-x size-5" />
      </button>
    </header>
    <!-- The way to the other systems, above the menu of this one. -->
    <div
      v-if="$slots.system"
      class="flex-shrink-0 px-2 pb-2"
      @click="emit('close')"
    >
      <slot name="system" />
    </div>
    <div
      v-if="$slots.search"
      class="flex-shrink-0 px-4 pb-3"
      @click="emit('close')"
    >
      <slot name="search" />
    </div>
    <div class="flex-1 min-h-0 px-2 pb-4 overflow-y-auto">
      <template v-if="openArea">
        <button
          type="button"
          class="flex items-center w-full gap-3 px-2 py-2.5 mb-1 text-lg font-semibold rounded-lg text-start text-n-slate-12 hover:bg-n-alpha-2"
          :aria-label="t('NAV_HUB.AREAS.BACK_FROM', { area: openArea.label })"
          data-areas-back
          @click="goBack"
        >
          <span
            class="flex-shrink-0 i-lucide-arrow-left rtl:i-lucide-arrow-right size-5"
          />
          <span class="min-w-0 break-words">{{ openArea.label }}</span>
        </button>
        <SidebarAreaPanel
          :key="openArea.name"
          :label="openArea.label"
          :items="openArea.items"
          hide-title
          @choose="emit('close')"
        />
      </template>
      <nav v-else :aria-label="t('NAV_HUB.AREAS.LABEL')">
        <ul class="flex flex-col gap-0.5 p-0 m-0 list-none">
          <li v-for="entry in links" :key="entry.key">
            <RouterLink
              :to="entry.to"
              :aria-current="entry.isActive ? 'page' : undefined"
              class="flex items-center gap-3 px-2.5 py-3 text-base rounded-lg min-w-0"
              :class="
                entry.isActive
                  ? 'bg-n-blue-4 text-n-blue-11 font-medium'
                  : 'text-n-slate-12 hover:bg-n-alpha-2'
              "
              :data-area="entry.key"
              @click="emit('close')"
            >
              <Icon :icon="entry.icon" class="flex-shrink-0 size-5" />
              <span class="flex-1 min-w-0 break-words">
                {{ entry.label }}
              </span>
              <SidebarUnreadBadge :count="entry.count" />
              <span
                class="flex-shrink-0 i-lucide-arrow-right rtl:i-lucide-arrow-left size-4 text-n-slate-10"
              />
            </RouterLink>
          </li>
          <li v-for="area in areas" :key="area.name">
            <button
              type="button"
              class="flex items-center w-full gap-3 px-2.5 py-3 text-base rounded-lg min-w-0 text-start"
              :class="
                area.name === activeArea
                  ? 'bg-n-blue-4 text-n-blue-11 font-medium'
                  : 'text-n-slate-12 hover:bg-n-alpha-2'
              "
              :data-area="area.name"
              @click="openAreaScreens(area.name)"
            >
              <Icon :icon="area.icon" class="flex-shrink-0 size-5" />
              <span class="flex-1 min-w-0 break-words">{{ area.label }}</span>
              <SidebarUnreadBadge :count="area.count" />
              <span
                class="flex-shrink-0 i-lucide-chevron-right rtl:i-lucide-chevron-left size-4 text-n-slate-10"
              />
            </button>
          </li>
        </ul>
      </nav>
      <slot name="extra" />
    </div>
    <footer
      class="relative flex items-center flex-shrink-0 gap-2 px-4 py-2 border-t border-n-weak"
    >
      <RouterLink
        v-if="settings"
        :to="settings.to"
        :aria-current="settings.isActive ? 'page' : undefined"
        class="flex items-center gap-2 px-2 py-2.5 text-base rounded-lg"
        :class="
          settings.isActive
            ? 'bg-n-blue-4 text-n-blue-11 font-medium'
            : 'text-n-slate-12 hover:bg-n-alpha-2'
        "
        data-area="settings"
        @click="emit('close')"
      >
        <Icon :icon="settings.icon" class="flex-shrink-0 size-5" />
        {{ settings.label }}
      </RouterLink>
      <slot name="profile" />
    </footer>
  </div>
</template>
