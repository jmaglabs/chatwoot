<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import CrmCampaignsAPI from 'dashboard/api/crmCampaigns';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import CrmFollowupsAPI from 'dashboard/api/crmFollowups';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { apiErrorMessage } from '../../funnels/composables/useFunnelBoard';
import {
  KINDS,
  LIMITS,
  MESSAGE_VARIABLES,
  ROUTES,
  campaignForm,
  campaignPayload,
} from '../helpers/constants';

// Creates or edits a draft funnel campaign: name, what it does (a message or
// a follow-up) and the audience. Saving never sends; "See audience" shows
// who it would reach right now without saving anything.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const { accountScopedRoute } = useAccount();

const inboxes = useMapGetter('inboxes/getInboxes');
const labels = useMapGetter('labels/getContactLabels');

const campaignId = computed(() => route.params.campaignId || null);
const isEdit = computed(() => Boolean(campaignId.value));

const form = ref(campaignForm());
const funnels = ref([]);
const flows = ref([]);
const isLoading = ref(true);
const loadError = ref(false);
const notEditable = ref(false);
const isSaving = ref(false);
const preview = ref(null);
const isPreviewing = ref(false);

const chooseLabel = computed(() => t('CRM_CAMPAIGNS.FORM.CHOOSE'));

const kindOptions = computed(() =>
  KINDS.map(kind => ({ value: kind, label: t(`CRM_CAMPAIGNS.KINDS.${kind}`) }))
);

const funnelOptions = computed(() =>
  funnels.value.map(funnel => ({
    value: String(funnel.id),
    label: funnel.name,
  }))
);

const flowOptions = computed(() =>
  flows.value.map(flow => ({
    value: String(flow.id),
    label: flow.active
      ? flow.name
      : `${flow.name} ${t('CRM_CAMPAIGNS.FORM.FLOW_OFF')}`,
  }))
);

const labelOptions = computed(() =>
  (labels.value || []).map(label => ({
    value: label.title,
    label: label.title,
  }))
);

const stages = computed(() => {
  const funnel = funnels.value.find(
    item => String(item.id) === form.value.funnelId
  );
  return funnel?.stages || [];
});

const canSave = computed(
  () =>
    !isSaving.value &&
    form.value.name.trim().length > 0 &&
    Boolean(form.value.kind) &&
    Boolean(form.value.funnelId) &&
    (form.value.kind !== 'message' || form.value.content.trim().length > 0) &&
    (form.value.kind !== 'flow' || Boolean(form.value.flowId))
);

const audienceKey = computed(() =>
  JSON.stringify(campaignPayload(form.value).audience)
);

// A preview is only true for the filters it was made with.
watch(audienceKey, () => {
  preview.value = null;
});

const toggle = (field, id) => {
  const value = String(id);
  const list = form.value[field];
  form.value[field] = list.includes(value)
    ? list.filter(item => item !== value)
    : [...list, value];
};

const setFunnel = value => {
  form.value.funnelId = value ? String(value) : '';
  form.value.stageIds = [];
};

const addVariable = variable => {
  const content = form.value.content || '';
  const spacer = content && !/\s$/.test(content) ? ' ' : '';
  form.value.content = `${content}${spacer}{{${variable}}}`;
};

const loadLookups = async () => {
  const [funnelsResult, flowsResult] = await Promise.allSettled([
    CrmFunnelsAPI.get(),
    CrmFollowupsAPI.get(),
  ]);
  if (funnelsResult.status === 'fulfilled') {
    funnels.value = funnelsResult.value.data.payload || [];
  }
  if (flowsResult.status === 'fulfilled') {
    flows.value = flowsResult.value.data.payload || [];
  }
};

const loadCampaign = async () => {
  if (!isEdit.value) return;
  const { data } = await CrmCampaignsAPI.show(campaignId.value);
  if (!data.editable) {
    notEditable.value = true;
    return;
  }
  form.value = campaignForm(data);
};

