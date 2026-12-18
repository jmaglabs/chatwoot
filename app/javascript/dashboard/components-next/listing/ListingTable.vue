<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useElementSize } from '@vueuse/core';

import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// The one list of the CRM: contacts, leads and companies. A table where it fits and a
// compact list where it does not, with the same cells in both.
const props = defineProps({
  // [{ key, label, sortKey, sortDescendingFirst, width, foldBelow, isEmpty(row), showLabel, isTableOnly }]
  // The first column is the title of the row. `width` is the class with the smallest width.
  // `isTableOnly` is for a column whose value the title already shows in the compact list.
  // Where the table is narrower than `foldBelow`, the column goes under the title.
  // `isEmpty` hides the cell and `showLabel` shows its name in the compact list.
  columns: { type: Array, required: true },
  rows: { type: Array, required: true },
  caption: { type: String, required: true },
  rowName: { type: Function, required: true },
  // Null when there is nothing to open for the row.
  rowRoute: { type: Function, required: true },
  // Rows with more to show: the `details` slot goes under them, as wide as the list.
  hasDetails: { type: Function, default: () => false },
  isSelected: { type: Function, default: () => false },
  isPageSelected: { type: Boolean, default: false },
  isPagePartlySelected: { type: Boolean, default: false },
  activeSort: { type: String, default: '' },
  activeOrdering: { type: String, default: '' },
  isLoading: { type: Boolean, default: false },
  // Off for a person who has no action for the marked rows.
  isSelectable: { type: Boolean, default: true },
});

const emit = defineEmits(['toggleRow', 'togglePage', 'update:sort']);

const COMPACT_BELOW = 880;

const { t } = useI18n();
const router = useRouter();

const containerRef = ref(null);
const { width } = useElementSize(containerRef);
const isCompact = computed(
  () => width.value > 0 && width.value < COMPACT_BELOW
);

const listColumns = computed(() => props.columns.filter(c => !c.isTableOnly));
const titleColumn = computed(() => listColumns.value[0]);
const detailColumns = computed(() => listColumns.value.slice(1));
const visibleDetails = row =>
  detailColumns.value.filter(column => !column.isEmpty?.(row));

const isSorted = column => column.sortKey === props.activeSort;
const ariaSort = column => {
  if (!column.sortKey) return undefined;
  if (!isSorted(column)) return 'none';
  return props.activeOrdering === '-' ? 'descending' : 'ascending';
};
const sortIcon = column => {
  if (!isSorted(column)) return 'i-lucide-chevrons-up-down';
  return props.activeOrdering === '-'
    ? 'i-lucide-arrow-down'
    : 'i-lucide-arrow-up';
};
const isFolded = column => width.value > 0 && width.value < column.foldBelow;
const tableColumns = computed(() => props.columns.filter(c => !isFolded(c)));
const foldedDetails = row => visibleDetails(row).filter(isFolded);

const sortBy = column => {
  const firstOrder = column.sortDescendingFirst ? '-' : '';
  const flipped = props.activeOrdering === '-' ? '' : '-';
  emit('update:sort', {
    sort: column.sortKey,
    order: isSorted(column) ? flipped : firstOrder,
  });
};

// The whole row opens the record, except over something that has its own click.
const openRow = (event, row) => {
  if (event.target.closest('a, button, input, label, [data-keep-row]')) return;
  if (window.getSelection()?.toString()) return;
  const address = props.rowRoute(row);
  if (address) router.push(address);
};
</script>

