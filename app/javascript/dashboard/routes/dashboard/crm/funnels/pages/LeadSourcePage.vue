<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import CrmLeadSourcesAPI from 'dashboard/api/crmLeadSources';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import LeadSourceForm from '../components/leadSources/LeadSourceForm.vue';
import LeadSourceIntegration from '../components/leadSources/LeadSourceIntegration.vue';
import LeadSourceEvents from '../components/leadSources/LeadSourceEvents.vue';
import { apiErrorMessage } from '../composables/useFunnelBoard';
import { ROUTES } from '../helpers/constants';

// Create or edit one lead source (administrators). Editing also shows the
// public address, the examples and the last deliveries.
const { t } = useI18n();
const router = useRouter();
const store = useStore();
const { route, accountScopedRoute } = useAccount();

const agents = useMapGetter('agents/getAgents');
const inboxes = useMapGetter('inboxes/getInboxes');
const labels = useMapGetter('labels/getLabels');

const source = ref(null);
const funnels = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const isMissing = ref(false);
const isSaving = ref(false);
const saveError = ref('');
const formKey = ref(0);
const events = ref([]);
const eventsLoading = ref(false);
const eventsError = ref(false);
const deleteDialog = ref(null);
const isDeleting = ref(false);
let loadCount = 0;

const isNew = computed(() => route.name === ROUTES.LEAD_SOURCE_NEW);
const sourceId = computed(() => Number(route.params.sourceId) || null);

const goToList = () => router.push(accountScopedRoute(ROUTES.LEAD_SOURCES));

const loadEvents = async () => {
  if (!sourceId.value) return;
  eventsLoading.value = true;
  eventsError.value = false;
  try {
    const { data } = await CrmLeadSourcesAPI.getEvents(sourceId.value);
    events.value = data.payload || [];
  } catch (error) {
    eventsError.value = true;
  } finally {
    eventsLoading.value = false;
  }
};

const load = async () => {
  loadCount += 1;
  const current = loadCount;
  isLoading.value = true;
  hasError.value = false;
  isMissing.value = false;
  saveError.value = '';
  try {
    const [funnelsResponse, sourceResponse] = await Promise.all([
      CrmFunnelsAPI.get(),
      isNew.value ? null : CrmLeadSourcesAPI.show(sourceId.value),
    ]);
    if (current !== loadCount) return;
    funnels.value = funnelsResponse.data.payload || [];
    source.value = sourceResponse ? sourceResponse.data : null;
    formKey.value += 1;
    if (!isNew.value) loadEvents();
  } catch (error) {
    if (current !== loadCount) return;
    source.value = null;
    if (error?.response?.status === 404) isMissing.value = true;
    else hasError.value = true;
  } finally {
    if (current === loadCount) isLoading.value = false;
  }
};

const onSubmit = async payload => {
  isSaving.value = true;
  saveError.value = '';
  try {
    if (isNew.value) {
      const { data } = await CrmLeadSourcesAPI.create(payload);
      useAlert(t('CRM_LEAD_SOURCES.CREATED'));
      router.push(
        accountScopedRoute(ROUTES.LEAD_SOURCE, { sourceId: data.id })
      );
    } else {
      const { data } = await CrmLeadSourcesAPI.update(sourceId.value, payload);
      source.value = { ...source.value, ...data };
      useAlert(t('CRM_LEAD_SOURCES.SAVED'));
    }
  } catch (error) {
    saveError.value = apiErrorMessage(
      error,
      t('CRM_LEAD_SOURCES.GENERIC_ERROR')
    );
  } finally {
    isSaving.value = false;
  }
};

const onUpdated = data => {
  source.value = { ...source.value, ...data };
};

const confirmDelete = async () => {
  isDeleting.value = true;
  try {
    await CrmLeadSourcesAPI.delete(sourceId.value);
    deleteDialog.value?.close();
    useAlert(t('CRM_LEAD_SOURCES.DELETED'));
    goToList();
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_LEAD_SOURCES.GENERIC_ERROR')));
  } finally {
    isDeleting.value = false;
  }
};

onMounted(() => {
  store.dispatch('agents/get');
  store.dispatch('labels/get');
});

