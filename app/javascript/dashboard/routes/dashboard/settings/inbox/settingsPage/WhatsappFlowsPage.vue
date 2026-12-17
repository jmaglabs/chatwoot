<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import WhatsappFlowCreate from './whatsappFlows/WhatsappFlowCreate.vue';
import WhatsappFlowDetail from './whatsappFlows/WhatsappFlowDetail.vue';
import WhatsappFlowStatusBadge from './whatsappFlows/WhatsappFlowStatusBadge.vue';
import { flowBuilderUrl, openFlowPreview } from './whatsappFlows/helpers';

// "WhatsApp Flows" tab of an official API (Cloud) inbox. The list only lists;
// "Novo Flow" and "Configurar" open their own views.
const props = defineProps({
  inbox: {
    type: Object,
    default: () => ({}),
  },
});

const { t, locale } = useI18n();
const isLoading = ref(true);
const isSyncing = ref(false);
const previewLoadingId = ref(null);
const flows = ref([]);
const syncedAt = ref(null);
const businessAccountId = ref('');
const selectedFlowId = ref(null);
const isCreating = ref(false);

const selectedFlow = computed(() =>
  flows.value.find(flow => flow.id === selectedFlowId.value)
);

const builderUrl = computed(() => flowBuilderUrl(businessAccountId.value));

const lastSyncText = computed(() => {
  if (!syncedAt.value) return t('WHATSAPP_FLOWS.SETTINGS.NEVER_SYNCED');

  const time = new Date(syncedAt.value * 1000).toLocaleString(
    locale.value.replace('_', '-')
  );
  return t('WHATSAPP_FLOWS.SETTINGS.LAST_SYNC', { time });
});

const applyList = data => {
  flows.value = data.payload || [];
  syncedAt.value = data.synced_at;
  businessAccountId.value = data.business_account_id || '';
};

