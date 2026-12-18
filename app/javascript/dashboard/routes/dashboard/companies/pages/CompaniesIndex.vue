<script setup>
import { computed, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useCompaniesStore } from 'dashboard/stores/companies';
import { useCompaniesPaywall } from 'dashboard/composables/useCompaniesPaywall';
import { useListingPage } from 'dashboard/composables/listing/useListingPage';
import { COMPANY_SITUATIONS } from 'dashboard/components-next/listing/situation';

import Button from 'dashboard/components-next/button/Button.vue';
import Paywall from 'dashboard/components-next/captain/pageComponents/Paywall.vue';
import CompanyHeader from 'dashboard/components-next/Companies/CompaniesHeader/CompanyHeader.vue';
import CompaniesListing from 'dashboard/components-next/Companies/CompaniesListing/CompaniesListing.vue';
import CompanyCreateDialog from 'dashboard/components-next/Companies/CompanyCreateDialog.vue';
import BulkOperationDialog from 'dashboard/components-next/listing/BulkOperationDialog.vue';
import ListingLayout from 'dashboard/components-next/listing/ListingLayout.vue';

const companiesStore = useCompaniesStore();
const route = useRoute();
const router = useRouter();
const { t } = useI18n();
const { checkPermissions } = usePolicy();
const { isReady, showPaywall } = useCompaniesPaywall();

const createDialogRef = ref(null);
const operationRef = ref(null);

const companies = computed(() => companiesStore.getCompaniesList);
const total = computed(() => Number(companiesStore.getMeta.totalCount) || 0);
const isCreating = computed(() => companiesStore.getUIFlags.creatingItem);
const isAdmin = computed(() => checkPermissions(['administrator']));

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
  routeNames: ['companies_dashboard_index'],
  situations: COMPANY_SITUATIONS,
  sortSetting: 'companies_sort_by',
  defaultSort: 'name',
  rows: companies,
  total,
  extraFilters: computed(() =>
    isReady.value && !showPaywall.value ? {} : null
  ),
  fetch: params => companiesStore.get(params),
  errorMessage: () => t('LISTING.COMPANIES.ERROR'),
});

const canClear = computed(() => Boolean(view.search || view.situation));
const emptyMessage = computed(() =>
  canClear.value
    ? t('LISTING.COMPANIES.NO_MATCH')
    : t('COMPANIES.EMPTY_STATE.TITLE')
);
const clearEverything = () => {
  searchText.value = '';
  change({ search: '', situation: '' });
};

const deleteMarked = () =>
  operationRef.value.start({ action: 'delete', ...selectionTarget() });
const deleteOne = ({ id, name }) =>
  operationRef.value.start({
    action: 'delete',
    ids: [id],
    name: name || t('COMPANIES.UNNAMED'),
  });

const createCompany = async company => {
  try {
    const { id } = await companiesStore.create(company);
    createDialogRef.value?.onSuccess();
    useAlert(t('COMPANIES.CREATE.MESSAGES.SUCCESS'));
    router.push({
      name: 'companies_dashboard_show',
      params: { accountId: route.params.accountId, companyId: id },
    });
  } catch {
    useAlert(t('COMPANIES.CREATE.MESSAGES.ERROR'));
  }
};
</script>

<template>
  <section
    v-if="showPaywall"
    class="flex flex-col w-full h-full px-6 overflow-y-auto bg-n-surface-1"
  >
    <h1
      class="w-full max-w-5xl py-6 mx-auto text-xl font-medium text-n-slate-12"
    >
      {{ t('COMPANIES.HEADER') }}
    </h1>
    <Paywall feature-prefix="COMPANIES" />
  </section>
  <ListingLayout
    v-else
    v-model:page="page"
    v-model:situation="situation"
    type="COMPANY"
    :situations="COMPANY_SITUATIONS"
    :selection="selection"
    :total="total"
    :items-per-page="rowsPerPage"
    page-info="COMPANIES_LAYOUT.PAGINATION_FOOTER.SHOWING"
    :has-rows="companies.length > 0"
    :is-first-load="isFirstLoad"
    :error="error"
    :empty-message="emptyMessage"
    :can-clear="canClear"
    @retry="reload"
    @clear="clearEverything"
  >
    <template #header>
      <CompanyHeader
        :search-value="searchText"
        :header-title="t('COMPANIES.HEADER')"
        :active-sort="sortState.sort"
        :active-ordering="sortState.order"
        @search="search"
        @update:sort="setSort"
        @create="createDialogRef?.open()"
      />
    </template>

    <template #bulk-actions>
      <Button
        v-if="isAdmin"
        :label="t('LISTING.BULK.DELETE')"
        icon="i-lucide-trash-2"
        variant="faded"
        color="ruby"
        size="sm"
        type="button"
        :disabled="operationRef?.isBusy"
        @click="deleteMarked"
      />
    </template>

    <CompaniesListing
      :companies="companies"
      :is-loading="isReloading"
      :active-sort="sortState.sort"
      :active-ordering="sortState.order"
      :is-selectable="isAdmin"
      :is-selected="selection.isSelected"
      :is-page-selected="selection.isPageSelected"
      :is-page-partly-selected="selection.isPagePartlySelected"
      @toggle-row="selection.toggleRow"
      @toggle-page="selection.togglePage"
      @update:sort="setSort"
      @delete="deleteOne"
    />
  </ListingLayout>
  <CompanyCreateDialog
    ref="createDialogRef"
    :is-loading="isCreating"
    @create="createCompany"
  />
  <BulkOperationDialog
    ref="operationRef"
    type="Company"
    @accepted="selection.clear"
    @finished="reload"
  />
</template>
