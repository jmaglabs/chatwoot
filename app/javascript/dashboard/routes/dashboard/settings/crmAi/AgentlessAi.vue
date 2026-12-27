<script setup>
import { computed, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAPI from 'dashboard/api/crmAi';
import NextButton from 'dashboard/components-next/button/Button.vue';
import AiProviderModelFields from '../../crm/aiAgents/components/AiProviderModelFields.vue';
import { ACCOUNT_AI, choiceName, choiceReady, providerReady } from './helpers';

// Provider and model of the AI that runs where there is no AI agent. It is not
// a default of the agents: they never use it. No provider means these features
// are off.
const props = defineProps({
  settings: { type: Object, required: true },
  providers: { type: Array, required: true },
});
const emit = defineEmits(['updated']);
const { t } = useI18n();

const FIELD_CLASS =
  'w-full !mb-0 px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';

const form = reactive({ provider: '', model: '' });
const isSaving = ref(false);
const errorMessage = ref('');

const savedProvider = computed(() => props.settings.agentless_provider || '');
const savedModel = computed(() => props.settings.agentless_model || '');
watch(
  [savedProvider, savedModel],
  ([provider, model]) => {
    Object.assign(form, { provider, model });
    errorMessage.value = '';
  },
  { immediate: true }
);

const hasAnyKey = computed(() => props.providers.some(providerReady));
const savedWithoutKey = computed(
  () =>
    Boolean(savedProvider.value) &&
    !choiceReady(props.providers, savedProvider.value)
);

const save = async () => {
  if (isSaving.value) return;
  const model = form.model.trim();
  errorMessage.value = '';
  if (form.provider && form.provider !== ACCOUNT_AI && !model) {
    errorMessage.value = t('CRM_AI.AGENTLESS.NEED_MODEL');
    return;
  }
  isSaving.value = true;
  try {
    const { data } = await CrmAiAPI.updateSettings({
      agentless_provider: form.provider || null,
      agentless_model: form.provider ? model : null,
    });
    useAlert(t('CRM_AI.AGENTLESS.SAVED'));
    emit('updated', data);
  } catch (error) {
    errorMessage.value =
      error?.response?.data?.message || t('CRM_AI.SAVE_ERROR');
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <form
    class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
    data-testid="ai-agentless"
    novalidate
    @submit.prevent="save"
  >
    <div class="flex flex-col gap-1 min-w-0">
      <h3 class="text-heading-3 text-n-slate-12 mb-0 break-words">
        {{ t('CRM_AI.AGENTLESS.TITLE') }}
      </h3>
      <p class="text-label-small text-n-slate-11 mb-0 break-words">
        {{ t('CRM_AI.AGENTLESS.DESCRIPTION') }}
      </p>
    </div>

    <p
      v-if="!savedProvider"
      role="status"
      class="text-body-main text-n-slate-12 mb-0 break-words"
      data-testid="ai-agentless-off"
    >
      {{ t('CRM_AI.AGENTLESS.OFF') }}
    </p>
    <p
      v-else-if="savedWithoutKey"
      role="status"
      class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
      data-testid="ai-agentless-without-key"
    >
      {{
        t('CRM_AI.AGENTLESS.WITHOUT_KEY', {
          provider: choiceName(t, savedProvider),
        })
      }}
    </p>

    <template v-if="hasAnyKey || savedProvider">
      <AiProviderModelFields
        v-model:provider="form.provider"
        v-model:model="form.model"
        :providers="providers"
        :off-label="t('CRM_AI.AGENTLESS.OFF_OPTION')"
        test-prefix="ai-agentless"
        :field-class="FIELD_CLASS"
      />
      <p
        v-if="errorMessage"
        role="alert"
        class="rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main mb-0 break-words"
        data-testid="ai-agentless-error"
      >
        {{ errorMessage }}
      </p>
      <div>
        <NextButton
          type="submit"
          data-testid="ai-agentless-save"
          :label="t('CRM_AI.AGENTLESS.SAVE')"
          sm
          :is-loading="isSaving"
          :disabled="isSaving"
        />
      </div>
    </template>
  </form>
</template>