const load = async () => {
  isLoading.value = true;
  loadError.value = false;
  notEditable.value = false;
  try {
    await Promise.all([loadLookups(), loadCampaign()]);
  } catch (error) {
    loadError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const runPreview = async () => {
  if (!form.value.funnelId) return;
  isPreviewing.value = true;
  try {
    const { data } = await CrmCampaignsAPI.preview(
      campaignPayload(form.value).audience
    );
    preview.value = data;
  } catch (error) {
    preview.value = null;
    useAlert(apiErrorMessage(error, t('CRM_CAMPAIGNS.GENERIC_ERROR')));
  } finally {
    isPreviewing.value = false;
  }
};

const save = async () => {
  if (!canSave.value) return;
  isSaving.value = true;
  try {
    const payload = campaignPayload(form.value);
    const { data } = isEdit.value
      ? await CrmCampaignsAPI.update(campaignId.value, payload)
      : await CrmCampaignsAPI.create(payload);
    useAlert(t('CRM_CAMPAIGNS.FORM.SAVED'));
    router.push(accountScopedRoute(ROUTES.DETAIL, { campaignId: data.id }));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_CAMPAIGNS.GENERIC_ERROR')));
  } finally {
    isSaving.value = false;
  }
};

const backUrl = computed(() =>
  isEdit.value
    ? accountScopedRoute(ROUTES.DETAIL, { campaignId: campaignId.value })
    : accountScopedRoute(ROUTES.INDEX)
);

onMounted(() => {
  store.dispatch('labels/get');
  load();
});
</script>

<template>
  <CrmPageLayout
    :title="
      isEdit
        ? t('CRM_CAMPAIGNS.FORM.EDIT_TITLE')
        : t('CRM_CAMPAIGNS.FORM.NEW_TITLE')
    "
    :description="t('CRM_CAMPAIGNS.FORM.DESCRIPTION')"
    :back-url="backUrl"
    :back-label="t('CRM_CAMPAIGNS.BACK')"
  >
    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="loadError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_CAMPAIGNS.FORM.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_CAMPAIGNS.RETRY')"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        @click="load"
      />
    </div>
    <div
      v-else-if="notEditable"
      class="flex flex-col items-center gap-3 py-10 text-center"
      data-test="not-editable"
    >
      <p class="mb-0 text-sm text-n-slate-11">
        {{ t('CRM_CAMPAIGNS.FORM.NOT_EDITABLE') }}
      </p>
      <Button
        :label="t('CRM_CAMPAIGNS.FORM.OPEN_CAMPAIGN')"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        @click="router.push(backUrl)"
      />
    </div>
    <form
      v-else
      class="flex flex-col min-w-0 gap-6"
      data-test="campaign-form"
      @submit.prevent="save"
    >
      <section class="flex flex-col min-w-0 gap-4">
        <Input
          v-model="form.name"
          :label="t('CRM_CAMPAIGNS.FORM.NAME')"
          :placeholder="t('CRM_CAMPAIGNS.FORM.NAME_PLACEHOLDER')"
          data-field="name"
        />

        <label class="flex flex-col min-w-0 gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_CAMPAIGNS.FORM.KIND') }}
          </span>
          <Select
            v-model="form.kind"
            class="!w-full [&>select]:w-full"
            data-field="kind"
            :options="kindOptions"
            :placeholder="chooseLabel"
          />
          <span
            v-if="form.kind"
            class="text-sm break-words text-n-slate-11"
            data-test="kind-hint"
          >
            {{ t(`CRM_CAMPAIGNS.KIND_HINTS.${form.kind}`) }}
          </span>
        </label>

        <template v-if="form.kind === 'message'">
          <TextArea
            v-model="form.content"
            :label="t('CRM_CAMPAIGNS.FORM.MESSAGE')"
            :placeholder="t('CRM_CAMPAIGNS.FORM.MESSAGE_PLACEHOLDER')"
            :max-length="LIMITS.CONTENT_MAX"
            show-character-count
            auto-height
            min-height="8rem"
            data-field="content"
          />
          <div class="flex flex-col min-w-0 gap-2">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('CRM_CAMPAIGNS.FORM.INSERT_VARIABLE') }}
            </span>
            <div class="flex flex-wrap gap-2">
              <Button
                v-for="variable in MESSAGE_VARIABLES"
                :key="variable"
                :label="
                  t(`CRM_CAMPAIGNS.VARIABLES.${variable.replace('.', '_')}`)
                "
                size="xs"
                color="slate"
                variant="faded"
                type="button"
                :data-variable="variable"
                @click="addVariable(variable)"
              />
            </div>
            <p class="mb-0 text-sm break-words text-n-slate-11">
              {{ t('CRM_CAMPAIGNS.FORM.MESSAGE_HINT') }}
            </p>
          </div>
        </template>

        <label v-if="form.kind === 'flow'" class="flex flex-col min-w-0 gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_CAMPAIGNS.FORM.FLOW') }}
          </span>
          <Select
            v-model="form.flowId"
            class="!w-full [&>select]:w-full"
            data-field="flow"
            :options="flowOptions"
            :placeholder="chooseLabel"
          />
          <span
            v-if="!flows.length"
            class="text-sm break-words text-n-slate-11"
            data-test="no-flows"
          >
            {{ t('CRM_CAMPAIGNS.FORM.FLOW_EMPTY') }}
          </span>
        </label>
      </section>

      <section
        class="flex flex-col min-w-0 gap-4 p-4 border rounded-xl border-n-weak"
      >
        <div class="flex flex-col gap-1">
          <h2 class="m-0 text-base font-medium text-n-slate-12">
            {{ t('CRM_CAMPAIGNS.FORM.AUDIENCE') }}
          </h2>
          <p class="mb-0 text-sm break-words text-n-slate-11">
            {{ t('CRM_CAMPAIGNS.FORM.AUDIENCE_HINT') }}
          </p>
        </div>

        <label class="flex flex-col min-w-0 gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_CAMPAIGNS.FORM.FUNNEL') }}
          </span>
          <Select
            :model-value="form.funnelId"
            class="!w-full [&>select]:w-full"
            data-field="funnel"
            :options="funnelOptions"
            :placeholder="chooseLabel"
            @update:model-value="setFunnel"
          />
        </label>

        <fieldset
          v-if="stages.length"
          class="flex flex-col min-w-0 gap-2 p-0 m-0 border-0"
          data-field="stages"
        >
          <legend class="mb-1 text-sm font-medium text-n-slate-12">
            {{ t('CRM_CAMPAIGNS.FORM.STAGES') }}
          </legend>
          <div class="flex flex-wrap gap-2">
            <label
              v-for="stage in stages"
              :key="stage.id"
              class="inline-flex items-center max-w-full gap-1.5 px-2 py-1 text-sm break-words border rounded-md cursor-pointer border-n-weak text-n-slate-12 has-[:checked]:bg-n-alpha-2 has-[:focus-visible]:ring-2 has-[:focus-visible]:ring-n-brand"
            >
              <input
                type="checkbox"
                class="flex-shrink-0 m-0"
                :checked="form.stageIds.includes(String(stage.id))"
                @change="toggle('stageIds', stage.id)"
              />
              <span class="min-w-0 break-words">{{ stage.name }}</span>
            </label>
          </div>
          <p class="mb-0 text-sm break-words text-n-slate-11">
            {{ t('CRM_CAMPAIGNS.FORM.STAGES_HINT') }}
          </p>
        </fieldset>

        <fieldset
          v-if="inboxes.length"
          class="flex flex-col min-w-0 gap-2 p-0 m-0 border-0"
          data-field="inboxes"
        >
          <legend class="mb-1 text-sm font-medium text-n-slate-12">
            {{ t('CRM_CAMPAIGNS.FORM.INBOXES') }}
          </legend>
          <div class="flex flex-wrap gap-2">
            <label
              v-for="inbox in inboxes"
              :key="inbox.id"
              class="inline-flex items-center max-w-full gap-1.5 px-2 py-1 text-sm border rounded-md cursor-pointer border-n-weak text-n-slate-12 has-[:checked]:bg-n-alpha-2 has-[:focus-visible]:ring-2 has-[:focus-visible]:ring-n-brand"
            >
              <input
                type="checkbox"
                class="flex-shrink-0 m-0"
                :checked="form.inboxIds.includes(String(inbox.id))"
                @change="toggle('inboxIds', inbox.id)"
              />
              <span class="min-w-0 break-words">{{ inbox.name }}</span>
            </label>
          </div>
          <p class="mb-0 text-sm break-words text-n-slate-11">
            {{ t('CRM_CAMPAIGNS.FORM.INBOXES_HINT') }}
          </p>
        </fieldset>

        <label class="flex flex-col min-w-0 gap-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_CAMPAIGNS.FORM.LABEL') }}
          </span>
          <Select
            v-model="form.label"
            class="!w-full [&>select]:w-full"
            data-field="label"
            :options="[
              { value: '', label: t('CRM_CAMPAIGNS.FORM.ANY_LABEL') },
              ...labelOptions,
            ]"
          />
        </label>

        <div class="flex flex-wrap items-center gap-3">
          <Button
            :label="t('CRM_CAMPAIGNS.FORM.PREVIEW')"
            icon="i-lucide-users"
            size="sm"
            color="slate"
            variant="faded"
            type="button"
            :disabled="!form.funnelId"
            :is-loading="isPreviewing"
            data-test="preview"
            @click="runPreview"
          />
        </div>

        <div
          v-if="preview"
          class="flex flex-col min-w-0 gap-3 p-3 rounded-lg bg-n-alpha-1"
          data-test="preview-result"
        >
          <div class="flex flex-col gap-1">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('CRM_CAMPAIGNS.PREVIEW.TITLE') }}
            </span>
            <span class="text-lg font-semibold text-n-slate-12">
              {{ t('CRM_CAMPAIGNS.PREVIEW.COUNT', { count: preview.count }) }}
            </span>
          </div>
          <p
            v-if="preview.over_limit"
            role="alert"
            class="mb-0 text-sm break-words text-n-ruby-11"
            data-test="preview-over-limit"
          >
            {{
              t('CRM_CAMPAIGNS.PREVIEW.OVER_LIMIT', {
                max: preview.max_recipients,
              })
            }}
          </p>
          <p
            v-if="preview.account_paused"
            class="mb-0 text-sm break-words text-n-amber-11"
            data-test="preview-paused"
          >
            {{ t('CRM_CAMPAIGNS.PREVIEW.PAUSED') }}
          </p>
          <p
            v-if="preview.opted_out_count"
            class="mb-0 text-sm break-words text-n-amber-11"
            data-test="preview-opted-out"
          >
            {{
              t('CRM_CAMPAIGNS.PREVIEW.OPTED_OUT', {
                count: preview.opted_out_count,
              })
            }}
          </p>
          <p
            v-if="!preview.count"
            class="mb-0 text-sm break-words text-n-slate-11"
          >
            {{ t('CRM_CAMPAIGNS.PREVIEW.EMPTY') }}
          </p>
          <div v-else class="flex flex-col min-w-0 gap-2">
            <span class="text-xs font-medium text-n-slate-11">
              {{ t('CRM_CAMPAIGNS.PREVIEW.SAMPLE') }}
            </span>
            <ul
              class="flex flex-col m-0 list-none divide-y divide-n-weak"
              data-test="preview-sample"
            >
              <li
                v-for="item in preview.sample"
                :key="item.id"
                class="flex flex-col min-w-0 gap-0.5 py-2"
              >
                <span class="text-sm break-words text-n-slate-12">
                  {{
                    item.contact_name || t('CRM_CAMPAIGNS.PREVIEW.NO_CONTACT')
                  }}
                </span>
                <span class="text-xs break-words text-n-slate-11">
                  {{
                    [item.title, item.stage_name, item.inbox_name]
                      .filter(Boolean)
                      .join(' · ')
                  }}
                </span>
              </li>
            </ul>
          </div>
        </div>
      </section>

      <div class="flex flex-wrap items-center justify-end gap-3">
        <Button
          :label="t('CRM_CAMPAIGNS.CANCEL')"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          @click="router.push(backUrl)"
        />
        <Button
          :label="t('CRM_CAMPAIGNS.FORM.SAVE')"
          size="sm"
          type="submit"
          :disabled="!canSave"
          :is-loading="isSaving"
          data-test="save"
        />
      </div>
    </form>
  </CrmPageLayout>
</template>
