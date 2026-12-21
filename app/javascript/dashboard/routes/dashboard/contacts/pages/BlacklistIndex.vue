<script setup>
import { computed, reactive, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { debounce } from '@chatwoot/utils';
import { useAlert } from 'dashboard/composables';
import ContactBlacklistAPI from 'dashboard/api/contactBlacklist';

import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import CompanySearchInput from 'dashboard/components-next/Companies/CompanySearchInput.vue';
import ContactBlacklistDialog from 'dashboard/routes/dashboard/conversation/contact/ContactBlacklistDialog.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import ListingLayout from 'dashboard/components-next/listing/ListingLayout.vue';
import ListingTable from 'dashboard/components-next/listing/ListingTable.vue';

// The people the account sends nothing to: who, why, since when and by whom.
const SEARCH_DELAY = 300;

const { t } = useI18n();
const route = useRoute();

const view = reactive({ page: 1, search: '' });
const searchText = ref('');
const entries = ref([]);
const meta = ref({ count: 0, per_page: 25, can_remove: false });
const isFirstLoad = ref(true);
const isLoading = ref(false);
const error = ref('');

const addDialogRef = ref(null);
const removeDialogRef = ref(null);
const entryToRemove = ref(null);
const isRemoving = ref(false);

let lastRequest = 0;
const load = async () => {
  lastRequest += 1;
  const request = lastRequest;
  isLoading.value = true;
  error.value = '';
  try {
    const { data } = await ContactBlacklistAPI.list({
      page: view.page,
      q: view.search || undefined,
    });
    if (request !== lastRequest) return;
    entries.value = data.payload;
    meta.value = data.meta;
    // The last person of the last page was taken out.
    if (!data.payload.length && view.page > 1) view.page -= 1;
  } catch {
    if (request === lastRequest)
      error.value = t('CONTACT_BLACKLIST.PAGE.ERROR');
  } finally {
    if (request === lastRequest) {
      isLoading.value = false;
      isFirstLoad.value = false;
    }
  }
};
watch(view, load, { immediate: true });

const applySearch = debounce(
  () => Object.assign(view, { page: 1, search: searchText.value.trim() }),
  SEARCH_DELAY
);
const search = value => {
  searchText.value = value;
  applySearch();
};
const clearSearch = () => {
  searchText.value = '';
  Object.assign(view, { page: 1, search: '' });
};

const emptyMessage = computed(() =>
  view.search
    ? t('CONTACT_BLACKLIST.PAGE.NO_MATCH')
    : t('CONTACT_BLACKLIST.PAGE.EMPTY')
);

const columns = computed(() => [
  {
    key: 'contact',
    label: t('CONTACT_BLACKLIST.PAGE.CONTACT'),
    width: 'min-w-56',
  },
  {
    key: 'reason',
    label: t('CONTACT_BLACKLIST.PAGE.REASON'),
    width: 'min-w-48 max-w-md',
    showLabel: true,
  },
  {
    key: 'addedBy',
    label: t('CONTACT_BLACKLIST.PAGE.ADDED_BY'),
    width: 'min-w-36',
    showLabel: true,
  },
  {
    key: 'addedAt',
    label: t('CONTACT_BLACKLIST.PAGE.ADDED_AT'),
    width: 'whitespace-nowrap',
    showLabel: true,
  },
]);

const nameOf = ({ contact }) =>
  contact
    ? contact.name || t('CONTACT_BLACKLIST.UNNAMED')
    : t('CONTACT_BLACKLIST.PAGE.DELETED_CONTACT');
const addressOf = ({ contact }) =>
  [contact?.phone_number, contact?.email].filter(Boolean).join(' · ');
const routeOf = ({ contact }) =>
  contact && {
    name: 'contacts_edit',
    params: { accountId: route.params.accountId, contactId: contact.id },
  };
const timeOf = ({ created_at: createdAt }) =>
  Math.floor(new Date(createdAt).getTime() / 1000);

const askToRemove = entry => {
  entryToRemove.value = entry;
  removeDialogRef.value?.open();
};

const remove = async () => {
  if (isRemoving.value) return;
  isRemoving.value = true;
  try {
    await ContactBlacklistAPI.delete(entryToRemove.value.id);
    removeDialogRef.value?.close();
    useAlert(t('CONTACT_BLACKLIST.REMOVE.SUCCESS'));
    load();
  } catch {
    useAlert(t('CONTACT_BLACKLIST.REMOVE.ERROR'));
  } finally {
    isRemoving.value = false;
  }
};
</script>

<template>
  <ListingLayout
    v-model:page="view.page"
    :total="meta.count"
    :items-per-page="meta.per_page"
    page-info="CONTACT_BLACKLIST.PAGE.SHOWING"
    :has-rows="entries.length > 0"
    :is-first-load="isFirstLoad"
    :error="error"
    :empty-message="emptyMessage"
    :can-clear="Boolean(view.search)"
    scrolls-as-page-on-phone
    @retry="load"
    @clear="clearSearch"
  >
    <template #header>
      <header
        class="flex flex-col justify-between gap-3 px-4 py-4 sm:px-6 sm:flex-row sm:items-center"
      >
        <div class="flex flex-col min-w-0 gap-1">
          <h1 class="text-xl font-medium break-words text-n-slate-12">
            {{ t('CONTACT_BLACKLIST.PAGE.TITLE') }}
          </h1>
          <p class="mb-0 text-sm text-n-slate-11">
            {{ t('CONTACT_BLACKLIST.PAGE.DESCRIPTION') }}
          </p>
        </div>
        <div class="flex items-center min-w-0 gap-2">
          <CompanySearchInput
            :model-value="searchText"
            :placeholder="t('CONTACT_BLACKLIST.PAGE.SEARCH')"
            class="flex-1 min-w-0"
            @update:model-value="search"
          />
          <Button
            :label="t('CONTACT_BLACKLIST.PAGE.ADD')"
            icon="i-lucide-plus"
            size="sm"
            type="button"
            class="flex-shrink-0"
            data-testid="blacklist-add"
            @click="addDialogRef?.open()"
          />
        </div>
      </header>
    </template>

    <ListingTable
      :columns="columns"
      :rows="entries"
      :caption="t('CONTACT_BLACKLIST.PAGE.TITLE')"
      :row-name="nameOf"
      :row-route="routeOf"
      :is-loading="isLoading"
      :is-selectable="false"
    >
      <template #cell-contact="{ row }">
        <div class="flex items-center min-w-0 gap-3">
          <Avatar
            :name="nameOf(row)"
            :src="row.contact?.thumbnail || ''"
            :size="32"
            hide-offline-status
            class="shrink-0"
          />
          <div class="flex flex-col min-w-0 text-xs text-n-slate-11">
            <router-link
              v-if="routeOf(row)"
              :to="routeOf(row)"
              class="text-sm font-medium break-words text-n-slate-12 hover:text-n-blue-11"
            >
              {{ nameOf(row) }}
            </router-link>
            <template v-else>
              <span class="text-sm font-medium text-n-slate-12">
                {{ nameOf(row) }}
              </span>
              <span>{{ t('CONTACT_BLACKLIST.PAGE.DELETED_HELP') }}</span>
            </template>
            <span v-if="addressOf(row)" class="[overflow-wrap:anywhere]">
              {{ addressOf(row) }}
            </span>
          </div>
        </div>
      </template>
      <template #cell-reason="{ row }">
        <span class="[overflow-wrap:anywhere]">
          {{ row.reason || t('CONTACT_BLACKLIST.PAGE.NO_REASON') }}
        </span>
      </template>
      <template #cell-addedBy="{ row }">
        {{ row.created_by_name || t('CONTACT_BLACKLIST.PAGE.SYSTEM') }}
      </template>
      <template #cell-addedAt="{ row }">
        <LastActivity :time="timeOf(row)" />
      </template>
      <template #menu="{ row }">
        <Button
          v-if="meta.can_remove"
          :label="t('CONTACT_BLACKLIST.REMOVE.ACTION')"
          :aria-label="`${t('CONTACT_BLACKLIST.REMOVE.CONFIRM')}: ${nameOf(row)}`"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          data-testid="blacklist-remove"
          @click="askToRemove(row)"
        />
      </template>
    </ListingTable>
  </ListingLayout>
  <ContactBlacklistDialog ref="addDialogRef" @added="load" />
  <Dialog
    ref="removeDialogRef"
    width="md"
    :title="t('CONTACT_BLACKLIST.REMOVE.TITLE')"
    :description="
      entryToRemove?.contact
        ? t('CONTACT_BLACKLIST.REMOVE.DESCRIPTION')
        : t('CONTACT_BLACKLIST.REMOVE.DELETED_DESCRIPTION')
    "
    :confirm-button-label="t('CONTACT_BLACKLIST.REMOVE.CONFIRM')"
    :is-loading="isRemoving"
    @confirm="remove"
  />
</template>
