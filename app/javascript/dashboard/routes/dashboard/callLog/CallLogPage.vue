<script setup>
// "Ligações": every call of the account in one list, WhatsApp, phone and video, with who
// answered, how long it took, the recording and the transcript. The numbers over time
// stay in the report (Análise > Ligações).
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useDebounceFn } from '@vueuse/core';
import { useAccount } from 'dashboard/composables/useAccount';
import { useEmitter } from 'dashboard/composables/emitter';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useListingPage } from 'dashboard/composables/listing/useListingPage';
import { useTwilioDialer } from 'dashboard/composables/useTwilioDialer';
import {
  TWILIO_VOICE_CALL_EVENTS,
  useTwilioVoiceOrigins,
} from 'dashboard/composables/useTwilioVoiceCall';
import { WHATSAPP_VOICE_CALL_EVENTS } from 'dashboard/composables/useWhatsappVoiceCall';
import CallLogsAPI from 'dashboard/api/callLogs';

import Button from 'dashboard/components-next/button/Button.vue';
import CompanySearchInput from 'dashboard/components-next/Companies/CompanySearchInput.vue';
import ListingLayout from 'dashboard/components-next/listing/ListingLayout.vue';
import CallLogFilters from './components/CallLogFilters.vue';
import CallLogTable from './components/CallLogTable.vue';
import CallLogTotals from './components/CallLogTotals.vue';
import TwilioCallPanel from './components/TwilioCallPanel.vue';
import { CALL_LOG_ROUTE } from './callLog.routes';
import { CALL_SITUATION_FILTERS } from './callSituation';
import { useCallLogFilters } from './useCallLogFilters';

const REFRESH_DELAY = 1500;

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { checkPermissions } = usePolicy();
const { canOpenDialer, openDialer } = useTwilioDialer();
const { loadOrigins } = useTwilioVoiceOrigins();

const calls = ref([]);
const totals = ref(null);
const total = computed(() => totals.value?.total || 0);
const options = ref({ inboxes: [], agents: [] });

const { filters, params, activeCount, setFilters, emptyFilters } =
  useCallLogFilters();

const fetchCalls = async request => {
  const { data } = await CallLogsAPI.get(request);
  calls.value = data.payload;
  totals.value = data.meta.totals;
  options.value = data.options;
  return data;
};

const {
  view,
  searchText,
  sortState,
  sortAttr,
  page,
  situation,
  rowsPerPage,
  error,
  isFirstLoad,
  isReloading,
  search,
  setSort,
  reload,
} = useListingPage({
  routeNames: [CALL_LOG_ROUTE],
  situations: CALL_SITUATION_FILTERS,
  sortSetting: 'call_log_sort_by',
  defaultSort: '-created_at',
  rows: calls,
  total,
  extraFilters: params,
  fetch: fetchCalls,
  errorMessage: () => t('CALL_LOG.ERROR'),
});

const filterCount = computed(
  () => activeCount.value + (view.situation ? 1 : 0)
);
const canClear = computed(() => Boolean(view.search || filterCount.value));
const isAdmin = computed(() => checkPermissions(['administrator']));
const canOpenReport = computed(() =>
  checkPermissions(['administrator', 'report_manage'])
);
const emptyMessage = computed(() => {
  if (canClear.value) return t('CALL_LOG.NO_MATCH');
  return t(isAdmin.value ? 'CALL_LOG.EMPTY' : 'CALL_LOG.EMPTY_AGENT');
});

const clearEverything = () => {
  searchText.value = '';
  setFilters({ ...emptyFilters, search: '', situation: '' });
};

// A phone call (Twilio) opens in a window over the list, never as a conversation. The
// address says which one: `call` from a row, `conversation` (and `messageId`) from a link
// to the conversation of a call (notifications, old links).
const PANEL_KEYS = ['call', 'conversation', 'messageId'];
const panelRequest = computed(() => {
  if (route.name !== CALL_LOG_ROUTE) return null;
  const { call, conversation, messageId } = route.query;
  if (call) return { callId: String(call) };
  if (conversation)
    return {
      conversationId: String(conversation),
      messageId: messageId ? String(messageId) : undefined,
    };
  return null;
});
const closePanel = () => {
  if (!panelRequest.value) return;
  const query = { ...route.query };
  PANEL_KEYS.forEach(key => delete query[key]);
  router.replace({ query });
};

