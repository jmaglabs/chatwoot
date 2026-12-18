<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import NextButton from 'dashboard/components-next/button/Button.vue';
import { alertFlowError, localJsonError } from './helpers';

// Flow JSON of a draft: paste it or read a .json file, check it in the browser
// and send it to Meta, which answers with the validation errors.
const props = defineProps({
  inboxId: {
    type: Number,
    required: true,
  },
  flowId: {
    type: Number,
    required: true,
  },
});

const emit = defineEmits(['saved']);

const MAX_BYTES = 1024 * 1024;

const { t } = useI18n();
const text = ref('');
const isLoading = ref(false);
const isSaving = ref(false);
const errorMessage = ref('');
const fileInput = ref(null);

const loadCurrent = async () => {
  isLoading.value = true;
  errorMessage.value = '';
  try {
    const { data } = await WhatsappFlowsAPI.flowJson(
      props.inboxId,
      props.flowId
    );
    if (data?.flow_json) text.value = data.flow_json;
    else useAlert(t('WHATSAPP_FLOWS.JSON.EMPTY_CURRENT'));
  } catch (error) {
    useAlert(
      error?.response?.data?.error || t('WHATSAPP_FLOWS.JSON.LOAD_ERROR')
    );
  } finally {
    isLoading.value = false;
  }
};

const readFile = async event => {
  const [file] = event.target.files || [];
  event.target.value = '';
  if (!file) return;
  if (file.size > MAX_BYTES) {
    errorMessage.value = t('WHATSAPP_FLOWS.JSON.FILE_TOO_LARGE');
    return;
  }
  errorMessage.value = '';
  text.value = await file.text();
};

const submit = async () => {
  const problem = localJsonError(text.value);
  if (problem) {
    errorMessage.value = problem.line
      ? t('WHATSAPP_FLOWS.JSON.INVALID_LOCAL', problem)
      : t('WHATSAPP_FLOWS.JSON.INVALID_LOCAL_NO_POSITION');
    return;
  }
  isSaving.value = true;
  errorMessage.value = '';
  try {
    const { data } = await WhatsappFlowsAPI.uploadJson(
      props.inboxId,
      props.flowId,
      text.value
    );
    const count = (data.validation_errors || []).length;
    useAlert(
      count
        ? t('WHATSAPP_FLOWS.JSON.SUCCESS_WITH_ERRORS', { count }, count)
        : t('WHATSAPP_FLOWS.JSON.SUCCESS')
    );
    emit('saved', data);
  } catch (error) {
    const body = error?.response?.data || {};
    errorMessage.value = [
      body.error || t('WHATSAPP_FLOWS.JSON.ERROR'),
      body.details,
    ]
      .filter(Boolean)
      .join(' ');
    if (body.error_kind === 'token') {
      alertFlowError(error, '', t('WHATSAPP_FLOWS.META_TOKEN.ACTION'));
    }
    // The pages stay saved here, marked as not sent: show it now.
    if (body.flow?.id === props.flowId) emit('saved', body.flow);
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <div class="flex flex-col gap-3 rounded-xl border border-n-weak p-4">
    <div class="flex flex-col gap-1">
      <h4 class="text-sm font-medium text-n-slate-12">
        {{ t('WHATSAPP_FLOWS.JSON.TITLE') }}
      </h4>
      <p class="text-sm text-n-slate-11">
        {{ t('WHATSAPP_FLOWS.JSON.DESCRIPTION') }}
      </p>
    </div>
    <div class="flex flex-wrap gap-2">
      <NextButton
        faded
        slate
        sm
        icon="i-lucide-download"
        :label="t('WHATSAPP_FLOWS.JSON.LOAD_CURRENT')"
        :is-loading="isLoading"
        data-test-id="flow-json-load"
        @click="loadCurrent"
      />
      <NextButton
        faded
        slate
        sm
        icon="i-lucide-file-json"
        :label="t('WHATSAPP_FLOWS.JSON.FILE')"
        @click="fileInput?.click()"
      />
      <input
        ref="fileInput"
        type="file"
        accept=".json,application/json"
        class="hidden"
        data-test-id="flow-json-file"
        @change="readFile"
      />
    </div>
    <textarea
      v-model="text"
      rows="16"
      spellcheck="false"
      :placeholder="t('WHATSAPP_FLOWS.JSON.PLACEHOLDER')"
      :aria-label="t('WHATSAPP_FLOWS.JSON.TITLE')"
      class="!mb-0 w-full rounded-lg border-0 bg-n-surface-1 px-3 py-2 font-mono text-xs outline outline-1 -outline-offset-1 outline-n-weak focus:outline-n-blue-9"
      data-test-id="flow-json-text"
    />
    <p
      v-if="errorMessage"
      class="text-sm text-n-ruby-11"
      data-test-id="flow-json-error"
    >
      {{ errorMessage }}
    </p>
    <div>
      <NextButton
        :label="t('WHATSAPP_FLOWS.JSON.SUBMIT')"
        :is-loading="isSaving"
        :disabled="!text.trim() || isSaving"
        data-test-id="flow-json-submit"
        @click="submit"
      />
    </div>
  </div>
</template>
