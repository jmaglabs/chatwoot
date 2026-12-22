<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useLeadEditor } from 'dashboard/composables/useLeadEditor';
import { useLeadMark } from 'dashboard/composables/useLeadMark';
import { useListingPage } from 'dashboard/composables/listing/useListingPage';
import {
  CONTACT_SITUATIONS,
  situationFromQuery,
} from 'dashboard/components-next/listing/situation';
import {
  LEAD_ADDRESS_FILTERS,
  LEAD_TABS,
  leadTabFilters,
} from 'dashboard/components-next/Contacts/Leads/lead';
import filterQueryGenerator from 'dashboard/helper/filterQueryGenerator';

import ContactListHeaderWrapper from 'dashboard/components-next/Contacts/ContactsHeader/ContactListHeaderWrapper.vue';
import ContactsActiveFiltersPreview from 'dashboard/components-next/Contacts/ContactsHeader/components/ContactsActiveFiltersPreview.vue';
import ContactsBulkActions from 'dashboard/components-next/Contacts/ContactsListing/ContactsBulkActions.vue';
import ContactsListing from 'dashboard/components-next/Contacts/ContactsListing/ContactsListing.vue';
import ContactEmptyState from 'dashboard/components-next/Contacts/EmptyState/ContactEmptyState.vue';
import LeadFilters from 'dashboard/components-next/Contacts/Leads/LeadFilters.vue';
import LeadSavedViews from 'dashboard/components-next/Contacts/Leads/LeadSavedViews.vue';
import LeadTabs from 'dashboard/components-next/Contacts/Leads/LeadTabs.vue';
import LostReasonDialog from 'dashboard/components-next/Contacts/Leads/LostReasonDialog.vue';
import WonCardLeads from 'dashboard/components-next/Contacts/Leads/WonCardLeads.vue';
import BulkOperationDialog from 'dashboard/components-next/listing/BulkOperationDialog.vue';
import ListingLayout from 'dashboard/components-next/listing/ListingLayout.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';

// With leadsView, the same list shows only the contacts marked as leads.
const props = defineProps({
  leadsView: { type: Boolean, default: false },
});

const PAGE = props.leadsView
  ? {
      routeNames: ['leads_dashboard_index'],
      sortSetting: 'leads_sort_by',
      defaultSort: '-lead_marked_at',
      situations: LEAD_TABS,
      situationFilters: leadTabFilters,
      addressFilters: LEAD_ADDRESS_FILTERS,
    }
  : {
      routeNames: [
        'contacts_dashboard_index',
        'contacts_dashboard_segments_index',
        'contacts_dashboard_labels_index',
        'contacts_dashboard_ai_blocked',
      ],
      sortSetting: 'contacts_sort_by',
      // Backed by index_contacts_on_account_id_and_last_activity_at
      defaultSort: '-last_activity_at',
      situations: CONTACT_SITUATIONS,
    };

const store = useStore();
const route = useRoute();
const { t } = useI18n();

const contacts = useMapGetter('contacts/getContactsList');
const meta = useMapGetter('contacts/getMeta');
const segments = useMapGetter('customViews/getContactCustomViews');
const appliedFilters = useMapGetter('contacts/getAppliedContactFilters');

const headerRef = ref(null);
const operationRef = ref(null);

const total = computed(() => Number(meta.value?.count) || 0);

const activeLabel = computed(() => route.params.label || '');
const activeSegmentId = computed(() => route.params.segmentId || '');
// "IA bloqueada" in the sidebar: only the contacts the AI never answers.
const isAiBlockedView = computed(
  () => route.name === 'contacts_dashboard_ai_blocked'
);
const activeSegment = computed(() =>
  segments.value.find(({ id }) => id === Number(activeSegmentId.value))
);
const isSegmentMissing = ref(false);
const hasAppliedFilters = computed(() => appliedFilters.value.length > 0);

const filtersOfSegment = () =>
  activeSegment.value ? { payload: activeSegment.value.query?.payload } : null;
// Origin and next step of the leads page live in the address with the tab
// (useListingView reads them into the view too).
const leadFilters = () => {
  const [origin, nextStep] = ['origin', 'next_step'].map(key =>
    situationFromQuery(route.query[key], LEAD_ADDRESS_FILTERS[key])
  );
  return {
    ...(origin && { lead_origin: origin }),
    ...(nextStep && { lead_next_step: nextStep }),
  };
};
const extraFilters = computed(() => {
  if (activeSegmentId.value) return filtersOfSegment();
  return {
    ...(activeLabel.value && { labels: [activeLabel.value] }),
    ...(props.leadsView && { leads: true, ...leadFilters() }),
    ...(isAiBlockedView.value && { ai_blocked: true }),
    ...(hasAppliedFilters.value &&
      !activeLabel.value &&
      filterQueryGenerator(appliedFilters.value)),
  };
});

