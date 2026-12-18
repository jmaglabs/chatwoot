<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import FlowBuilder from './builder/FlowBuilder.vue';
import WhatsappFlowJsonEditor from './WhatsappFlowJsonEditor.vue';
import { importFlowJson } from './builder/importer';
import { newFlowModel } from './builder/blocks';
import { saveFlowModel } from './builder/save';
import { applyMapping } from './builder/mapping';
import { useContactAttributes } from './useContactAttributes';
import FlowErrorNotice from './FlowErrorNotice.vue';
import { tokenInboxId } from './helpers';

// Visual editing of a draft: reads the current Flow JSON from Meta and opens
// it in the editor. A Flow the editor cannot represent (endpoint, dynamic
// data, other components) opens in the advanced JSON mode instead.
const props = defineProps({
  flow: { type: Object, required: true },
});

const emit = defineEmits(['back', 'saved', 'updated']);

const { t } = useI18n();
const contactAttributes = useContactAttributes();
const isLoading = ref(true);
const loadError = ref('');
const unsupported = ref('');
const initialModel = ref(null);
const currentModel = ref(null);
const builder = ref(null);
const showErrors = ref(false);
const isSaving = ref(false);
const saveError = ref('');
// The pages came from the copy saved in Chatwoot that Meta has not accepted.
const pagesPending = ref(false);
// Inbox whose token Meta refused while loading or saving, for the shortcut.
const tokenInbox = ref(null);

const blankModel = () =>
  newFlowModel({
    title: t('WHATSAPP_FLOWS.BUILDER.DEFAULTS.PAGE_TITLE', { number: 1 }),
    footerLabel: t('WHATSAPP_FLOWS.BUILDER.DEFAULTS.FOOTER_SUBMIT'),
  });

const load = async () => {
  isLoading.value = true;
  loadError.value = '';
  tokenInbox.value = null;
  try {
    const { data } = await WhatsappFlowsAPI.flowJson(
      props.flow.inbox_id,
      props.flow.id
    );
    pagesPending.value = data?.pending === true;
    if (!data?.flow_json) {
      initialModel.value = blankModel();
      return;
    }
    const { model, reason } = importFlowJson(data.flow_json);
    if (model) {
      initialModel.value = applyMapping(model, props.flow.contact_mapping);
    } else {
      unsupported.value = reason;
    }
  } catch (error) {
    loadError.value =
      error?.response?.data?.error || t('WHATSAPP_FLOWS.JSON.LOAD_ERROR');
    tokenInbox.value = tokenInboxId(error);
  } finally {
    isLoading.value = false;
  }
};

const save = async () => {
  showErrors.value = true;
  saveError.value = '';
  tokenInbox.value = null;
  if (builder.value?.issues?.length) {
    builder.value.focusFirstIssue();
    return;
  }
  isSaving.value = true;
  try {
    const { mappingSaved, ...data } = await saveFlowModel(
      props.flow.inbox_id,
      props.flow.id,
      currentModel.value
    );
    const count = (data.validation_errors || []).length;
    if (count) {
      useAlert(t('WHATSAPP_FLOWS.BUILDER.SAVE_WITH_ERRORS', { count }, count));
    } else if (!mappingSaved) {
      useAlert(t('WHATSAPP_FLOWS.BUILDER.MAPPING_SAVE_ERROR'));
    } else {
      useAlert(t('WHATSAPP_FLOWS.BUILDER.SAVE_SUCCESS'));
    }
    pagesPending.value = false;
    emit('saved', data);
  } catch (error) {
    saveError.value =
      error?.response?.data?.error || t('WHATSAPP_FLOWS.BUILDER.SAVE_ERROR');
    tokenInbox.value = tokenInboxId(error);
    // Pages Meta refused stay saved here, marked as not sent.
    const kept = error?.response?.data?.flow;
    if (kept?.id === props.flow.id) emit('updated', kept);
  } finally {
    isSaving.value = false;
  }
};

onMounted(load);
</script>

<template>
  <div class="flex flex-col gap-6">
    <div>
      <NextButton
        link
        slate
        sm
        icon="i-lucide-arrow-left"
        :label="t('WHATSAPP_FLOWS.DETAIL.BACK')"
        data-test-id="flow-edit-back"
        @click="emit('back')"
      />
    </div>
    <div class="flex flex-col gap-1">
      <h3 class="break-words text-base font-medium text-n-slate-12">
        {{ t('WHATSAPP_FLOWS.BUILDER.EDIT_TITLE', { name: flow.name }) }}
      </h3>
      <p class="text-sm text-n-slate-11">
        {{ t('WHATSAPP_FLOWS.BUILDER.DESCRIPTION') }}
      </p>
    </div>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <FlowErrorNotice
      v-else-if="loadError"
      :message="loadError"
      :inbox-id="tokenInbox"
      data-test-id="flow-edit-load-error"
    />
    <template v-else-if="unsupported">
      <div
        class="flex flex-col gap-1 rounded-xl bg-n-amber-3 p-4"
        data-test-id="flow-edit-unsupported"
      >
        <p class="text-sm font-medium text-n-amber-11">
          {{ t('WHATSAPP_FLOWS.BUILDER.UNSUPPORTED.TITLE') }}
        </p>
        <p class="text-sm text-n-amber-11">
          {{ t(`WHATSAPP_FLOWS.BUILDER.UNSUPPORTED.${unsupported}`) }}
        </p>
      </div>
      <WhatsappFlowJsonEditor
        :inbox-id="flow.inbox_id"
        :flow-id="flow.id"
        @saved="data => emit('saved', data)"
      />
    </template>
    <template v-else-if="initialModel">
      <p
        v-if="pagesPending"
        class="break-words rounded-xl bg-n-amber-3 p-4 text-sm font-medium text-n-amber-11"
        data-test-id="flow-edit-pages-pending"
      >
        {{ t('WHATSAPP_FLOWS.DETAIL.PAGES_PENDING') }}
      </p>
      <FlowBuilder
        ref="builder"
        :initial-model="initialModel"
        :show-errors="showErrors"
        :contact-attributes="contactAttributes"
        @change="value => (currentModel = value)"
      />
      <FlowErrorNotice
        v-if="saveError"
        :message="saveError"
        :inbox-id="tokenInbox"
        data-test-id="flow-edit-error"
      />
      <div class="flex flex-wrap gap-2">
        <NextButton
          :label="t('WHATSAPP_FLOWS.BUILDER.SAVE')"
          :is-loading="isSaving"
          :disabled="isSaving"
          data-test-id="flow-edit-save"
          @click="save"
        />
        <NextButton
          faded
          slate
          :label="t('WHATSAPP_FLOWS.CREATE.CANCEL')"
          @click="emit('back')"
        />
      </div>
    </template>
  </div>
</template>
