<script setup>
import { computed, onActivated, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { picoSearch } from '@chatwoot/pico-search';
import { useI18n } from 'vue-i18n';
import { vOnClickOutside } from '@vueuse/components';

import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import FlowRow from './FlowRow.vue';
import WhatsappFlowCreate from './components/WhatsappFlowCreate.vue';
import WhatsappFlowDetail from './components/WhatsappFlowDetail.vue';
import WhatsappFlowEdit from './components/WhatsappFlowEdit.vue';
import { useFlowActions } from './components/useFlowActions';
import {
  FLOW_CATEGORIES,
  alertFlowError,
  flowBuilderUrl,
  inboxConfigurationRoute,
  openFlowPreview,
} from './components/helpers';

// "Flows do WhatsApp": the Flows of every official API (Cloud) number of the
// account in one list, like the WhatsApp templates screen. Actions on one Flow
// go to the routes of its inbox (flow.inbox_id). ?inbox_id= opens the list
// filtered by that number (link in the inbox settings).
const MAIN_STATUSES = ['DRAFT', 'PUBLISHED', 'DEPRECATED'];
const FUZZY_SEARCH_KEYS = [
  { name: 'name', weight: 4 },
  'categoryNames',
  'inbox_name',
];

const route = useRoute();
const router = useRouter();
const store = useStore();
const { t, locale } = useI18n();

const storeInboxes = useMapGetter('inboxes/getInboxes');
const flows = ref([]);
const inboxes = ref([]);
const isLoading = ref(false);
const isSyncing = ref(false);
const previewLoadingId = ref(null);
const searchQuery = ref('');
const selectedInboxId = ref(String(route.query.inbox_id || 'all'));
const selectedStatus = ref('all');
const selectedCategory = ref('all');
const openFilterMenu = ref(null);
const isCreating = ref(false);
const selectedFlowId = ref(null);
const editingFlowId = ref(null);

const categoryLabel = category =>
  t(`WHATSAPP_FLOWS.CATEGORIES.${category}`, category.replace(/_/g, ' '));
const statusLabel = status => t(`WHATSAPP_FLOWS.STATUS.${status}`, status);

const records = computed(() =>
  flows.value.map(flow => ({
    ...flow,
    categoryNames: (flow.categories || []).map(categoryLabel).join(', '),
  }))
);

const selectedFlow = computed(() =>
  flows.value.find(flow => flow.id === selectedFlowId.value)
);

const storeInboxFor = inboxId =>
  storeInboxes.value.find(inbox => inbox.id === inboxId) || null;

const inboxById = computed(() =>
  Object.fromEntries(inboxes.value.map(inbox => [inbox.id, inbox]))
);

// Every listed number is a WhatsApp Cloud API inbox (icon of the row).
const rowInbox = flow => ({
  channel_type: 'Channel::Whatsapp',
  provider: 'whatsapp_cloud',
  ...storeInboxFor(flow.inbox_id),
  ...inboxById.value[flow.inbox_id],
});

const inboxOptions = computed(() => [
  { value: 'all', label: t('WHATSAPP_FLOWS.PAGE.FILTERS.ALL_INBOXES') },
  ...inboxes.value.map(inbox => ({
    value: String(inbox.id),
    label: inbox.name,
  })),
]);

const statusOptions = computed(() => {
  const extra = [...new Set(flows.value.map(flow => flow.status))].filter(
    status => status && !MAIN_STATUSES.includes(status)
  );
  return [
    { value: 'all', label: t('WHATSAPP_FLOWS.PAGE.FILTERS.ALL_STATUSES') },
    ...[...MAIN_STATUSES, ...extra].map(status => ({
      value: status,
      label: statusLabel(status),
    })),
  ];
});

const categoryOptions = computed(() => {
  const present = new Set(flows.value.flatMap(flow => flow.categories || []));
  const ordered = [
    ...FLOW_CATEGORIES.filter(category => present.has(category)),
    ...[...present].filter(category => !FLOW_CATEGORIES.includes(category)),
  ];
  return [
    { value: 'all', label: t('WHATSAPP_FLOWS.PAGE.FILTERS.ALL_CATEGORIES') },
    ...ordered.map(category => ({
      value: category,
      label: categoryLabel(category),
    })),
  ];
});

const filterMenus = computed(() =>
  [
    {
      key: 'inbox',
      icon: 'i-lucide-inbox',
      options: inboxOptions.value,
      active: selectedInboxId.value,
    },
    {
      key: 'status',
      icon: 'i-lucide-circle-dot',
      options: statusOptions.value,
      active: selectedStatus.value,
    },
    {
      key: 'category',
      icon: 'i-lucide-tag',
      options: categoryOptions.value,
      active: selectedCategory.value,
    },
  ].map(menu => {
    const items = menu.options.map(option => ({
      ...option,
      action: menu.key,
      isSelected: option.value === menu.active,
    }));
    return {
      ...menu,
      items,
      selected: items.find(item => item.isSelected) || items[0],
    };
  })
);

const closeFilterMenu = () => {
  openFilterMenu.value = null;
};

const toggleFilterMenu = key => {
  openFilterMenu.value = openFilterMenu.value === key ? null : key;
};

const handleFilterAction = ({ action, value }) => {
  closeFilterMenu();
  if (action === 'inbox') selectedInboxId.value = value;
  else if (action === 'status') selectedStatus.value = value;
  else selectedCategory.value = value;
};

const filteredFlows = computed(() => {
  let list = records.value;
  if (selectedInboxId.value !== 'all') {
    list = list.filter(flow => String(flow.inbox_id) === selectedInboxId.value);
  }
  if (selectedStatus.value !== 'all') {
    list = list.filter(flow => flow.status === selectedStatus.value);
  }
  if (selectedCategory.value !== 'all') {
    list = list.filter(flow =>
      (flow.categories || []).includes(selectedCategory.value)
    );
  }

  const query = searchQuery.value.trim();
  if (!query) return list;

  const normalized = query.toLowerCase();
  const direct = list.filter(flow =>
    [flow.name, flow.categoryNames, flow.inbox_name].some(value =>
      value?.toLowerCase().includes(normalized)
    )
  );
  if (direct.length) return direct;
  return picoSearch(list, query, FUZZY_SEARCH_KEYS);
});

const showSearch = computed(() =>
  Boolean(filteredFlows.value.length || searchQuery.value)
);

// Inboxes shown by the inbox filter (one, or all of them).
const scopedInboxes = computed(() =>
  selectedInboxId.value === 'all'
    ? inboxes.value
    : inboxes.value.filter(inbox => String(inbox.id) === selectedInboxId.value)
);

const lastSyncedAt = computed(() => {
  const times = scopedInboxes.value
    .map(inbox => inbox.synced_at)
    .filter(Boolean);
  return times.length ? Math.max(...times) : null;
});

const lastSyncText = computed(() => {
  if (!lastSyncedAt.value) return t('WHATSAPP_FLOWS.SETTINGS.NEVER_SYNCED');
  const date = new Date(lastSyncedAt.value * 1000).toLocaleString(
    locale.value.replace('_', '-')
  );
  return t('WHATSAPP_FLOWS.PAGE.LAST_SYNC', { date });
});

// The Meta Flow Builder opens on the WhatsApp account (WABA) of the number;
// with several accounts it opens on the Flows home of Meta.
const builderUrl = computed(() => {
  const accounts = [
    ...new Set(scopedInboxes.value.map(inbox => inbox.business_account_id)),
  ].filter(Boolean);
  return flowBuilderUrl(accounts.length === 1 ? accounts[0] : '');
});

// Numbers whose access token Meta refused: nothing works on Meta for them
// until a new token is pasted in the inbox Configuration.
const tokenRejectedInboxes = computed(() =>
  inboxes.value.filter(inbox => inbox.meta_token_rejected)
);
const openInboxConfiguration = inboxId =>
  router.push(inboxConfigurationRoute(inboxId));

const applyList = data => {
  flows.value = data.payload || [];
  inboxes.value = data.inboxes || [];
  if (!inboxOptions.value.some(({ value }) => value === selectedInboxId.value))
    selectedInboxId.value = 'all';
};

const load = async () => {
  isLoading.value = !flows.value.length;
  try {
    store.dispatch('inboxes/get');
    const { data } = await WhatsappFlowsAPI.getAll();
    applyList(data);
  } catch {
    useAlert(t('WHATSAPP_FLOWS.PAGE.LOAD_ERROR'));
  } finally {
    isLoading.value = false;
  }
};

// One sync per number (each one reads its own WhatsApp account on Meta).
const sync = async () => {
  if (isSyncing.value || !inboxes.value.length) return;
  isSyncing.value = true;
  const targets = [...inboxes.value];
  const results = await Promise.allSettled(
    targets.map(inbox => WhatsappFlowsAPI.sync(inbox.id))
  );
  const failed = targets.filter(
    (_, index) => results[index].status === 'rejected'
  );
  try {
    const { data } = await WhatsappFlowsAPI.getAll();
    applyList(data);
  } catch {
    useAlert(t('WHATSAPP_FLOWS.PAGE.LOAD_ERROR'));
  }
  if (!failed.length) {
    useAlert(t('WHATSAPP_FLOWS.PAGE.SYNC_SUCCESS'));
  } else if (failed.length < targets.length) {
    useAlert(
      t('WHATSAPP_FLOWS.PAGE.PARTIAL_SYNC_ERROR', {
        names: failed.map(inbox => inbox.name).join(', '),
      })
    );
  } else {
    const reason = results.find(result => result.status === 'rejected')?.reason;
    alertFlowError(
      targets.length === 1 ? reason : null,
      t('WHATSAPP_FLOWS.PAGE.SYNC_ERROR'),
      t('WHATSAPP_FLOWS.META_TOKEN.ACTION')
    );
  }
  isSyncing.value = false;
};

const preview = async flow => {
  previewLoadingId.value = flow.id;
  try {
    await openFlowPreview(
      () => WhatsappFlowsAPI.preview(flow.inbox_id, flow.id),
      {
        unavailable: t('WHATSAPP_FLOWS.SETTINGS.PREVIEW_UNAVAILABLE'),
        failed: t('WHATSAPP_FLOWS.SETTINGS.PREVIEW_ERROR'),
      }
    );
  } finally {
    previewLoadingId.value = null;
  }
};

const inboxNameOf = inboxId => inboxById.value[inboxId]?.name || '';

// Answers of the inbox routes do not carry the inbox name.
const onFlowSaved = updated => {
  flows.value = flows.value.map(flow =>
    flow.id === updated.id
      ? { ...flow, ...updated, inbox_name: inboxNameOf(updated.inbox_id) }
      : flow
  );
};

const onFlowCreated = created => {
  flows.value = [
    ...flows.value.filter(flow => flow.id !== created.id),
    { ...created, inbox_name: inboxNameOf(created.inbox_id) },
  ];
  isCreating.value = false;
  selectedFlowId.value = created.id;
};

const onFlowDeleted = deleted => {
  flows.value = flows.value.filter(flow => flow.id !== deleted.id);
  selectedFlowId.value = null;
};

const { confirmDialog, isActing, pendingTexts, askAction, runAction } =
  useFlowActions({ onSaved: onFlowSaved, onDeleted: onFlowDeleted });

const editingFlow = computed(() =>
  flows.value.find(flow => flow.id === editingFlowId.value)
);

const onFlowEdited = updated => {
  onFlowSaved(updated);
  editingFlowId.value = null;
  selectedFlowId.value = updated.id;
};

const isListView = computed(
  () => !isCreating.value && !selectedFlow.value && !editingFlow.value
);

onActivated(load);
</script>

<template>
  <SettingsLayout
    :is-loading="isLoading"
    :loading-message="t('WHATSAPP_FLOWS.PAGE.LOADING')"
    :no-records-found="isListView && !flows.length"
    :no-records-message="
      inboxes.length
        ? t('WHATSAPP_FLOWS.PAGE.EMPTY')
        : t('WHATSAPP_FLOWS.PAGE.NO_INBOXES')
    "
  >
    <template v-if="isListView" #header>
      <BaseSettingsHeader
        v-model:search-query="searchQuery"
        :title="t('WHATSAPP_FLOWS.PAGE.TITLE')"
        :description="t('WHATSAPP_FLOWS.PAGE.DESCRIPTION')"
        :search-placeholder="
          showSearch ? t('WHATSAPP_FLOWS.PAGE.SEARCH_PLACEHOLDER') : ''
        "
      >
        <template v-if="inboxes.length" #meta>
          <span
            class="flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-n-slate-10"
          >
            <span data-test-id="flows-last-sync">{{ lastSyncText }}</span>
            <a
              :href="builderUrl"
              target="_blank"
              rel="noopener noreferrer"
              class="font-medium text-n-blue-11 hover:underline"
              data-test-id="flows-builder-link"
            >
              {{ t('WHATSAPP_FLOWS.PAGE.BUILDER_LINK') }}
            </a>
          </span>
        </template>
        <template #tabs>
          <div
            v-if="flows.length"
            v-on-click-outside="closeFilterMenu"
            class="flex flex-wrap items-center gap-2"
          >
            <div
              v-for="menu in filterMenus"
              :key="menu.key"
              class="relative min-w-0"
            >
              <Button
                :icon="menu.icon"
                color="slate"
                size="sm"
                class="max-w-full"
                :class="{ 'bg-n-slate-9/10': openFilterMenu === menu.key }"
                :data-test-id="`flows-filter-${menu.key}`"
                @click="toggleFilterMenu(menu.key)"
              >
                <span class="min-w-0 truncate">{{ menu.selected.label }}</span>
                <Icon icon="i-lucide-chevron-down" class="shrink-0 size-4" />
              </Button>
              <DropdownMenu
                v-if="openFilterMenu === menu.key"
                :menu-items="menu.items"
                class="mt-2 min-w-52 top-full ltr:left-0 rtl:right-0"
                @action="handleFilterAction"
              />
            </div>
          </div>
        </template>
        <template v-if="filteredFlows.length" #count>
          <span
            class="text-body-main text-n-slate-11"
            data-test-id="flows-count"
          >
            {{
              t(
                'WHATSAPP_FLOWS.PAGE.COUNT',
                { n: filteredFlows.length },
                filteredFlows.length
              )
            }}
          </span>
        </template>
        <template #actions>
          <Button
            icon="i-lucide-refresh-cw"
            color="slate"
            size="sm"
            :aria-label="t('WHATSAPP_FLOWS.PAGE.SYNC')"
            :is-loading="isSyncing"
            :disabled="!inboxes.length || isSyncing"
            data-test-id="flows-sync"
            @click="sync"
          >
            <!-- Only the icon on narrow phones: the header row must fit in 320 px. -->
            <span class="hidden min-w-0 truncate sm:inline">
              {{ t('WHATSAPP_FLOWS.PAGE.SYNC') }}
            </span>
          </Button>
          <Button
            :label="t('WHATSAPP_FLOWS.SETTINGS.NEW_FLOW')"
            icon="i-lucide-plus"
            size="sm"
            :disabled="!inboxes.length"
            data-test-id="flows-new"
            @click="isCreating = true"
          />
        </template>
      </BaseSettingsHeader>
    </template>

    <template v-if="tokenRejectedInboxes.length" #preBody>
      <Banner
        v-for="inbox in tokenRejectedInboxes"
        :key="`token-${inbox.id}`"
        color="ruby"
        class="flex-wrap mb-4"
        :action-label="t('WHATSAPP_FLOWS.META_TOKEN.ACTION')"
        data-test-id="flows-token-banner"
        @action="openInboxConfiguration(inbox.id)"
      >
        {{ t('WHATSAPP_FLOWS.META_TOKEN.BANNER', { inbox: inbox.name }) }}
      </Banner>
    </template>

    <template #body>
      <WhatsappFlowCreate
        v-if="isCreating"
        :inboxes="inboxes"
        :flows="flows"
        @back="isCreating = false"
        @created="onFlowCreated"
      />
      <WhatsappFlowEdit
        v-else-if="editingFlow"
        :key="editingFlow.id"
        :flow="editingFlow"
        @back="editingFlowId = null"
        @saved="onFlowEdited"
        @updated="onFlowSaved"
      />
      <WhatsappFlowDetail
        v-else-if="selectedFlow"
        :key="selectedFlow.id"
        :flow="selectedFlow"
        @back="selectedFlowId = null"
        @saved="onFlowSaved"
        @deleted="onFlowDeleted"
        @edit="editingFlowId = selectedFlow.id"
      />
      <div
        v-else-if="!filteredFlows.length"
        class="flex items-center justify-center p-8"
        data-test-id="flows-no-results"
      >
        <span class="text-base text-n-slate-11">
          {{ t('WHATSAPP_FLOWS.PAGE.NO_RESULTS') }}
        </span>
      </div>
      <div
        v-else
        class="border-t divide-y divide-n-weak border-n-weak"
        data-test-id="flows-list"
      >
        <FlowRow
          v-for="flow in filteredFlows"
          :key="flow.id"
          :flow="flow"
          :inbox="rowInbox(flow)"
          :is-preview-loading="previewLoadingId === flow.id"
          @open="selectedFlowId = flow.id"
          @edit="editingFlowId = flow.id"
          @preview="preview(flow)"
          @action="action => askAction(action, flow)"
        />
      </div>
    </template>

    <Dialog
      ref="confirmDialog"
      type="alert"
      :title="pendingTexts.title"
      :description="pendingTexts.body"
      :confirm-button-label="pendingTexts.confirm"
      :is-loading="isActing"
      @confirm="runAction"
    />
  </SettingsLayout>
</template>