<template>
  <div
    ref="containerRef"
    class="w-full transition-opacity"
    :class="{ 'opacity-60': isLoading }"
    :aria-busy="isLoading"
  >
    <div v-if="isCompact" data-testid="listing-compact">
      <label
        v-if="isSelectable"
        class="sticky top-0 z-10 flex items-center gap-3 py-2.5 text-sm border-b cursor-pointer bg-n-surface-1 border-n-weak text-n-slate-11"
      >
        <Checkbox
          :model-value="isPageSelected"
          :indeterminate="isPagePartlySelected"
          class="shrink-0"
          @change="emit('togglePage', $event.target.checked)"
        />
        {{ t('LISTING.SELECT_PAGE') }}
      </label>
      <ul class="m-0 list-none divide-y divide-n-weak" :aria-label="caption">
        <li
          v-for="row in rows"
          :key="row.id"
          class="flex items-start gap-1 py-2.5"
          :class="{
            'bg-n-slate-3 dark:bg-n-solid-3': isSelected(row.id),
            'cursor-pointer': rowRoute(row),
          }"
          @click="openRow($event, row)"
        >
          <label v-if="isSelectable" class="py-2 cursor-pointer pe-2 shrink-0">
            <Checkbox
              :model-value="isSelected(row.id)"
              :label="t('LISTING.SELECT_ROW', { name: rowName(row) })"
              @change="emit('toggleRow', row.id, $event.target.checked)"
            />
          </label>
          <div class="flex flex-col flex-1 min-w-0 gap-1.5">
            <slot
              :name="`cell-${titleColumn.key}`"
              :row="row"
              :is-compact="true"
            />
            <dl class="flex flex-wrap items-center m-0 gap-x-3 gap-y-1">
              <div
                v-for="column in visibleDetails(row)"
                :key="column.key"
                class="flex items-baseline max-w-full min-w-0 gap-1 text-sm"
              >
                <dt
                  class="text-n-slate-11"
                  :class="{ 'sr-only': !column.showLabel }"
                >
                  {{ t('LISTING.FIELD', { name: column.label }) }}
                </dt>
                <dd class="min-w-0 m-0 text-n-slate-11">
                  <slot
                    :name="`cell-${column.key}`"
                    :row="row"
                    :is-compact="true"
                  />
                </dd>
              </div>
            </dl>
            <div v-if="hasDetails(row)" data-keep-row>
              <slot name="details" :row="row" />
            </div>
          </div>
          <div class="shrink-0" data-keep-row>
            <slot name="menu" :row="row" />
          </div>
        </li>
      </ul>
    </div>

    <table v-else class="w-full text-sm border-separate border-spacing-0">
      <caption class="sr-only">
        {{
          caption
        }}
      </caption>
      <thead>
        <tr>
          <th
            v-if="isSelectable"
            scope="col"
            class="sticky top-0 z-10 w-10 p-0 border-b bg-n-surface-1 border-n-weak"
          >
            <label class="block p-3 cursor-pointer">
              <Checkbox
                :model-value="isPageSelected"
                :indeterminate="isPagePartlySelected"
                :label="t('LISTING.SELECT_PAGE')"
                @change="emit('togglePage', $event.target.checked)"
              />
            </label>
          </th>
          <th
            v-for="column in tableColumns"
            :key="column.key"
            scope="col"
            :aria-sort="ariaSort(column)"
            class="sticky top-0 z-10 px-2 py-2 font-medium border-b text-start bg-n-surface-1 border-n-weak text-n-slate-11"
          >
            <button
              v-if="column.sortKey"
              type="button"
              class="inline-flex items-center gap-1 p-0 font-medium text-start hover:text-n-slate-12"
              :class="{ 'text-n-slate-12': isSorted(column) }"
              @click="sortBy(column)"
            >
              {{ column.label }}
              <Icon :icon="sortIcon(column)" class="size-3.5 shrink-0" />
            </button>
            <template v-else>{{ column.label }}</template>
          </th>
          <th
            scope="col"
            class="sticky top-0 z-10 w-12 border-b bg-n-surface-1 border-n-weak"
          >
            <span class="sr-only">{{ t('LISTING.ROW_ACTIONS') }}</span>
          </th>
        </tr>
      </thead>
      <tbody>
        <template v-for="row in rows" :key="row.id">
          <tr
            class="[&>td]:border-b [&>td]:border-n-weak"
            :class="[
              isSelected(row.id)
                ? 'bg-n-slate-3 dark:bg-n-solid-3'
                : 'hover:bg-n-alpha-1',
              { 'cursor-pointer': rowRoute(row) },
            ]"
            :data-testid="`listing-row-${row.id}`"
            @click="openRow($event, row)"
          >
            <td v-if="isSelectable" class="p-0">
              <label class="block p-3 cursor-pointer">
                <Checkbox
                  :model-value="isSelected(row.id)"
                  :label="t('LISTING.SELECT_ROW', { name: rowName(row) })"
                  @change="emit('toggleRow', row.id, $event.target.checked)"
                />
              </label>
            </td>
            <td
              v-for="column in tableColumns"
              :key="column.key"
              class="px-2 py-2 align-middle text-n-slate-11"
            >
              <div :class="column.width">
                <slot
                  v-if="!column.isEmpty?.(row)"
                  :name="`cell-${column.key}`"
                  :row="row"
                />
                <span v-else class="text-n-slate-9" aria-hidden="true">
                  {{ t('LISTING.NO_VALUE') }}
                </span>
                <dl
                  v-if="column === titleColumn && foldedDetails(row).length"
                  class="m-0 mt-0.5 text-xs ps-11"
                >
                  <div v-for="folded in foldedDetails(row)" :key="folded.key">
                    <dt class="sr-only">
                      {{ t('LISTING.FIELD', { name: folded.label }) }}
                    </dt>
                    <dd class="m-0">
                      <slot :name="`cell-${folded.key}`" :row="row" />
                    </dd>
                  </div>
                </dl>
              </div>
            </td>
            <td class="px-2 py-1 text-end" data-keep-row>
              <slot name="menu" :row="row" />
            </td>
          </tr>
          <tr v-if="hasDetails(row)" :data-testid="`listing-details-${row.id}`">
            <td
              :colspan="tableColumns.length + (isSelectable ? 2 : 1)"
              class="px-2 py-3 border-b border-n-weak"
            >
              <slot name="details" :row="row" />
            </td>
          </tr>
        </template>
      </tbody>
    </table>
  </div>
</template>
