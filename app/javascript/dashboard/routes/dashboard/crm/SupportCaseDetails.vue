<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useStore } from 'dashboard/composables/store';
import SupportCasesAPI from 'dashboard/api/supportCases';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import CardLayout from 'dashboard/components-next/CardLayout.vue';
import CrmPageLayout from './components/CrmPageLayout.vue';

// A case the AI agent opened, inside the Central de alertas: what the team
// must do, "Assumir" while nobody took it, and the answer that resolves it.
const { t } = useI18n();
const store = useStore();
const { accountId, route, accountScopedRoute } = useAccount();
const item = ref(null);
const resolution = ref('');
const loading = ref(false);
const saving = ref(false);
const error = ref('');
const caseId = computed(() => route.params.caseId);

const statusLine = computed(() => {
  if (!item.value) return '';
  if (item.value.status === 'resolved' && item.value.resolved_by_name) {
    return t('CRM_CASES.RESOLVED_BY', { name: item.value.resolved_by_name });
  }
  if (item.value.status === 'acknowledged' && item.value.acknowledged_by_name) {
    return t('CRM_CASES.TAKEN_BY', { name: item.value.acknowledged_by_name });
  }
  return item.value.status === 'open' ? t('CRM_CASES.NOT_TAKEN') : '';
});

watch(
  [accountId, caseId],
  async ([, id], _, onCleanup) => {
    let active = true;
    onCleanup(() => {
      active = false;
    });
    item.value = null;
    resolution.value = '';
    error.value = '';
    loading.value = !!id;
    if (!id) return;
    try {
      const { data } = await SupportCasesAPI.show(id);
      if (active) item.value = data;
    } catch {
      if (active) error.value = 'CRM_CASES.LOAD';
    } finally {
      if (active) loading.value = false;
    }
  },
  { immediate: true }
);

async function send(request, errorKey) {
  if (saving.value) return;
  const location = route.fullPath;
  saving.value = true;
  error.value = '';
  try {
    const { data } = await request();
    if (route.fullPath !== location) return;
    item.value = data;
    store.dispatch('crmAlerts/fetchSummary');
  } catch {
    if (route.fullPath === location) error.value = errorKey;
  } finally {
    saving.value = false;
  }
}

const take = () =>
  send(() => SupportCasesAPI.acknowledge(caseId.value), 'CRM_CASES.TAKE_ERROR');

const resolve = () =>
  send(
    () => SupportCasesAPI.resolve(caseId.value, resolution.value.trim()),
    'CRM_CASES.RESOLVE_ERROR'
  );
</script>

<template>
  <CrmPageLayout
    :title="item ? item.title : ''"
    :back-url="accountScopedRoute('crm_alerts', {}, { type: 'case' })"
    :back-label="t('CRM_CASES.BACK')"
  >
    <template v-if="item" #meta>
      <div class="flex flex-wrap items-center gap-2 text-sm">
        <span
          class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md text-xs font-medium bg-n-iris-3 text-n-iris-11"
        >
          <span class="i-lucide-clipboard-list size-3.5" />
          {{ t('CRM_ALERTS.TYPES.CASE') }}
        </span>
        <RouterLink
          :to="
            accountScopedRoute('inbox_conversation', {
              conversation_id: item.conversation_id,
            })
          "
          class="text-n-blue-11 hover:underline"
        >
          {{ t('CRM_CASES.CONVERSATION', { id: item.conversation_id }) }}
        </RouterLink>
        <span
          v-if="statusLine"
          data-testid="case-status"
          class="text-n-slate-11"
        >
          {{ statusLine }}
        </span>
      </div>
    </template>
    <template v-if="item && item.status === 'open'" #actions>
      <Button
        data-testid="case-take"
        :label="t('CRM_ALERTS.ATTEND')"
        size="sm"
        type="button"
        :is-loading="saving"
        :disabled="saving"
        @click="take"
      />
    </template>
    <Spinner v-if="loading" class="self-center" />
    <p v-if="error" role="alert" class="mb-0 text-sm text-n-ruby-11">
      {{ t(error) }}
    </p>
    <template v-if="item">
      <CardLayout>
        <h2 class="mb-0 text-heading-3 text-n-slate-12">
          {{ t('CRM_CASES.DETAILS') }}
        </h2>
        <p
          class="mb-0 whitespace-pre-wrap break-words text-body-main text-n-slate-12"
        >
          {{ item.details }}
        </p>
      </CardLayout>
      <CardLayout>
        <template v-if="item.resolved_at">
          <h2 class="mb-0 text-heading-3 text-n-slate-12">
            {{
              t(
                item.pilot_origin
                  ? 'CRM_CASES.PILOT_RESPONSE'
                  : 'CRM_CASES.RESOLUTION'
              )
            }}
          </h2>
          <p
            class="mb-0 whitespace-pre-wrap break-words text-body-main text-n-slate-12"
          >
            {{ item.resolution }}
          </p>
        </template>
        <form v-else class="flex flex-col gap-4" @submit.prevent="resolve">
          <TextArea
            v-model="resolution"
            :label="t('CRM_CASES.RESOLUTION')"
            :max-length="4000"
            show-character-count
            auto-height
            min-height="6rem"
          />
          <Button
            type="submit"
            class="self-start"
            :disabled="saving || !resolution.trim()"
            :is-loading="saving"
            :label="
              t(
                item.pilot_origin
                  ? 'CRM_CASES.PILOT_RESOLVE'
                  : 'CRM_CASES.RESOLVE'
              )
            "
          />
        </form>
      </CardLayout>
    </template>
  </CrmPageLayout>
</template>
