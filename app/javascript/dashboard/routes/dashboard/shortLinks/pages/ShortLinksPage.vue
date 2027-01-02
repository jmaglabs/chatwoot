<script setup>
// "Links": the short links of the account, to create, share and follow.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useDebounceFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { useAccount } from 'dashboard/composables/useAccount';
import { useNumberFormatter } from 'shared/composables/useNumberFormatter';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import ShortLinksAPI from 'dashboard/api/shortLinks';
import { EXACT_TEXT, plainAddress } from 'dashboard/helper/shortLinks';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import ListingTabs from 'dashboard/components-next/listing/ListingTabs.vue';
import PaginationFooter from 'dashboard/components-next/pagination/PaginationFooter.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';
import CrmPageLayout from '../../crm/components/CrmPageLayout.vue';
import ShortLinkFormDialog from '../components/ShortLinkFormDialog.vue';
import ShortLinkRow from '../components/ShortLinkRow.vue';
import ShortLinkShareDialog from '../components/ShortLinkShareDialog.vue';
import { SHORT_LINK_ROUTES } from '../shortLinks.routes';

const SEARCH_DELAY = 300;
const RECENT = 'recent';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { formatFullNumber } = useNumberFormatter();
const { run, isPending } = useAbortableRequest();

const links = ref([]);
// { count: found, total: of the account, per_page, max_links, base_url }
const meta = ref(null);
const loadError = ref('');

const search = ref('');
const searched = ref(''); // what the list shows, a moment after the typing
const state = ref('');
const sort = ref(RECENT);
const campaign = ref(''); // comes in the address, from the campaigns screen
const page = ref(1);

const formDialog = ref(null);
const shareDialog = ref(null);
const deleteDialog = ref(null);
const doomed = ref(null);
const isDeleting = ref(false);
const busyId = ref(null);

const tabs = computed(() => [
  { value: '', label: t('SHORT_LINKS.LIST.TABS.ALL') },
  { value: 'on', label: t('SHORT_LINKS.LIST.TABS.ON') },
  { value: 'off', label: t('SHORT_LINKS.LIST.TABS.OFF') },
  { value: 'expired', label: t('SHORT_LINKS.LIST.TABS.EXPIRED') },
  {
    value: 'limit_reached',
    label: t('SHORT_LINKS.LIST.TABS.LIMIT_REACHED'),
  },
]);
const sorts = computed(() => [
  { value: RECENT, label: t('SHORT_LINKS.LIST.SORT.RECENT') },
  { value: 'clicks', label: t('SHORT_LINKS.LIST.SORT.CLICKS') },
]);
const isFiltered = computed(() =>
  Boolean(searched.value || state.value || campaign.value)
);
const isFull = computed(
  () => Boolean(meta.value) && meta.value.total >= meta.value.max_links
);

const load = async () => {
  loadError.value = '';
  try {
    const response = await run(signal =>
      ShortLinksAPI.get({
        q: searched.value || undefined,
        state: state.value || undefined,
        campaign: campaign.value || undefined,
        sort: sort.value,
        page: page.value,
        signal,
      })
    );
    if (!response) return;
    links.value = response.data.payload;
    meta.value = response.data.meta;
    // The last link of the last page may be gone.
    if (!links.value.length && page.value > 1) page.value = 1;
  } catch {
    loadError.value = t('SHORT_LINKS.LIST.LOAD_ERROR');
  }
};

// Back to the first page, which loads by itself when it was another one.
const loadFirstPage = () => {
  if (page.value === 1) load();
  else page.value = 1;
};

const clearCampaign = () =>
  router.replace(accountScopedRoute(SHORT_LINK_ROUTES.LIST));

const clearFilters = () => {
  search.value = '';
  searched.value = '';
  state.value = '';
  if (campaign.value) clearCampaign();
};

const failed = error =>
  useAlert(
    error?.response?.data?.message || t('SHORT_LINKS.LIST.ACTION_ERROR')
  );

const copy = async link => {
  try {
    await copyTextToClipboard(link.short_url);
    useAlert(t('SHORT_LINKS.LIST.COPIED'));
  } catch {
    useAlert(t('SHORT_LINKS.LIST.COPY_ERROR'));
  }
};

const turn = async (link, active) => {
  if (busyId.value) return;
  busyId.value = link.id;
  try {
    await ShortLinksAPI.update(link.id, { active });
    useAlert(
      active
        ? t('SHORT_LINKS.LIST.TURNED_ON')
        : t('SHORT_LINKS.LIST.TURNED_OFF')
    );
    await load();
  } catch (error) {
    failed(error);
  } finally {
    busyId.value = null;
  }
};

const askDelete = link => {
  doomed.value = link;
  deleteDialog.value?.open();
};

const destroy = async () => {
  if (isDeleting.value) return;
  isDeleting.value = true;
  try {
    await ShortLinksAPI.delete(doomed.value.id);
    deleteDialog.value?.close();
    useAlert(t('SHORT_LINKS.DELETE.SUCCESS'));
    load();
  } catch (error) {
    failed(error);
  } finally {
    isDeleting.value = false;
  }
};

// A new link opens ready to be shared; the list shows it on the first page.
const onSaved = ({ link, isNew }) => {
  if (!isNew) {
    useAlert(t('SHORT_LINKS.FORM.SAVED'));
    load();
    return;
  }
  loadFirstPage();
  shareDialog.value?.open(link, { created: true });
};