const {
  view,
  searchText,
  sortState,
  page,
  situation,
  rowsPerPage,
  selection,
  selectionTarget,
  error,
  isFirstLoad,
  isReloading,
  change,
  search,
  setSort,
  reload,
} = useListingPage({
  ...PAGE,
  rows: contacts,
  total,
  extraFilters,
  fetch: ({ payload, ...params }) =>
    store.dispatch('contacts/list', {
      ...params,
      ...(payload && { queryPayload: { payload } }),
    }),
  errorMessage: failure =>
    activeSegmentId.value && failure?.response?.status === 422
      ? t('CONTACTS_LAYOUT.FILTER.INVALID_SEGMENT')
      : t('LISTING.CONTACTS.ERROR'),
});

const shownError = computed(() =>
  isSegmentMissing.value ? t('LISTING.CONTACTS.SEGMENT_MISSING') : error.value
);

const headerTitle = computed(() => {
  if (activeSegmentId.value) return activeSegment.value?.name || '';
  if (activeLabel.value) return `#${activeLabel.value}`;
  if (view.search) return t('CONTACTS_LAYOUT.HEADER.SEARCH_TITLE');
  if (props.leadsView) return t('CRM_LEADS.LIST.TITLE');
  if (isAiBlockedView.value) return t('CONTACT_AI_BLOCK.LIST_TITLE');
  return t('CONTACTS_LAYOUT.HEADER.TITLE');
});

const canClear = computed(() =>
  Boolean(
    view.search ||
      view.situation ||
      view.origin ||
      view.next_step ||
      hasAppliedFilters.value
  )
);
const emptyMessage = computed(() =>
  view.search
    ? t('CONTACTS_LAYOUT.EMPTY_STATE.SEARCH_EMPTY_STATE_TITLE')
    : t('CONTACTS_LAYOUT.EMPTY_STATE.LIST_EMPTY_STATE_TITLE')
);
// The leads page opens with the open ones: customers and lost leads may still exist.
const leadCounts = computed(() => meta.value?.leadCounts);
const hasOtherLeads = computed(
  () =>
    props.leadsView &&
    Boolean(leadCounts.value?.customer || leadCounts.value?.lost)
);
const hasNothingYet = computed(
  () =>
    !canClear.value &&
    !activeSegmentId.value &&
    !activeLabel.value &&
    !isAiBlockedView.value &&
    !hasOtherLeads.value
);

const clearFilters = () => {
  store.dispatch('contacts/clearContactFilters');
  change({});
};
const clearEverything = () => {
  store.dispatch('contacts/clearContactFilters');
  searchText.value = '';
  change({
    search: '',
    situation: '',
    ...(props.leadsView && { origin: '', next_step: '' }),
  });
};
const leadView = computed(() => ({
  situation: view.situation,
  origin: view.origin,
  next_step: view.next_step,
}));

const { reasonDialogRef, changeLead } = useLeadEditor();
const { valueText } = useLeadMark();

const leadValues = async ({ field, value }) => {
  const reason = value === 'lost' ? await reasonDialogRef.value.ask() : {};
  return (
    reason && {
      values: { value: value === 'none' ? '' : value, ...reason },
      valueName: valueText(field, value),
    }
  );
};
const runOnSelection = async ({ action, labels, ...lead }) => {
  const target = selectionTarget();
  const values = lead.field ? await leadValues(lead) : {};
  if (values) {
    operationRef.value.start({ action, labels, ...values, ...target });
  }
};
const changeLeadOf = async (contact, changes) => {
  if (await changeLead(contact, changes)) reload();
};
const deleteOne = ({ id, name }) =>
  operationRef.value.start({
    action: 'delete',
    ids: [id],
    name: name || t('LISTING.CONTACTS.UNNAMED'),
  });

// The sidebar loads the segments too; here it says whether this one exists.
const checkSegment = async () => {
  isSegmentMissing.value = false;
  const id = activeSegmentId.value;
  if (!id || activeSegment.value) return;
  await store.dispatch('customViews/get', 'contact');
  if (id === activeSegmentId.value) {
    isSegmentMissing.value = !activeSegment.value;
  }
};