// The inboxes this person calls from say which calls offer "Ligar de volta".
watch(canOpenDialer, canOpen => canOpen && loadOrigins(), { immediate: true });

// Calls that start or end while the page is open. The rows keep their place and an
// audio that is playing goes on.
const refresh = useDebounceFn(() => {
  if (!error.value) reload();
}, REFRESH_DELAY);
useEmitter(WHATSAPP_VOICE_CALL_EVENTS.RINGING, refresh);
useEmitter(WHATSAPP_VOICE_CALL_EVENTS.UPDATED, refresh);
useEmitter(TWILIO_VOICE_CALL_EVENTS.RINGING, refresh);
useEmitter(TWILIO_VOICE_CALL_EVENTS.UPDATED, refresh);
</script>

<template>
  <ListingLayout
    v-model:page="page"
    :total="total"
    :items-per-page="rowsPerPage"
    page-info="CALL_LOG.PAGINATION"
    :has-rows="calls.length > 0"
    :is-first-load="isFirstLoad"
    :error="error"
    :empty-message="emptyMessage"
    :can-clear="canClear"
    scrolls-as-page-on-phone
    @retry="reload"
    @clear="clearEverything"
  >
    <template #header>
      <header
        class="flex flex-col justify-between w-full gap-3 px-4 py-4 sm:flex-row sm:items-center sm:gap-4 sm:px-6"
      >
        <div class="flex flex-wrap items-baseline min-w-0 gap-x-3 gap-y-1">
          <h1 class="m-0 text-xl font-medium text-n-slate-12">
            {{ t('CALL_LOG.TITLE') }}
          </h1>
          <router-link
            v-if="canOpenReport"
            :to="accountScopedRoute('call_reports')"
            class="text-sm font-medium no-underline text-n-blue-11 hover:underline"
          >
            {{ t('CALL_LOG.OPEN_REPORT') }}
          </router-link>
        </div>
        <div class="flex items-center min-w-0 gap-2">
          <CompanySearchInput
            :model-value="searchText"
            :placeholder="t('CALL_LOG.SEARCH')"
            class="flex-1 min-w-0 sm:!w-64"
            @update:model-value="search"
          />
          <Button
            v-if="canOpenDialer"
            type="button"
            size="sm"
            variant="ghost"
            color="slate"
            icon="i-lucide-phone"
            aria-haspopup="dialog"
            :aria-label="t('CALL_LOG.OPEN_DIALER')"
            :title="t('CALL_LOG.OPEN_DIALER')"
            data-testid="call-log-dialer"
            @click="openDialer()"
          >
            <span class="hidden sm:inline">
              {{ t('TWILIO_VOICE_CALL.DIALER.TITLE') }}
            </span>
          </Button>
          <Button
            type="button"
            size="sm"
            variant="ghost"
            color="slate"
            icon="i-lucide-refresh-cw"
            :aria-label="t('CALL_LOG.REFRESH')"
            :title="t('CALL_LOG.REFRESH')"
            :disabled="isReloading"
            @click="reload"
          />
        </div>
      </header>
      <!-- In the header: it is always there, also while the list loads or is empty. -->
      <TwilioCallPanel :request="panelRequest" @close="closePanel" />
    </template>

    <template #filters>
      <CallLogFilters
        v-model:situation="situation"
        :filters="filters"
        :options="options"
        :active-count="filterCount"
        :sort="sortAttr"
        @change="setFilters"
        @update:sort="setSort"
      />
      <CallLogTotals v-if="totals && !isFirstLoad && !error" :totals="totals" />
    </template>

    <CallLogTable
      :calls="calls"
      :is-loading="isReloading"
      :active-sort="sortState.sort"
      :active-ordering="sortState.order"
      @update:sort="setSort"
    />
  </ListingLayout>
</template>
