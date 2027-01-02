<script setup>
import { computed, onMounted, watch, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useSidebarContext } from './provider';
import { useRoute, useRouter } from 'vue-router';
import { findActiveEntry, screensOf } from 'dashboard/helper/navigationAreas';
import Policy from 'dashboard/components/policy.vue';
import SidebarGroupHeader from './SidebarGroupHeader.vue';
import SidebarGroupLeaf from './SidebarGroupLeaf.vue';
import SidebarSubGroup from './SidebarSubGroup.vue';
import SidebarGroupEmptyLeaf from './SidebarGroupEmptyLeaf.vue';

const props = defineProps({
  name: { type: String, required: true },
  label: { type: String, required: true },
  icon: { type: [String, Object, Function], default: null },
  to: { type: Object, default: null },
  activeOn: { type: Array, default: () => [] },
  children: { type: Array, default: undefined },
  getterKeys: { type: Object, default: () => ({}) },
  // What waits under a group, shown on its name while the group is closed.
  unreadCount: { type: Number, default: 0 },
});

// An entry also says things only the menu needs (its tabs, for one).
defineOptions({ inheritAttrs: false });

const {
  expandedItem,
  setExpandedItem,
  resolvePath,
  resolvePermissions,
  resolveFeatureFlag,
  isAllowed,
  isMobile,
} = useSidebarContext();

const { locale } = useI18n();
const route = useRoute();
const router = useRouter();
const isExpanded = computed(() => expandedItem.value === props.name);
const isExpandable = computed(() => props.children);
const hasChildren = computed(
  () => Array.isArray(props.children) && props.children.length > 0
);

const hasAccessibleSubChildren = child => {
  return child.children?.some(
    subChild => subChild.to && isAllowed(subChild.to)
  );
};

const visibleChildren = computed(() => {
  if (!hasChildren.value) return [];

  return props.children.filter(child => {
    if (child.children) return hasAccessibleSubChildren(child);

    return child.to && isAllowed(child.to);
  });
});

const accessibleItems = computed(() => {
  if (!hasChildren.value) return [];

  return screensOf(visibleChildren.value).filter(
    child => child.to && isAllowed(child.to)
  );
});

const hasAccessibleChildren = computed(() => {
  return visibleChildren.value.length > 0;
});

const isLastVisibleChild = child => {
  const lastChild = visibleChildren.value[visibleChildren.value.length - 1];
  return lastChild === child;
};

const isActive = computed(() => {
  if (props.to) {
    if (route.path === resolvePath(props.to)) return true;

    return props.activeOn.includes(route.name);
  }

  return false;
});

const activeChild = computed(() =>
  findActiveEntry(screensOf(props.children || []), route, resolvePath)
);

const hasActiveChild = computed(() => {
  return activeChild.value !== undefined;
});

// A closed group still lists the open screen: when that is the entry with the
// number of the group, the name does not repeat it.
const closedCount = computed(() =>
  activeChild.value?.isGroupCount ? 0 : props.unreadCount
);

// On a phone the longer lists (folders, teams, channels, labels) wait behind
// one row, unless the open screen is one of them.
const subGroups = computed(() =>
  visibleChildren.value.filter(({ children }) => children)
);
const areSubGroupsOpen = ref(false);
const isInSubGroup = computed(() =>
  subGroups.value.some(({ children }) =>
    children.some(({ name }) => name === activeChild.value?.name)
  )
);
const areSubGroupsFolded = computed(
  () =>
    isMobile.value &&
    subGroups.value.length > 0 &&
    !areSubGroupsOpen.value &&
    !isInSubGroup.value
);
const subGroupsLabel = computed(() =>
  new Intl.ListFormat(locale.value.replace('_', '-')).format(
    subGroups.value.map(({ label }) => label)
  )
);

// Groups that only hold children link to their first accessible child
const linkTo = computed(() => props.to ?? accessibleItems.value[0]?.to);

const toggleTrigger = () => {
  if (!hasChildren.value && props.to) {
    router.push(props.to);
  } else if (
    // On a phone a tap only unfolds the group: opening a screen closes the menu.
    !isMobile.value &&
    hasAccessibleChildren.value &&
    !hasActiveChild.value
  ) {
    router.push(accessibleItems.value[0].to);
    if (isExpanded.value) return;
  }
  setExpandedItem(props.name);
};

const expandOnActiveChild = () => {
  if (hasActiveChild.value && !isExpanded.value) setExpandedItem(props.name);
};

onMounted(async () => {
  await nextTick();
  expandOnActiveChild();
});

watch(hasActiveChild, expandOnActiveChild, { once: true });
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <Policy
    v-if="!hasChildren || hasAccessibleChildren"
    :permissions="resolvePermissions(to)"
    :feature-flag="resolveFeatureFlag(to)"
    as="li"
    class="grid gap-1 text-sm cursor-pointer select-none min-w-0"
  >
    <SidebarGroupHeader
      :icon
      :name
      :label
      :to="linkTo"
      :getter-keys="getterKeys"
      :unread-count="closedCount"
      :is-active="isActive"
      :has-active-child="hasActiveChild"
      :expandable="hasChildren"
      :is-expanded="isExpanded"
      @toggle="toggleTrigger"
      @fold="setExpandedItem(name)"
    />
    <ul
      v-if="hasChildren"
      v-show="isExpanded || hasActiveChild"
      class="grid m-0 list-none min-w-0"
    >
      <template v-for="child in visibleChildren" :key="child.name">
        <template v-if="child.children">
          <SidebarSubGroup
            v-if="!areSubGroupsFolded"
            :name="`${name}:${child.name}`"
            :label="child.label"
            :icon="child.icon"
            :children="child.children"
            :collapsible="child.collapsible"
            :show-tree-line="child.showTreeLine"
            :end-tree-line="child.showTreeLine && isLastVisibleChild(child)"
            :is-expanded="isExpanded"
            :active-child="activeChild"
            :sort-options="child.sortOptions"
            :active-sort="child.activeSort"
            @update-sort="child.onSortChange"
          />
        </template>
        <SidebarGroupLeaf
          v-else-if="isAllowed(child.to)"
          v-show="isExpanded || activeChild?.name === child.name"
          v-bind="child"
          :active="activeChild?.name === child.name"
        />
      </template>
      <li v-if="areSubGroupsFolded" v-show="isExpanded" class="ps-2 ms-3">
        <button
          type="button"
          class="flex items-center w-full gap-2 px-2 py-2.5 text-[15px] rounded-lg text-start text-n-slate-11 hover:bg-n-alpha-2"
          aria-expanded="false"
          data-more-lists
          @click="areSubGroupsOpen = true"
        >
          <span class="flex-1 min-w-0 break-words">{{ subGroupsLabel }}</span>
          <span class="flex-shrink-0 i-lucide-chevron-down size-4" />
        </button>
      </li>
    </ul>
    <ul v-else-if="isExpandable && isExpanded">
      <SidebarGroupEmptyLeaf />
    </ul>
  </Policy>
</template>