// Advanced filters belong to the list where they were applied.
watch([activeLabel, activeSegmentId], () => {
  store.dispatch('contacts/clearContactFilters');
  checkSegment();
});

store.dispatch('contacts/clearContactFilters');
onMounted(checkSegment);
</script>

<template>
  <ListingLayout
    v-model:page="page"
    v-model:situation="situation"
    type="CONTACT"
    :situations="leadsView ? [] : CONTACT_SITUATIONS"
    :selection="selection"
    :total="total"
    :items-per-page="rowsPerPage"
    page-info="CONTACTS_LAYOUT.PAGINATION_FOOTER.SHOWING"
    :has-rows="contacts.length > 0"
    :is-first-load="isFirstLoad && !isSegmentMissing"
    :error="shownError"
    :can-retry="!isSegmentMissing"
    :empty-message="emptyMessage"
    :can-clear="canClear"
    @retry="reload"
    @clear="clearEverything"
  >
    <template #header>
      <ContactListHeaderWrapper
        ref="headerRef"
        :search-value="searchText"
        :active-sort="sortState.sort"
        :active-ordering="sortState.order"
        :header-title="headerTitle"
        :active-segment="activeSegment"
        :segments-id="activeSegmentId"
        :has-applied-filters="hasAppliedFilters"
        :is-label-view="Boolean(activeLabel)"
        :is-leads-view="leadsView"
        @update:sort="setSort"
        @search="search"
        @apply-filter="change({})"
        @clear-filters="clearFilters"
        @created="reload"
      />
    </template>

    <template #filters>
      <div
        v-if="leadsView"
        class="flex flex-wrap items-center justify-between gap-2"
        :class="{ 'max-sm:hidden': selection.hasSelection }"
      >
        <LeadTabs v-model="situation" :counts="leadCounts" />
        <div class="flex flex-wrap items-center gap-2">
          <WonCardLeads v-if="situation === 'customer'" />
          <LeadSavedViews :current="leadView" @apply="change" />
        </div>
      </div>
      <LeadFilters
        v-if="leadsView"
        :origin="view.origin"
        :next-step="view.next_step"
        :overdue="leadCounts?.overdue || 0"
        :class="{ 'max-sm:hidden': selection.hasSelection }"
        @update:origin="change({ origin: $event })"
        @update:next-step="change({ next_step: $event })"
      />
      <ContactsActiveFiltersPreview
        v-if="(hasAppliedFilters && !activeLabel) || activeSegment"
        :active-segment="activeSegment"
        @clear-filters="clearFilters"
        @open-filter="headerRef?.onToggleFilters()"
      />
    </template>

    <template #bulk-actions>
      <ContactsBulkActions
        :is-leads-view="leadsView"
        :disabled="operationRef?.isBusy"
        @run="runOnSelection"
      />
    </template>

    <ContactsListing
      :contacts="contacts"
      :is-leads-view="leadsView"
      :is-loading="isReloading"
      :active-sort="sortState.sort"
      :active-ordering="sortState.order"
      :is-selected="selection.isSelected"
      :is-page-selected="selection.isPageSelected"
      :is-page-partly-selected="selection.isPagePartlySelected"
      @toggle-row="selection.toggleRow"
      @toggle-page="selection.togglePage"
      @update:sort="setSort"
      @delete="deleteOne"
      @change-lead="changeLeadOf"
    />

    <template v-if="hasNothingYet" #empty>
      <CrmEmptyState
        v-if="leadsView"
        icon="i-lucide-user-star"
        :title="t('CRM_LEADS.LIST.EMPTY')"
        :hint="t('CRM_LEADS.LIST.EMPTY_HINT')"
      />
      <ContactEmptyState
        v-else
        class="pt-14"
        :title="t('CONTACTS_LAYOUT.EMPTY_STATE.TITLE')"
        :subtitle="t('CONTACTS_LAYOUT.EMPTY_STATE.SUBTITLE')"
        :button-label="t('CONTACTS_LAYOUT.EMPTY_STATE.BUTTON_LABEL')"
        @create="headerRef?.createContact($event)"
      />
    </template>
  </ListingLayout>
  <BulkOperationDialog
    ref="operationRef"
    type="Contact"
    @accepted="selection.clear"
    @finished="reload"
  />
  <LostReasonDialog v-if="leadsView" ref="reasonDialogRef" />
</template>
