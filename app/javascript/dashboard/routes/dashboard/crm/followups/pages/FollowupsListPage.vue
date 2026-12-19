<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmFollowupsAPI from 'dashboard/api/crmFollowups';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { formatDateTime } from '../../funnels/helpers/time';
import { apiErrorMessage } from '../../funnels/composables/useFunnelBoard';
import FollowupTabs from '../components/FollowupTabs.vue';
import TemplatesDialog from '../components/TemplatesDialog.vue';
import { ROUTES, TRIGGER_ICONS } from '../helpers/constants';

// List of the follow-ups of the account (administrators): trigger, on/off,
// runs in progress and last change. Turning one on asks for confirmation
// because it sends messages to customers. A notice lists the flows whose
// "open a case" step now creates an alert (cases are opened by the AI only).
const { t, locale } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const flows = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const busyIds = ref([]);
const pendingFlow = ref(null);
const pendingAction = ref(null);
const confirmDialog = ref(null);
const deleteDialog = ref(null);
const templatesDialog = ref(null);
const isDeleting = ref(false);
let loadCount = 0;

const load = async () => {
  loadCount += 1;
  const current = loadCount;
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmFollowupsAPI.get();
    if (current !== loadCount) return;
    flows.value = data.payload || [];
  } catch (error) {
    if (current === loadCount) hasError.value = true;
  } finally {
    if (current === loadCount) isLoading.value = false;
  }
};

const replaceFlow = data => {
  flows.value = flows.value.map(flow =>
    flow.id === data.id ? { ...flow, ...data } : flow
  );
};

const withBusy = async (id, action) => {
  busyIds.value = [...busyIds.value, id];
  try {
    await action();
  } finally {
    busyIds.value = busyIds.value.filter(item => item !== id);
  }
};

const setActive = (flow, active) =>
  withBusy(flow.id, async () => {
    try {
      const { data } = await CrmFollowupsAPI.update(flow.id, { active });
      replaceFlow(data);
      useAlert(
        t(active ? 'CRM_FOLLOWUPS.ACTIVATED' : 'CRM_FOLLOWUPS.DEACTIVATED')
      );
    } catch (error) {
      useAlert(apiErrorMessage(error, t('CRM_FOLLOWUPS.GENERIC_ERROR')));
    }
  });

const askToggle = flow => {
  pendingFlow.value = flow;
  pendingAction.value = flow.active ? 'deactivate' : 'activate';
  confirmDialog.value?.open();
};

const onConfirmToggle = async () => {
  const flow = pendingFlow.value;
  const active = pendingAction.value === 'activate';
  confirmDialog.value?.close();
  if (flow) await setActive(flow, active);
};

const confirmTexts = computed(() => {
  const key = `CRM_FOLLOWUPS.CONFIRM.${(pendingAction.value || 'activate').toUpperCase()}`;
  return {
    title: t(`${key}.TITLE`),
    description: t(`${key}.DESCRIPTION`),
    confirm: t(`${key}.CONFIRM`),
  };
});

const duplicate = flow =>
  withBusy(flow.id, async () => {
    try {
      const { data } = await CrmFollowupsAPI.duplicate(flow.id);
      useAlert(t('CRM_FOLLOWUPS.DUPLICATED'));
      router.push(accountScopedRoute(ROUTES.BUILDER, { flowId: data.id }));
    } catch (error) {
      useAlert(apiErrorMessage(error, t('CRM_FOLLOWUPS.GENERIC_ERROR')));
    }
  });

const onTemplateUsed = flow =>
  router.push(accountScopedRoute(ROUTES.BUILDER, { flowId: flow.id }));

const askDelete = flow => {
  pendingFlow.value = flow;
  deleteDialog.value?.open();
};

const confirmDelete = async () => {
  const flow = pendingFlow.value;
  if (!flow) return;
  isDeleting.value = true;
  try {
    await CrmFollowupsAPI.delete(flow.id);
    flows.value = flows.value.filter(item => item.id !== flow.id);
    deleteDialog.value?.close();
    useAlert(t('CRM_FOLLOWUPS.DELETED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_FOLLOWUPS.GENERIC_ERROR')));
  } finally {
    isDeleting.value = false;
  }
};

// Flows that still have an "open a case" step: it now raises an alert.
const legacyFlows = computed(() =>
  flows.value.filter(flow => flow.legacy_case_step)
);

const runsText = flow =>
  t(
    'CRM_FOLLOWUPS.LIST.ACTIVE_RUNS',
    { count: flow.active_runs_count || 0 },
    flow.active_runs_count || 0
  );

