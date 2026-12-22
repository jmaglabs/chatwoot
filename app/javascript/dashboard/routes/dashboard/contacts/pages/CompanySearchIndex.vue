<script setup>
import { computed, onMounted, ref } from 'vue';
import { useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';
import CompanySearchAPI from 'dashboard/api/crmCompanySearch';

import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import LeadsViewToggle from 'dashboard/components-next/Contacts/Leads/LeadsViewToggle.vue';
import CrmEmptyState from 'dashboard/routes/dashboard/crm/components/CrmEmptyState.vue';

// Leads > Buscar empresas: a person searches companies on Google Maps with the
// Serper.dev key of the account and turns the ones they choose into leads.
// No AI here: only the public data of the search.
const MIN_QUERY = 3;
const LEAD_FIELDS = [
  'name',
  'website',
  'address',
  'category',
  'rating',
  'reviews',
];
const NO_RETRY = ['monthly_limit', 'invalid_key', 'no_credits'];

const { t, locale } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { can, checkPermissions } = usePolicy();

const text = ref('');
const query = ref('');
const page = ref(1);
const rows = ref([]);
const hasMore = ref(false);
const usage = ref(null);
const isSearching = ref(false);
const isLoadingMore = ref(false);
const error = ref(null);
const selected = ref([]);
const creating = ref([]);

const canCreate = computed(() => can('contact_edit'));
const isAdmin = computed(() => checkPermissions(['administrator']));
const hasNoKey = computed(() => usage.value?.key_present === false);
const canSearch = computed(
  () => text.value.trim().length >= MIN_QUERY && !isSearching.value
);

const usageText = computed(() => {
  if (!usage.value?.key_present) return '';
  const used = usage.value.searches_this_month;
  const limit = usage.value.monthly_limit;
  return limit
    ? t('CRM_LEADS.COMPANY_SEARCH.USAGE', { used, limit })
    : t('CRM_LEADS.COMPANY_SEARCH.USAGE_NO_LIMIT', { used });
});

const statusLabels = computed(() => ({
  existing: t('CRM_LEADS.COMPANY_SEARCH.STATUS.EXISTING'),
  blacklist: t('CRM_LEADS.COMPANY_SEARCH.STATUS.BLACKLIST'),
  created: t('CRM_LEADS.COMPANY_SEARCH.STATUS.CREATED'),
}));
const STATUS_STYLES = {
  existing: 'bg-n-slate-3 text-n-slate-11',
  blacklist: 'bg-n-ruby-3 text-n-ruby-11',
  created: 'bg-n-teal-3 text-n-teal-11',
};
const skipReasons = computed(() => ({
  existing: t('CRM_LEADS.COMPANY_SEARCH.SKIP_REASON.EXISTING'),
  blacklist: t('CRM_LEADS.COMPANY_SEARCH.SKIP_REASON.BLACKLIST'),
  invalid: t('CRM_LEADS.COMPANY_SEARCH.SKIP_REASON.INVALID'),
}));

const isSelectable = row => canCreate.value && row.status === 'new';
const selectableRows = computed(() => rows.value.filter(isSelectable));
const selectedRows = computed(() =>
  selectableRows.value.filter(row => selected.value.includes(row.id))
);
const allSelected = computed(
  () =>
    selectableRows.value.length > 0 &&
    selectedRows.value.length === selectableRows.value.length
);

let nextId = 0;
const toRows = places =>
  places.map(place => {
    nextId += 1;
    return { ...place, id: nextId };
  });

const readError = err => {
  const data = err?.response?.data || {};
  if (data.usage) usage.value = data.usage;
  return {
    code: data.code || 'failed',
    message: data.message || t('CRM_LEADS.COMPANY_SEARCH.ERROR'),
  };
};

const loadUsage = async () => {
  try {
    const { data } = await CompanySearchAPI.usage();
    usage.value = data.usage;
  } catch {
    // The search itself says what is wrong.
  }
};
onMounted(loadUsage);

const runSearch = async () => {
  isSearching.value = true;
  error.value = null;
  rows.value = [];
  selected.value = [];
  hasMore.value = false;
  page.value = 1;
  try {
    const { data } = await CompanySearchAPI.search({ q: query.value, page: 1 });
    rows.value = toRows(data.places);
    hasMore.value = data.has_more;
    usage.value = data.usage;
  } catch (err) {
    const found = readError(err);
    if (found.code !== 'no_key') error.value = found;
  } finally {
    isSearching.value = false;
  }
};

const submit = () => {
  if (!canSearch.value) return;
  query.value = text.value.trim();
  runSearch();
};

const loadMore = async () => {
  if (isLoadingMore.value) return;
  isLoadingMore.value = true;
  try {
    const { data } = await CompanySearchAPI.search({
      q: query.value,
      page: page.value + 1,
    });
    page.value = data.page;
    rows.value = [...rows.value, ...toRows(data.places)];
    hasMore.value = data.has_more;
    usage.value = data.usage;
  } catch (err) {
    useAlert(readError(err).message);
  } finally {
    isLoadingMore.value = false;
  }
};

const toggle = (row, checked) => {
  selected.value = checked
    ? [...selected.value, row.id]
    : selected.value.filter(id => id !== row.id);
};
const toggleAll = checked => {
  selected.value = checked ? selectableRows.value.map(row => row.id) : [];
};

const leadOf = row => ({
  ...Object.fromEntries(LEAD_FIELDS.map(field => [field, row[field]])),
  phone: row.phone || row.phone_display,
});

const report = ({ created, skipped_leads: skippedLeads = [] }) => {
  const parts = [
    created
      ? t('CRM_LEADS.COMPANY_SEARCH.CREATED', { count: created }, created)
      : t('CRM_LEADS.COMPANY_SEARCH.NONE_CREATED'),
  ];
  if (skippedLeads.length) {
    const list = skippedLeads
      .map(
        item =>
          `${item.name} (${skipReasons.value[item.reason] || skipReasons.value.invalid})`
      )
      .join(', ');
    parts.push(t('CRM_LEADS.COMPANY_SEARCH.SKIPPED', { list }));
  }
  useAlert(parts.join(' '));
};

const createLeads = async chosen => {
  if (!chosen.length || creating.value.length) return;
  creating.value = chosen.map(row => row.id);
  try {
    const { data } = await CompanySearchAPI.createLeads({
      query: query.value,
      leads: chosen.map(leadOf),
    });
    const skipped = new Map(
      (data.skipped_leads || []).map(item => [item.index, item.reason])
    );
    chosen.forEach((row, index) => {
      const reason = skipped.get(index);
      if (!reason) row.status = 'created';
      else if (reason !== 'invalid') row.status = reason;
    });
    const ids = chosen.map(row => row.id);
    selected.value = selected.value.filter(id => !ids.includes(id));
    report(data);
  } catch (err) {
    useAlert(
      err?.response?.data?.message || t('CRM_LEADS.COMPANY_SEARCH.CREATE_ERROR')
    );
  } finally {
    creating.value = [];
  }
};

const formatRating = rating =>
  new Intl.NumberFormat(locale.value.replace('_', '-'), {
    maximumFractionDigits: 1,
  }).format(rating);

const ratingOf = ({ rating, reviews }) => {
  if (!rating) return '';
  if (!reviews) return formatRating(rating);
  return t(
    'CRM_LEADS.COMPANY_SEARCH.REVIEWS',
    { rating: formatRating(rating), count: reviews },
    reviews
  );
};

const detailOf = row =>
  [row.category, ratingOf(row)].filter(Boolean).join(' · ');

const siteOf = website =>
  /^https?:\/\//i.test(website || '')
    ? website.replace(/^https?:\/\/(www\.)?/i, '').replace(/\/$/, '')
    : '';

const openSerper = () =>
  router.push(accountScopedRoute('settings_integrations_serper'));
</script>

<template>
  <section class="flex flex-col w-full h-full min-w-0 bg-n-surface-1">
    <header
      class="flex flex-col justify-between gap-3 px-4 py-4 sm:px-6 sm:flex-row sm:items-start shrink-0"
    >
      <div class="flex flex-col min-w-0 gap-1">
        <h1 class="text-xl font-medium break-words text-n-slate-12">
          {{ t('CRM_LEADS.COMPANY_SEARCH.TITLE') }}
        </h1>
        <p class="mb-0 text-sm break-words text-n-slate-11">
          {{ t('CRM_LEADS.COMPANY_SEARCH.DESCRIPTION') }}
        </p>
      </div>
      <LeadsViewToggle class="self-start shrink-0" />
    </header>

    <main class="flex-1 min-h-0 px-4 pb-6 overflow-y-auto sm:px-6">
      <CrmEmptyState
        v-if="hasNoKey"
        icon="i-lucide-key-round"
        :title="t('CRM_LEADS.COMPANY_SEARCH.NO_KEY.TITLE')"
        :hint="
          isAdmin
            ? t('CRM_LEADS.COMPANY_SEARCH.NO_KEY.ADMIN')
            : t('CRM_LEADS.COMPANY_SEARCH.NO_KEY.AGENT')
        "
        data-testid="company-search-no-key"
      >
        <Button
          v-if="isAdmin"
          :label="t('CRM_LEADS.COMPANY_SEARCH.NO_KEY.OPEN')"
          icon="i-lucide-external-link"
          size="sm"
          type="button"
          data-testid="company-search-open-serper"
          @click="openSerper"
        />
      </CrmEmptyState>

      <template v-else>
        <form
          class="flex flex-col gap-2 sm:flex-row sm:items-end"
          role="search"
          data-testid="company-search-form"
          @submit.prevent="submit"
        >
          <Input
            v-model="text"
            type="search"
            :label="t('CRM_LEADS.COMPANY_SEARCH.LABEL')"
            :placeholder="t('CRM_LEADS.COMPANY_SEARCH.PLACEHOLDER')"
            class="flex-1 min-w-0"
          />
          <Button
            :label="t('CRM_LEADS.COMPANY_SEARCH.SEARCH')"
            icon="i-lucide-search"
            type="submit"
            class="shrink-0"
            :disabled="!canSearch"
            :is-loading="isSearching"
            data-testid="company-search-submit"
          />
        </form>
        <p
          v-if="usageText"
          class="mt-2 mb-0 text-xs text-n-slate-11"
          data-testid="company-search-usage"
        >
          {{ usageText }}
        </p>

        <ListingState
          v-if="isSearching || error"
          :is-loading="isSearching"
          :error="error?.message || ''"
          :can-retry="!NO_RETRY.includes(error?.code)"
          @retry="runSearch"
        />
        <CrmEmptyState
          v-else-if="!query"
          icon="i-lucide-building-2"
          :title="t('CRM_LEADS.COMPANY_SEARCH.START')"
          :hint="t('CRM_LEADS.COMPANY_SEARCH.START_HINT')"
        />
        <ListingState
          v-else-if="!rows.length"
          :message="t('CRM_LEADS.COMPANY_SEARCH.EMPTY')"
        />

        <template v-else>
          <div
            v-if="selectableRows.length"
            class="flex flex-wrap items-center justify-between gap-2 mt-4"
          >
            <label
              class="flex items-center gap-2 text-sm cursor-pointer text-n-slate-11"
            >
              <Checkbox
                :model-value="allSelected"
                :indeterminate="selectedRows.length > 0 && !allSelected"
                data-testid="company-search-select-all"
                @update:model-value="toggleAll"
              />
              {{ t('CRM_LEADS.COMPANY_SEARCH.SELECT_ALL') }}
            </label>
            <Button
              v-if="selectedRows.length"
              :label="
                t(
                  'CRM_LEADS.COMPANY_SEARCH.CREATE_SELECTED',
                  { count: selectedRows.length },
                  selectedRows.length
                )
              "
              icon="i-lucide-user-plus"
              size="sm"
              type="button"
              :is-loading="creating.length > 1"
              :disabled="creating.length > 0"
              data-testid="company-search-create-selected"
              @click="createLeads(selectedRows)"
            />
          </div>

          <ul class="flex flex-col gap-2 p-0 m-0 mt-3 list-none">
            <li
              v-for="row in rows"
              :key="row.id"
              class="flex flex-col gap-3 p-3 border rounded-xl border-n-weak sm:flex-row sm:items-start"
              data-testid="company-search-row"
            >
              <div class="flex items-start flex-1 min-w-0 gap-3">
                <div class="w-4 pt-0.5 shrink-0">
                  <Checkbox
                    v-if="isSelectable(row)"
                    :model-value="selected.includes(row.id)"
                    :label="
                      t('CRM_LEADS.COMPANY_SEARCH.SELECT', { name: row.name })
                    "
                    @update:model-value="toggle(row, $event)"
                  />
                </div>
                <div class="flex flex-col flex-1 min-w-0 gap-1 text-sm">
                  <p
                    class="mb-0 font-medium break-words text-n-slate-12 [overflow-wrap:anywhere]"
                  >
                    {{ row.name }}
                  </p>
                  <p
                    v-if="detailOf(row)"
                    class="mb-0 text-xs break-words text-n-slate-11"
                  >
                    {{ detailOf(row) }}
                  </p>
                  <p
                    v-if="row.phone_display || row.phone"
                    class="flex items-center gap-1.5 mb-0 text-n-slate-11"
                  >
                    <Icon icon="i-lucide-phone" class="size-3.5 shrink-0" />
                    <span class="min-w-0 [overflow-wrap:anywhere]">
                      {{ row.phone_display || row.phone }}
                    </span>
                  </p>
                  <p
                    v-if="siteOf(row.website)"
                    class="flex items-center gap-1.5 mb-0"
                  >
                    <Icon
                      icon="i-lucide-globe"
                      class="size-3.5 shrink-0 text-n-slate-11"
                    />
                    <a
                      :href="row.website"
                      target="_blank"
                      rel="noopener noreferrer nofollow"
                      class="min-w-0 text-n-blue-11 hover:underline [overflow-wrap:anywhere]"
                    >
                      {{ siteOf(row.website) }}
                    </a>
                  </p>
                  <p
                    v-if="row.address"
                    class="flex items-start gap-1.5 mb-0 text-n-slate-11"
                  >
                    <Icon
                      icon="i-lucide-map-pin"
                      class="size-3.5 mt-0.5 shrink-0"
                    />
                    <span class="min-w-0 [overflow-wrap:anywhere]">
                      {{ row.address }}
                    </span>
                  </p>
                </div>
              </div>
              <div class="flex items-center gap-2 pl-7 sm:pl-0 shrink-0">
                <span
                  v-if="statusLabels[row.status]"
                  class="inline-flex px-2 py-0.5 text-xs font-medium rounded-full"
                  :class="STATUS_STYLES[row.status]"
                  data-testid="company-search-status"
                >
                  {{ statusLabels[row.status] }}
                </span>
                <Button
                  v-else-if="isSelectable(row)"
                  :label="t('CRM_LEADS.COMPANY_SEARCH.CREATE')"
                  :aria-label="
                    t('CRM_LEADS.COMPANY_SEARCH.CREATE_FOR', { name: row.name })
                  "
                  icon="i-lucide-user-plus"
                  variant="faded"
                  size="sm"
                  type="button"
                  :is-loading="creating.length === 1 && creating[0] === row.id"
                  :disabled="creating.length > 0"
                  data-testid="company-search-create"
                  @click="createLeads([row])"
                />
              </div>
            </li>
          </ul>

          <div v-if="hasMore" class="flex justify-center mt-4">
            <Button
              :label="t('CRM_LEADS.COMPANY_SEARCH.LOAD_MORE')"
              variant="faded"
              color="slate"
              size="sm"
              type="button"
              :is-loading="isLoadingMore"
              data-testid="company-search-load-more"
              @click="loadMore"
            />
          </div>
        </template>
      </template>
    </main>
  </section>
</template>