watch(
  search,
  useDebounceFn(text => {
    searched.value = text.trim();
  }, SEARCH_DELAY)
);
watch([searched, state, sort], () => {
  page.value = 1;
});
watch([searched, state, sort, page], load);
watch(
  () => [route.name, route.params.accountId, route.query.campaign],
  ([name, , asked]) => {
    if (name !== SHORT_LINK_ROUTES.LIST) return;
    campaign.value = typeof asked === 'string' ? asked : '';
    loadFirstPage();
  },
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="t('SHORT_LINKS.LIST.TITLE')"
    :description="t('SHORT_LINKS.LIST.DESCRIPTION')"
    :class="EXACT_TEXT"
    stable-scrollbar
  >
    <template v-if="meta && meta.total" #actions>
      <Button
        type="button"
        size="sm"
        icon="i-lucide-plus"
        :label="t('SHORT_LINKS.LIST.NEW')"
        :disabled="isFull"
        data-testid="new-short-link"
        @click="formDialog.open()"
      />
    </template>

    <ListingState
      v-if="!meta || loadError"
      :is-loading="isPending"
      :error="loadError"
      @retry="load"
    />
    <CrmEmptyState
      v-else-if="!meta.total"
      icon="i-lucide-link"
      :title="t('SHORT_LINKS.LIST.EMPTY.TITLE')"
      :hint="t('SHORT_LINKS.LIST.EMPTY.HINT')"
    >
      <Button
        type="button"
        size="sm"
        icon="i-lucide-plus"
        class="mt-2"
        :label="t('SHORT_LINKS.LIST.NEW')"
        data-testid="first-short-link"
        @click="formDialog.open()"
      />
    </CrmEmptyState>
    <template v-else>
      <p
        v-if="isFull"
        role="status"
        class="px-4 py-3 mb-0 text-sm break-words rounded-xl bg-n-amber-3 text-n-amber-11"
        data-testid="short-links-limit"
      >
        {{
          t('SHORT_LINKS.LIST.LIMIT', {
            max: formatFullNumber(meta.max_links),
          })
        }}
      </p>
      <!-- On two lines on phones: in one line that scrolls, the last filter
        would be out of sight with nothing to tell it is there. -->
      <ListingTabs
        v-model="state"
        class="flex-wrap max-w-full"
        :tabs="tabs"
        :label="t('SHORT_LINKS.LIST.FILTER')"
      />
      <div class="flex flex-wrap items-center gap-3">
        <Input
          v-model="search"
          type="search"
          size="sm"
          class="flex-1 min-w-48 sm:max-w-xs"
          :placeholder="t('SHORT_LINKS.LIST.SEARCH')"
          :aria-label="t('SHORT_LINKS.LIST.SEARCH')"
          data-testid="short-links-search"
        />
        <Select
          v-model="sort"
          :options="sorts"
          :aria-label="t('SHORT_LINKS.LIST.SORT.LABEL')"
          class="max-w-full [&>select]:max-w-full"
          data-testid="short-links-sort"
        />
      </div>
      <p
        v-if="campaign"
        class="flex flex-wrap items-center mb-0 text-sm gap-x-3 gap-y-1 text-n-slate-12"
        data-testid="short-links-campaign"
      >
        <span class="min-w-0 font-medium [overflow-wrap:anywhere]">
          {{ t('SHORT_LINKS.LIST.CAMPAIGN_FILTER', { name: campaign }) }}
        </span>
        <Button
          type="button"
          variant="link"
          size="sm"
          :label="t('SHORT_LINKS.LIST.CLEAR_CAMPAIGN')"
          data-testid="short-links-campaign-clear"
          @click="clearCampaign"
        />
      </p>

      <div
        v-if="links.length"
        class="flex flex-col gap-4"
        :class="{ 'opacity-60': isPending }"
        :aria-busy="isPending"
      >
        <ul
          class="flex flex-col p-0 m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        >
          <ShortLinkRow
            v-for="link in links"
            :key="link.id"
            :link="link"
            :is-busy="busyId === link.id"
            @copy="copy(link)"
            @share="shareDialog.open(link)"
            @edit="formDialog.open(link)"
            @turn="turn(link, $event)"
            @delete="askDelete(link)"
          />
        </ul>
        <PaginationFooter
          v-if="meta.count > meta.per_page"
          v-model:current-page="page"
          class="!px-0"
          :total-items="meta.count"
          :items-per-page="meta.per_page"
          current-page-info="SHORT_LINKS.LIST.PAGE_INFO"
        />
      </div>
      <ListingState
        v-else
        :is-loading="isPending"
        :message="t('SHORT_LINKS.LIST.NOT_FOUND')"
        :can-clear="isFiltered"
        @clear="clearFilters"
      />
    </template>

    <ShortLinkFormDialog
      ref="formDialog"
      :base-url="meta?.base_url"
      @saved="onSaved"
    />
    <ShortLinkShareDialog ref="shareDialog" @copy="copy" />
    <Dialog
      ref="deleteDialog"
      type="alert"
      :title="t('SHORT_LINKS.DELETE.TITLE')"
      :confirm-button-label="t('SHORT_LINKS.DELETE.CONFIRM')"
      :cancel-button-label="t('SHORT_LINKS.DELETE.CANCEL')"
      :is-loading="isDeleting"
      @confirm="destroy"
    >
      <template #description>
        <p
          class="mb-0 text-sm break-words text-n-slate-11"
          :class="EXACT_TEXT"
          data-testid="short-link-delete-text"
        >
          {{
            t('SHORT_LINKS.DELETE.DESCRIPTION', {
              url: plainAddress(doomed?.short_url),
            })
          }}
        </p>
      </template>
    </Dialog>
  </CrmPageLayout>
</template>