onMounted(load);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_FOLLOWUPS.LIST.TITLE')"
    :description="t('CRM_FOLLOWUPS.LIST.DESCRIPTION')"
  >
    <template #tabs>
      <FollowupTabs :current="ROUTES.INDEX" />
    </template>
    <template #actions>
      <Button
        :label="t('CRM_FOLLOWUPS.TEMPLATES.OPEN')"
        icon="i-lucide-layout-template"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        data-test="open-templates"
        @click="templatesDialog?.open()"
      />
      <Button
        :label="t('CRM_FOLLOWUPS.LIST.CREATE')"
        icon="i-lucide-plus"
        size="sm"
        type="button"
        data-test="create-flow"
        @click="router.push(accountScopedRoute(ROUTES.NEW))"
      />
    </template>

    <div
      v-if="legacyFlows.length"
      class="flex gap-3 p-4 mb-4 border rounded-xl border-n-amber-6 bg-n-amber-2"
      role="status"
      data-test="legacy-case-notice"
    >
      <Icon
        icon="i-lucide-bell-ring"
        class="flex-shrink-0 mt-0.5 size-4 text-n-amber-11"
      />
      <div class="flex flex-col min-w-0 gap-2">
        <p class="mb-0 text-sm font-medium break-words text-n-slate-12">
          {{ t('CRM_FOLLOWUPS.LIST.LEGACY_CASE.TITLE') }}
        </p>
        <p class="mb-0 text-sm break-words text-n-slate-11">
          {{ t('CRM_FOLLOWUPS.LIST.LEGACY_CASE.DESCRIPTION') }}
        </p>
        <ul class="flex flex-col gap-1 m-0 list-none">
          <li v-for="flow in legacyFlows" :key="flow.id" class="min-w-0">
            <RouterLink
              :to="accountScopedRoute(ROUTES.BUILDER, { flowId: flow.id })"
              class="text-sm font-medium break-words text-n-blue-11 hover:underline"
              data-test="legacy-case-flow"
            >
              {{ flow.name }}
            </RouterLink>
          </li>
        </ul>
      </div>
    </div>
    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_FOLLOWUPS.LIST.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_FOLLOWUPS.RETRY')"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        @click="load"
      />
    </div>
    <p
      v-else-if="!flows.length"
      class="py-10 mb-0 text-sm text-center text-n-slate-11"
      data-test="empty"
    >
      {{ t('CRM_FOLLOWUPS.LIST.EMPTY') }}
    </p>
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="flow in flows"
        :key="flow.id"
        class="flex flex-col gap-3 px-4 py-3 sm:flex-row sm:items-center"
        data-test="flow-row"
      >
        <RouterLink
          :to="accountScopedRoute(ROUTES.BUILDER, { flowId: flow.id })"
          class="flex flex-col flex-1 min-w-0 gap-1 rounded-md group"
        >
          <span
            class="text-sm font-medium break-words text-n-slate-12 group-hover:underline"
          >
            {{ flow.name }}
          </span>
          <span
            v-if="flow.description"
            class="text-sm break-words text-n-slate-11"
          >
            {{ flow.description }}
          </span>
          <span
            class="flex flex-wrap items-center text-xs gap-x-3 gap-y-1 text-n-slate-11"
          >
            <span class="inline-flex items-center gap-1">
              <Icon
                :icon="TRIGGER_ICONS[flow.trigger_type] || 'i-lucide-play'"
                class="size-3.5"
              />
              {{ t(`CRM_FOLLOWUPS.TRIGGERS.${flow.trigger_type}`) }}
            </span>
            <span
              :class="{ 'text-n-amber-11': flow.active_runs_count > 0 }"
              data-test="active-runs"
            >
              {{ runsText(flow) }}
            </span>
            <span>
              {{
                t('CRM_FOLLOWUPS.LIST.UPDATED_AT', {
                  time: formatDateTime(locale, flow.updated_at),
                })
              }}
            </span>
          </span>
        </RouterLink>
        <div class="flex items-center flex-shrink-0 gap-2">
          <span class="text-xs text-n-slate-11">
            {{ flow.active ? t('CRM_FOLLOWUPS.ON') : t('CRM_FOLLOWUPS.OFF') }}
          </span>
          <Switch
            :model-value="flow.active"
            :disabled="busyIds.includes(flow.id)"
            :aria-label="t('CRM_FOLLOWUPS.LIST.TOGGLE', { name: flow.name })"
            data-test="flow-toggle"
            @update:model-value="askToggle(flow)"
          />
          <Button
            icon="i-lucide-copy"
            size="sm"
            color="slate"
            variant="ghost"
            type="button"
            :disabled="busyIds.includes(flow.id)"
            :aria-label="t('CRM_FOLLOWUPS.LIST.DUPLICATE')"
            :title="t('CRM_FOLLOWUPS.LIST.DUPLICATE')"
            data-test="flow-duplicate"
            @click="duplicate(flow)"
          />
          <Button
            icon="i-lucide-trash-2"
            size="sm"
            color="slate"
            variant="ghost"
            type="button"
            :disabled="busyIds.includes(flow.id)"
            :aria-label="t('CRM_FOLLOWUPS.LIST.DELETE')"
            :title="t('CRM_FOLLOWUPS.LIST.DELETE')"
            data-test="flow-delete"
            @click="askDelete(flow)"
          />
        </div>
      </li>
    </ul>

    <TemplatesDialog ref="templatesDialog" @created="onTemplateUsed" />
    <Dialog
      ref="confirmDialog"
      :title="confirmTexts.title"
      :description="confirmTexts.description"
      :confirm-button-label="confirmTexts.confirm"
      :cancel-button-label="t('CRM_FOLLOWUPS.CANCEL')"
      @confirm="onConfirmToggle"
    />
    <Dialog
      ref="deleteDialog"
      type="alert"
      :title="t('CRM_FOLLOWUPS.DELETE.TITLE')"
      :description="
        t('CRM_FOLLOWUPS.DELETE.DESCRIPTION', { name: pendingFlow?.name || '' })
      "
      :confirm-button-label="t('CRM_FOLLOWUPS.DELETE.CONFIRM')"
      :cancel-button-label="t('CRM_FOLLOWUPS.CANCEL')"
      :is-loading="isDeleting"
      @confirm="confirmDelete"
    />
  </CrmPageLayout>
</template>
