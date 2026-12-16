<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useDebounceFn } from '@vueuse/core';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import FilterMenu from './FilterMenu.vue';
import {
  NO_VALUE,
  PRIORITIES,
  PRIORITY_ICONS,
  SEARCH_DEBOUNCE_MS,
} from '../helpers/constants';
import { hasActiveFilters } from '../helpers/boardState';
import { useFunnelFormat } from '../composables/useFunnelFormat';

const props = defineProps({
  agents: { type: Array, default: () => [] },
});

const filters = defineModel({ type: Object, required: true });

const { t } = useI18n();
const { priorityLabel } = useFunnelFormat();

const search = ref(filters.value.q || '');

const update = changes => {
  filters.value = { ...filters.value, ...changes };
};

const pushSearch = useDebounceFn(
  value => update({ q: value }),
  SEARCH_DEBOUNCE_MS
);

watch(search, value => pushSearch(value));

const assigneeLabel = computed(() => {
  const { assigneeId } = filters.value;
  if (!assigneeId) return t('CRM_FUNNELS.FILTERS.ASSIGNEE');
  if (assigneeId === NO_VALUE) return t('CRM_FUNNELS.UNASSIGNED');
  const agent = props.agents.find(item => item.id === assigneeId);
  return (
    agent?.available_name || agent?.name || t('CRM_FUNNELS.FILTERS.ASSIGNEE')
  );
});

const assigneeItems = computed(() => [
  {
    label: t('CRM_FUNNELS.FILTERS.ANY_ASSIGNEE'),
    value: null,
    action: 'filter',
    isSelected: !filters.value.assigneeId,
  },
  {
    label: t('CRM_FUNNELS.UNASSIGNED'),
    value: NO_VALUE,
    action: 'filter',
    icon: 'i-lucide-user-x',
    isSelected: filters.value.assigneeId === NO_VALUE,
  },
  ...props.agents.map(agent => ({
    label: agent.available_name || agent.name,
    value: agent.id,
    action: 'filter',
    thumbnail: {
      name: agent.available_name || agent.name,
      src: agent.thumbnail,
    },
    isSelected: filters.value.assigneeId === agent.id,
  })),
]);

const priorityText = computed(() => {
  const { priority } = filters.value;
  if (!priority) return t('CRM_FUNNELS.FILTERS.PRIORITY');
  if (priority === NO_VALUE) return t('CRM_FUNNELS.NO_PRIORITY');
  return priorityLabel(priority);
});

const priorityItems = computed(() => [
  {
    label: t('CRM_FUNNELS.FILTERS.ANY_PRIORITY'),
    value: null,
    action: 'filter',
    isSelected: !filters.value.priority,
  },
  {
    label: t('CRM_FUNNELS.NO_PRIORITY'),
    value: NO_VALUE,
    action: 'filter',
    isSelected: filters.value.priority === NO_VALUE,
  },
  ...PRIORITIES.map(priority => ({
    label: priorityLabel(priority),
    value: priority,
    action: 'filter',
    icon: PRIORITY_ICONS[priority],
    isSelected: filters.value.priority === priority,
  })),
]);

const isActive = computed(() => hasActiveFilters(filters.value));

const clear = () => {
  search.value = '';
  filters.value = { q: '', assigneeId: null, priority: null, mine: false };
};
</script>

<template>
  <div class="flex flex-wrap items-center gap-2">
    <label
      class="flex items-center gap-2 h-8 px-2 rounded-lg outline outline-1 -outline-offset-1 outline-n-weak focus-within:outline-n-blue-9 bg-n-surface-1 w-64 max-w-full"
    >
      <Icon
        icon="i-lucide-search"
        class="size-4 text-n-slate-10 flex-shrink-0"
      />
      <span class="sr-only">{{ t('CRM_FUNNELS.FILTERS.SEARCH_LABEL') }}</span>
      <input
        v-model="search"
        type="search"
        class="reset-base w-full min-w-0 text-sm bg-transparent border-0 outline-none text-n-slate-12 placeholder:text-n-slate-10 !mb-0 !p-0 h-auto"
        :placeholder="t('CRM_FUNNELS.FILTERS.SEARCH_PLACEHOLDER')"
      />
    </label>
    <FilterMenu
      :label="assigneeLabel"
      icon="i-lucide-user-round"
      :items="assigneeItems"
      :active="!!filters.assigneeId"
      :show-search="agents.length > 6"
      @select="item => update({ assigneeId: item.value })"
    />
    <FilterMenu
      :label="priorityText"
      icon="i-lucide-signal"
      :items="priorityItems"
      :active="!!filters.priority"
      @select="item => update({ priority: item.value })"
    />
    <Button
      :label="t('CRM_FUNNELS.FILTERS.MINE')"
      icon="i-lucide-user-check"
      size="sm"
      color="slate"
      :variant="filters.mine ? 'faded' : 'ghost'"
      type="button"
      :aria-pressed="filters.mine ? 'true' : 'false'"
      @click="update({ mine: !filters.mine })"
    />
    <Button
      v-if="isActive"
      :label="t('CRM_FUNNELS.FILTERS.CLEAR')"
      icon="i-lucide-x"
      size="sm"
      color="slate"
      variant="link"
      type="button"
      @click="clear"
    />
  </div>
</template>