const load = async () => {
  isLoading.value = true;
  try {
    const { data } = await WhatsappFlowsAPI.getForInbox(props.inbox.id);
    applyList(data);
  } catch {
    useAlert(t('WHATSAPP_FLOWS.SETTINGS.LOAD_ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const sync = async () => {
  isSyncing.value = true;
  try {
    const { data } = await WhatsappFlowsAPI.sync(props.inbox.id);
    applyList(data);
    useAlert(t('WHATSAPP_FLOWS.SETTINGS.SYNC_SUCCESS'));
  } catch (error) {
    useAlert(
      error?.response?.data?.error || t('WHATSAPP_FLOWS.SETTINGS.SYNC_ERROR')
    );
  } finally {
    isSyncing.value = false;
  }
};

const preview = async flow => {
  previewLoadingId.value = flow.id;
  try {
    await openFlowPreview(
      () => WhatsappFlowsAPI.preview(props.inbox.id, flow.id),
      {
        unavailable: t('WHATSAPP_FLOWS.SETTINGS.PREVIEW_UNAVAILABLE'),
        failed: t('WHATSAPP_FLOWS.SETTINGS.PREVIEW_ERROR'),
      }
    );
  } finally {
    previewLoadingId.value = null;
  }
};

const categoryNames = flow =>
  (flow.categories || [])
    .map(category =>
      t(`WHATSAPP_FLOWS.CATEGORIES.${category}`, category.replace(/_/g, ' '))
    )
    .join(', ');

const onFlowSaved = updated => {
  flows.value = flows.value.map(flow =>
    flow.id === updated.id ? updated : flow
  );
};

const onFlowCreated = created => {
  flows.value = [
    ...flows.value.filter(flow => flow.id !== created.id),
    created,
  ];
  isCreating.value = false;
  selectedFlowId.value = created.id;
};

const onFlowDeleted = deleted => {
  flows.value = flows.value.filter(flow => flow.id !== deleted.id);
  selectedFlowId.value = null;
};

onMounted(load);
</script>

<template>
  <div class="flex flex-col gap-6 py-6">
    <Spinner v-if="isLoading" />
    <WhatsappFlowCreate
      v-else-if="isCreating"
      :inbox-id="inbox.id"
      :flows="flows"
      @back="isCreating = false"
      @created="onFlowCreated"
    />
    <WhatsappFlowDetail
      v-else-if="selectedFlow"
      :key="selectedFlow.id"
      :inbox-id="inbox.id"
      :flow="selectedFlow"
      @back="selectedFlowId = null"
      @saved="onFlowSaved"
      @deleted="onFlowDeleted"
    />
    <template v-else>
      <div class="flex flex-wrap items-start justify-between gap-4">
        <div class="flex flex-col gap-1 max-w-2xl">
          <h3 class="text-base font-medium text-n-slate-12">
            {{ t('WHATSAPP_FLOWS.SETTINGS.TITLE') }}
          </h3>
          <p class="text-sm text-n-slate-11">
            {{ t('WHATSAPP_FLOWS.SETTINGS.DESCRIPTION') }}
          </p>
          <p class="text-xs text-n-slate-11" data-test-id="flows-last-sync">
            {{ lastSyncText }}
          </p>
        </div>
        <div class="flex items-center gap-2">
          <a
            :href="builderUrl"
            target="_blank"
            rel="noopener noreferrer"
            class="text-sm font-medium text-n-blue-11 hover:underline"
          >
            {{ t('WHATSAPP_FLOWS.SETTINGS.BUILDER_LINK') }}
          </a>
          <NextButton
            faded
            icon="i-lucide-refresh-ccw"
            :label="t('WHATSAPP_FLOWS.SETTINGS.SYNC')"
            :is-loading="isSyncing"
            :disabled="isSyncing"
            data-test-id="flows-sync"
            @click="sync"
          />
          <NextButton
            icon="i-lucide-plus"
            :label="t('WHATSAPP_FLOWS.SETTINGS.NEW_FLOW')"
            data-test-id="flows-new"
            @click="isCreating = true"
          />
        </div>
      </div>
      <p class="text-xs text-n-slate-11 -mt-4">
        {{ t('WHATSAPP_FLOWS.SETTINGS.BUILDER_HINT') }}
      </p>

      <div
        v-if="!flows.length"
        class="flex flex-col gap-1 rounded-xl border border-n-weak p-6 text-center"
        data-test-id="flows-empty"
      >
        <p class="text-sm font-medium text-n-slate-12">
          {{ t('WHATSAPP_FLOWS.SETTINGS.EMPTY_TITLE') }}
        </p>
        <p class="text-sm text-n-slate-11">
          {{ t('WHATSAPP_FLOWS.SETTINGS.EMPTY_BODY') }}
        </p>
      </div>

      <table v-else class="w-full text-sm" data-test-id="flows-table">
        <thead>
          <tr class="text-left text-xs text-n-slate-11 border-b border-n-weak">
            <th class="py-2 pr-3 font-medium">
              {{ t('WHATSAPP_FLOWS.SETTINGS.TABLE.NAME') }}
            </th>
            <th class="py-2 pr-3 font-medium">
              {{ t('WHATSAPP_FLOWS.SETTINGS.TABLE.STATUS') }}
            </th>
            <th class="py-2 pr-3 font-medium">
              {{ t('WHATSAPP_FLOWS.SETTINGS.TABLE.CATEGORIES') }}
            </th>
            <th class="py-2 font-medium text-right">
              {{ t('WHATSAPP_FLOWS.SETTINGS.TABLE.ACTIONS') }}
            </th>
          </tr>
        </thead>
        <tbody>
          <tr
            v-for="flow in flows"
            :key="flow.id"
            class="border-b border-n-weak align-top"
            data-test-id="flows-row"
          >
            <td class="py-3 pr-3">
              <p class="font-medium text-n-slate-12">{{ flow.name }}</p>
              <p
                v-if="flow.validation_errors?.length"
                class="text-xs text-n-amber-11"
              >
                {{
                  t(
                    'WHATSAPP_FLOWS.SETTINGS.ERRORS_COUNT',
                    { count: flow.validation_errors.length },
                    flow.validation_errors.length
                  )
                }}
              </p>
            </td>
            <td class="py-3 pr-3">
              <WhatsappFlowStatusBadge :status="flow.status" />
            </td>
            <td class="py-3 pr-3 text-n-slate-11">
              {{ categoryNames(flow) || '—' }}
            </td>
            <td class="py-3">
              <div class="flex justify-end gap-2">
                <NextButton
                  faded
                  slate
                  sm
                  icon="i-lucide-eye"
                  :label="t('WHATSAPP_FLOWS.SETTINGS.PREVIEW')"
                  :is-loading="previewLoadingId === flow.id"
                  @click="preview(flow)"
                />
                <NextButton
                  faded
                  sm
                  icon="i-lucide-settings-2"
                  :label="t('WHATSAPP_FLOWS.SETTINGS.CONFIGURE')"
                  data-test-id="flows-configure"
                  @click="selectedFlowId = flow.id"
                />
              </div>
            </td>
          </tr>
        </tbody>
      </table>
    </template>
  </div>
</template>
