<script setup>
import { computed, ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { onClickOutside } from '@vueuse/core';

import { usePolicy } from 'dashboard/composables/usePolicy';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import { CALL_SITUATION_FILTERS } from '../callSituation';
import {
  CUSTOM_PERIOD,
  DIRECTIONS,
  PERIODS,
  SOURCES,
  inboxChannel,
} from '../useCallLogFilters';

const props = defineProps({
  filters: { type: Object, required: true },
  // Inboxes and agents that have calls this person can see.
  options: { type: Object, required: true },
  activeCount: { type: Number, default: 0 },
  sort: { type: String, required: true },
});

const emit = defineEmits(['change', 'update:sort']);

const situation = defineModel('situation', { type: String, default: '' });

const { t } = useI18n();
const { can } = usePolicy();

// Phones show the filters only when asked for: the list comes first.
const isOpen = ref(false);
const rootRef = ref(null);
onClickOutside(rootRef, () => {
  isOpen.value = false;
});
const panelId = `call-log-filters-${useId()}`;

const choices = (group, values) =>
  values.map(value => ({
    value,
    label: t(`CALL_LOG.${group}.${(value || 'ALL').toUpperCase()}`),
  }));

// A filter from a shared link may have no option here; without one the box would be blank.
const withCurrent = (options, current, label) =>
  !current || options.some(({ value }) => value === current)
    ? options
    : [...options, { value: current, label }];

const channelGroups = computed(() => {
  const inboxes = props.options.inboxes.map(({ id, name }) => ({
    value: inboxChannel(id),
    label: name,
  }));
  const { channel } = props.filters;
  const unknown = channel && !SOURCES.includes(channel) ? channel : '';
  return [
    {
      label: t('CALL_LOG.FILTERS.CHANNEL'),
      options: choices('CHANNELS', ['', ...SOURCES]),
    },
    {
      label: t('CALL_LOG.FILTERS.INBOX'),
      options: withCurrent(inboxes, unknown, t('CALL_LOG.FILTERS.OTHER_INBOX')),
    },
  ].filter(({ options }) => options.length);
});

const selects = computed(() => [
  {
    key: 'period',
    options: choices('PERIODS', ['', ...PERIODS]),
  },
  { key: 'channel', groups: channelGroups.value },
  {
    key: 'direction',
    options: choices('DIRECTIONS', ['', ...DIRECTIONS]),
  },
  {
    key: 'agent',
    options: withCurrent(
      [
        { value: '', label: t('CALL_LOG.FILTERS.ALL_AGENTS') },
        ...props.options.agents.map(({ id, name }) => ({
          value: String(id),
          label: name,
        })),
      ],
      props.filters.agent,
      t('CALL_LOG.FILTERS.OTHER_AGENT')
    ),
  },
]);

const situationOptions = computed(() =>
  choices('SITUATIONS', ['', ...CALL_SITUATION_FILTERS])
);

const sortOptions = computed(() =>
  [
    ['-created_at', 'NEWEST'],
    ['created_at', 'OLDEST'],
    ['-duration', 'LONGEST'],
    ['duration', 'SHORTEST'],
  ].map(([value, key]) => ({ value, label: t(`CALL_LOG.SORT.${key}`) }))
);

const change = (key, value) => {
  // The dates only count for the period that the person sets.
  const dates =
    key === 'period' && value !== CUSTOM_PERIOD ? { from: '', to: '' } : {};
  emit('change', { [key]: value, ...dates });
};

const setSort = value =>
  emit('update:sort', {
    sort: value.replace(/^-/, ''),
    order: value.startsWith('-') ? '-' : '',
  });

const selectClass = 'w-full md:w-fit [&>select]:w-full md:[&>select]:max-w-52';
</script>

<template>
  <div
    ref="rootRef"
    class="relative flex flex-col gap-2"
    @keydown.esc="isOpen = false"
  >
    <Button
      type="button"
      size="sm"
      variant="faded"
      color="slate"
      icon="i-lucide-sliders-horizontal"
      :label="
        activeCount
          ? t('CALL_LOG.FILTERS.TOGGLE_COUNT', { count: activeCount })
          : t('CALL_LOG.FILTERS.TOGGLE')
      "
      :aria-expanded="isOpen"
      :aria-controls="panelId"
      class="self-start md:hidden"
      data-testid="call-log-filters-toggle"
      @click="isOpen = !isOpen"
    />
    <div
      :id="panelId"
      role="group"
      :aria-label="t('CALL_LOG.FILTERS.TOGGLE')"
      class="flex-col gap-2 max-md:absolute max-md:top-full max-md:inset-x-0 max-md:z-10 max-md:mt-1 max-md:p-3 max-md:rounded-xl max-md:shadow-lg max-md:bg-n-surface-1 max-md:outline max-md:outline-1 max-md:outline-n-weak max-md:max-h-[60dvh] max-md:overflow-y-auto md:flex md:flex-row md:flex-wrap md:items-center"
      :class="isOpen ? 'flex' : 'hidden'"
      data-testid="call-log-filters"
    >
      <Select
        v-for="select in selects"
        :key="select.key"
        :model-value="filters[select.key]"
        :options="select.options"
        :groups="select.groups"
        :aria-label="t(`CALL_LOG.FILTERS.${select.key.toUpperCase()}`)"
        :class="selectClass"
        :data-testid="`call-log-filter-${select.key}`"
        @update:model-value="change(select.key, $event)"
      />
      <Select
        v-model="situation"
        :options="situationOptions"
        :aria-label="t('CALL_LOG.FILTERS.SITUATION')"
        :class="selectClass"
        data-testid="call-log-filter-situation"
      />
      <!-- The table sorts by its columns; the compact list has none. -->
      <Select
        :model-value="sort"
        :options="sortOptions"
        :aria-label="t('CALL_LOG.SORT.LABEL')"
        class="lg:hidden"
        :class="selectClass"
        data-testid="call-log-sort"
        @update:model-value="setSort"
      />
      <template v-if="filters.period === CUSTOM_PERIOD">
        <label
          v-for="edge in ['from', 'to']"
          :key="edge"
          class="flex flex-col min-w-0 gap-1 text-sm md:flex-row md:items-center md:gap-2 text-n-slate-11"
        >
          {{ t(`CALL_LOG.FILTERS.${edge.toUpperCase()}`) }}
          <input
            type="date"
            :value="filters[edge]"
            :min="edge === 'to' ? filters.from : undefined"
            :max="edge === 'from' ? filters.to : undefined"
            class="w-full !mb-0 px-3 py-2 text-sm border-0 rounded-lg outline outline-1 -outline-offset-1 !bg-n-surface-1 outline-n-weak text-n-slate-12 focus:outline-n-blue-9 md:w-40 !h-auto dark:[color-scheme:dark]"
            :data-testid="`call-log-filter-${edge}`"
            @change="change(edge, $event.target.value)"
          />
        </label>
      </template>
      <label
        v-if="can('call_recording')"
        class="flex items-center gap-2 py-2 text-sm cursor-pointer text-n-slate-12"
      >
        <Checkbox
          :model-value="Boolean(filters.recorded)"
          class="shrink-0"
          data-testid="call-log-filter-recorded"
          @change="change('recorded', $event.target.checked ? '1' : '')"
        />
        {{ t('CALL_LOG.FILTERS.RECORDED') }}
      </label>
    </div>
  </div>
</template>
