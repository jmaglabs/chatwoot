<script setup>
import { useI18n } from 'vue-i18n';

import PaginationFooter from 'dashboard/components-next/pagination/PaginationFooter.vue';
import ListingBulkBar from './ListingBulkBar.vue';
import ListingState from './ListingState.vue';
import SituationTabs from './SituationTabs.vue';

// Frame of a list page: header, quick filter, marked rows, the rows with their own scroll
// and the pages. Slots: header, filters, bulk-actions, empty and default (the table).
// With `scrollsAsPageOnPhone`, a phone scrolls the whole page instead, so the pages come
// after the last row and nothing is cut by a small box.
defineProps({
  type: { type: String, default: 'CONTACT' }, // CONTACT or COMPANY
  situations: { type: Array, default: () => [] }, // none: the page has its own filter
  selection: { type: Object, default: null }, // reactive(useBulkSelection()), if rows can be marked
  total: { type: Number, required: true },
  itemsPerPage: { type: Number, required: true },
  pageInfo: { type: String, required: true },
  hasRows: { type: Boolean, required: true },
  isFirstLoad: { type: Boolean, default: false },
  error: { type: String, default: '' },
  canRetry: { type: Boolean, default: true },
  emptyMessage: { type: String, default: '' },
  canClear: { type: Boolean, default: false },
  scrollsAsPageOnPhone: { type: Boolean, default: false },
});

const emit = defineEmits(['retry', 'clear']);

const page = defineModel('page', { type: Number, required: true });
const situation = defineModel('situation', { type: String, default: '' });

const { t } = useI18n();
</script>

<template>
  <section
    class="flex flex-col w-full h-full min-w-0 bg-n-surface-1"
    :class="{ 'max-md:overflow-y-auto': scrollsAsPageOnPhone }"
  >
    <div class="relative z-20 shrink-0">
      <slot name="header" />
    </div>
    <div class="relative z-[15] flex flex-col gap-2 px-4 pb-3 sm:px-6 shrink-0">
      <SituationTabs
        v-if="situations.length"
        v-model="situation"
        :situations="situations"
        :type="type"
      />
      <slot name="filters" />
      <ListingBulkBar
        v-if="selection?.hasSelection"
        :count="selection.count"
        :total="total"
        :is-everything="selection.isEverything"
        :can-select-everything="selection.canSelectEverything"
        @select-everything="selection.selectEverything"
        @clear="selection.clear"
      >
        <slot name="bulk-actions" />
      </ListingBulkBar>
    </div>
    <main
      class="flex-1 min-h-0 px-4 overflow-auto sm:px-6"
      :class="{
        'max-md:flex-none max-md:overflow-visible': scrollsAsPageOnPhone,
      }"
    >
      <ListingState
        v-if="isFirstLoad || error"
        :is-loading="isFirstLoad"
        :error="error"
        :can-retry="canRetry"
        @retry="emit('retry')"
      />
      <slot v-else-if="hasRows" />
      <slot v-else name="empty">
        <ListingState
          :message="emptyMessage"
          :can-clear="canClear"
          @clear="emit('clear')"
        />
      </slot>
    </main>
    <footer v-if="hasRows && !isFirstLoad && !error" class="relative shrink-0">
      <PaginationFooter
        v-model:current-page="page"
        :current-page-info="pageInfo"
        :total-items="total"
        :items-per-page="itemsPerPage"
        class="!px-4 sm:!px-6 !pb-20 md:!pb-3"
      />
    </footer>
    <p class="sr-only" aria-live="polite">
      <template v-if="!isFirstLoad && !error">
        {{ t('LISTING.UPDATED', { count: total }, total) }}
      </template>
    </p>
  </section>
</template>