watch(
  () => [route.name, sourceId.value],
  () => {
    events.value = [];
    load();
  },
  { immediate: true }
);
</script>

<template>
  <main
    class="flex flex-col flex-1 h-full min-w-0 overflow-y-auto bg-n-surface-1"
  >
    <div
      class="flex flex-col w-full max-w-5xl gap-6 px-4 pt-4 pb-8 mx-auto sm:px-6"
    >
      <div>
        <Button
          :label="t('CRM_LEAD_SOURCES.BACK')"
          icon="i-lucide-arrow-left"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          @click="goToList"
        />
      </div>

      <div v-if="isLoading" class="flex justify-center py-10">
        <Spinner />
      </div>
      <div
        v-else-if="hasError"
        class="flex flex-col items-center gap-3 py-10 text-center"
      >
        <p role="alert" class="text-sm text-n-ruby-11 mb-0">
          {{ t('CRM_LEAD_SOURCES.LOAD_ERROR') }}
        </p>
        <Button
          :label="t('CRM_LEAD_SOURCES.RETRY')"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          @click="load"
        />
      </div>
      <p
        v-else-if="isMissing"
        class="py-10 text-sm text-center text-n-slate-11 mb-0"
      >
        {{ t('CRM_LEAD_SOURCES.NOT_FOUND') }}
      </p>
      <template v-else>
        <header class="flex flex-col gap-1">
          <h1 class="text-heading-1 text-n-slate-12 mb-0">
            {{
              isNew
                ? t('CRM_LEAD_SOURCES.NEW_TITLE')
                : t('CRM_LEAD_SOURCES.EDIT_TITLE')
            }}
          </h1>
          <p class="text-sm text-n-slate-11 mb-0">
            {{ t('CRM_LEAD_SOURCES.FORM_DESCRIPTION') }}
          </p>
        </header>

        <p
          v-if="isNew && !funnels.length"
          class="py-6 text-sm text-center text-n-slate-11 mb-0"
        >
          {{ t('CRM_LEAD_SOURCES.NO_FUNNELS') }}
        </p>
        <LeadSourceForm
          v-else
          :key="formKey"
          :source="source"
          :funnels="funnels"
          :inboxes="inboxes"
          :agents="agents"
          :labels="labels"
          :is-saving="isSaving"
          :error="saveError"
          @submit="onSubmit"
          @cancel="goToList"
        />

        <template v-if="source">
          <LeadSourceIntegration
            :source="source"
            @updated="onUpdated"
            @tested="loadEvents"
          />

          <LeadSourceEvents
            :events="events"
            :is-loading="eventsLoading"
            :has-error="eventsError"
            @reload="loadEvents"
          />

          <section
            class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
            aria-labelledby="crm-lead-source-delete-title"
          >
            <h2
              id="crm-lead-source-delete-title"
              class="text-sm font-medium text-n-slate-12 mb-0"
            >
              {{ t('CRM_LEAD_SOURCES.DELETE.TITLE') }}
            </h2>
            <p class="text-sm text-n-slate-11 mb-0">
              {{ t('CRM_LEAD_SOURCES.DELETE.DESCRIPTION') }}
            </p>
            <div>
              <Button
                :label="t('CRM_LEAD_SOURCES.DELETE.CONFIRM')"
                icon="i-lucide-trash-2"
                size="sm"
                color="slate"
                variant="faded"
                type="button"
                @click="deleteDialog?.open()"
              />
            </div>
          </section>
        </template>
      </template>
    </div>

    <Dialog
      ref="deleteDialog"
      type="alert"
      :title="
        t('CRM_LEAD_SOURCES.DELETE.DIALOG_TITLE', { name: source?.name || '' })
      "
      :description="t('CRM_LEAD_SOURCES.DELETE.DESCRIPTION')"
      :confirm-button-label="t('CRM_LEAD_SOURCES.DELETE.CONFIRM')"
      :cancel-button-label="t('CRM_LEAD_SOURCES.CANCEL')"
      :is-loading="isDeleting"
      @confirm="confirmDelete"
    />
  </main>
</template>
