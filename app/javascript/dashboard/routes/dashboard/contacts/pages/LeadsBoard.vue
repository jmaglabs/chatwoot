<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useLeadEditor } from 'dashboard/composables/useLeadEditor';
import { useLeadMark } from 'dashboard/composables/useLeadMark';
import { useLeadsBoard } from 'dashboard/composables/useLeadsBoard';
import { useListingView } from 'dashboard/composables/listing/useListingView';
import {
  LEAD_STATUSES,
  LEAD_STYLES,
  LEAD_TEMPERATURES,
} from 'dashboard/components-next/Contacts/Leads/lead';
import filterQueryGenerator from 'dashboard/helper/filterQueryGenerator';

import BoardColumn from 'dashboard/components-next/board/BoardColumn.vue';
import ContactListHeaderWrapper from 'dashboard/components-next/Contacts/ContactsHeader/ContactListHeaderWrapper.vue';
import ContactsActiveFiltersPreview from 'dashboard/components-next/Contacts/ContactsHeader/components/ContactsActiveFiltersPreview.vue';
import LeadCard from 'dashboard/components-next/Contacts/Leads/LeadCard.vue';
import LeadTabs from 'dashboard/components-next/Contacts/Leads/LeadTabs.vue';
import LostReasonDialog from 'dashboard/components-next/Contacts/Leads/LostReasonDialog.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';

// "Leads" as a board, one column for each situation.
const { t } = useI18n();
const store = useStore();
const { can } = usePolicy();
const appliedFilters = useMapGetter('contacts/getAppliedContactFilters');

const headerRef = ref(null);

const { view, searchText, isOnPage, change, search } = useListingView({
  routeNames: ['leads_dashboard_index'],
  situations: LEAD_TEMPERATURES,
  sortSetting: 'leads_sort_by',
  defaultSort: '-lead_marked_at',
});
const temperature = computed({
  get: () => view.situation,
  set: situation => change({ situation }),
});

const hasAppliedFilters = computed(() => appliedFilters.value.length > 0);
const isFiltered = computed(() =>
  Boolean(view.search || view.situation || hasAppliedFilters.value)
);
const filters = computed(() => ({
  ...(view.search && { q: view.search }),
  ...(view.situation && { lead_temperature: view.situation }),
  ...(hasAppliedFilters.value && filterQueryGenerator(appliedFilters.value)),
}));

const { valueText } = useLeadMark();
const { reasonDialogRef, changeLead } = useLeadEditor();
const {
  columns,
  total,
  isLoading,
  hasError,
  load,
  loadMore,
  moveLead,
  setTemperature,
} = useLeadsBoard({ filters, isReady: isOnPage, changeLead });

const clearFilters = () => store.dispatch('contacts/clearContactFilters');
clearFilters();
</script>

<template>
  <section class="flex flex-col w-full h-full min-w-0 bg-n-surface-1">
    <div class="relative z-20 shrink-0">
      <ContactListHeaderWrapper
        ref="headerRef"
        :search-value="searchText"
        :header-title="t('CRM_LEADS.LIST.TITLE')"
        :has-applied-filters="hasAppliedFilters"
        is-leads-view
        is-board-view
        @search="search"
        @clear-filters="clearFilters"
        @created="load()"
      />
    </div>
    <div class="flex flex-col gap-2 px-4 pb-3 sm:px-6 shrink-0">
      <LeadTabs v-model="temperature" is-board />
      <ContactsActiveFiltersPreview
        v-if="hasAppliedFilters"
        @clear-filters="clearFilters"
        @open-filter="headerRef?.onToggleFilters()"
      />
    </div>
    <main class="flex flex-col flex-1 min-h-0">
      <ListingState
        v-if="isLoading || hasError"
        :is-loading="isLoading"
        :error="hasError ? t('LISTING.CONTACTS.ERROR') : ''"
        @retry="load()"
      />
      <CrmEmptyState
        v-else-if="!total && !isFiltered"
        icon="i-lucide-user-star"
        :title="t('CRM_LEADS.LIST.EMPTY')"
        :hint="t('CRM_LEADS.LIST.EMPTY_HINT')"
      />
      <div
        v-else
        class="flex items-start flex-1 min-h-0 gap-3 px-4 pb-2 overflow-x-auto sm:px-6"
      >
        <BoardColumn
          v-for="status in LEAD_STATUSES"
          :key="status"
          class="h-full"
          :title="valueText('status', status)"
          :items="columns[status].items"
          :total="columns[status].total"
          :total-label="
            t(
              'CRM_LEADS.BOARD.TOTAL',
              { count: columns[status].total },
              columns[status].total
            )
          "
          :empty-text="
            isFiltered
              ? t('CRM_LEADS.BOARD.EMPTY_FILTERED')
              : t('CRM_LEADS.BOARD.EMPTY_COLUMN')
          "
          :load-more-label="t('CRM_LEADS.BOARD.LOAD_MORE')"
          :is-loading-more="columns[status].isLoadingMore"
          group="leads"
          :can-sort="false"
          :can-move="can('contact_edit')"
          :data-testid="`leads-column-${status}`"
          @move="({ element }) => moveLead(element, status)"
          @load-more="loadMore(status)"
        >
          <template #marker>
            <Icon
              :icon="LEAD_STYLES.status[status].icon"
              class="size-4 shrink-0 text-n-slate-11"
            />
          </template>
          <template #item="{ element }">
            <LeadCard
              :lead="element"
              @move="moveLead(element, $event)"
              @temperature="setTemperature(element, $event)"
            />
          </template>
        </BoardColumn>
      </div>
    </main>
    <LostReasonDialog ref="reasonDialogRef" />
  </section>
</template>
