<script setup>
import { computed, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAPI from 'dashboard/api/crmAi';
import NextButton from 'dashboard/components-next/button/Button.vue';
import AiProviderModelFields from '../../crm/aiAgents/components/AiProviderModelFields.vue';
import { ACCOUNT_AI, providerReady } from './helpers';

// Configurações da IA > Padrões dos agentes: the provider and model a new agent
// starts with (it can change them), and the language and tone of every agent.
// The instructions of an agent win when they ask for another language or tone.
const props = defineProps({
  settings: { type: Object, required: true },
  providers: { type: Array, required: true },
});
const emit = defineEmits(['updated']);
const { t } = useI18n();

const FIELD_CLASS =
  'w-full !mb-0 px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';

const LANGUAGES = computed(() => [
  { value: '', label: t('CRM_AI.AGENT_DEFAULTS.LANGUAGES.AUTO') },
  { value: 'pt-BR', label: t('CRM_AI.AGENT_DEFAULTS.LANGUAGES.PT_BR') },
  { value: 'en', label: t('CRM_AI.AGENT_DEFAULTS.LANGUAGES.EN') },
  { value: 'es', label: t('CRM_AI.AGENT_DEFAULTS.LANGUAGES.ES') },
]);
const TONES = computed(() => [
  { value: 'polite', label: t('CRM_AI.AGENT_DEFAULTS.TONES.POLITE') },
  { value: 'friendly', label: t('CRM_AI.AGENT_DEFAULTS.TONES.FRIENDLY') },
  { value: 'formal', label: t('CRM_AI.AGENT_DEFAULTS.TONES.FORMAL') },
  { value: 'casual', label: t('CRM_AI.AGENT_DEFAULTS.TONES.CASUAL') },
]);

const form = reactive({ provider: '', model: '', language: '', tone: '' });
const isSaving = ref(false);
const errorMessage = ref('');

// Only its own saved values reset the form: saving another section keeps what is typed here.
watch(
  () => [
    props.settings.default_agent_provider,
    props.settings.default_agent_model,
    props.settings.agent_language,
    props.settings.agent_tone,
  ],
  ([provider, model, language, tone]) => {
    Object.assign(form, {
      provider: provider || '',
      model: model || '',
      language: language || '',
      tone: tone || 'polite',
    });
    errorMessage.value = '';
  },
  { immediate: true }
);

const hasAnyKey = computed(() => props.providers.some(providerReady));

const save = async () => {
  if (isSaving.value) return;
  const model = form.model.trim();
  errorMessage.value = '';
  if (form.provider && form.provider !== ACCOUNT_AI && !model) {
    errorMessage.value = t('CRM_AI.AGENT_DEFAULTS.NEED_MODEL');
    return;
  }
  isSaving.value = true;
  try {
    const { data } = await CrmAiAPI.updateSettings({
      default_agent_provider: form.provider || null,
      default_agent_model: form.provider ? model : null,
      agent_language: form.language || null,
      agent_tone: form.tone === 'polite' ? null : form.tone,
    });
    useAlert(t('CRM_AI.AGENT_DEFAULTS.SAVED'));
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
    class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4 min-w-0"
    data-testid="ai-agent-defaults"
    novalidate
    @submit.prevent="save"
  >
    <div class="flex flex-col gap-1 min-w-0">
      <h3 class="text-heading-3 text-n-slate-12 mb-0 break-words">
        {{ t('CRM_AI.AGENT_DEFAULTS.TITLE') }}
      </h3>
      <p class="text-label-small text-n-slate-11 mb-0 break-words">
        {{ t('CRM_AI.AGENT_DEFAULTS.DESCRIPTION') }}
      </p>
    </div>

    <div class="flex flex-col gap-2 min-w-0">
      <h4 class="text-body-main font-medium text-n-slate-12 mb-0 break-words">
        {{ t('CRM_AI.AGENT_DEFAULTS.NEW_AGENTS') }}
      </h4>
      <AiProviderModelFields
        v-if="hasAnyKey || form.provider"
        v-model:provider="form.provider"
        v-model:model="form.model"
        :providers="providers"
        :off-label="t('CRM_AI.AGENT_DEFAULTS.NO_DEFAULT')"
        test-prefix="ai-agent-defaults"
        :field-class="FIELD_CLASS"
      />
      <p
        v-else
        class="text-body-main text-n-slate-11 mb-0 break-words"
        data-testid="ai-agent-defaults-no-key"
      >
        {{ t('CRM_AI.AGENT_DEFAULTS.NO_KEY') }}
      </p>
    </div>

    <div class="grid gap-4 sm:grid-cols-2">
      <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI.AGENT_DEFAULTS.LANGUAGE') }}
        <select
          v-model="form.language"
          data-testid="ai-agent-defaults-language"
          class="ltr:pr-6 rtl:pl-6"
          :class="FIELD_CLASS"
        >
          <option
            v-for="option in LANGUAGES"
            :key="option.value"
            :value="option.value"
          >
            {{ option.label }}
          </option>
        </select>
      </label>
      <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI.AGENT_DEFAULTS.TONE') }}
        <select
          v-model="form.tone"
          data-testid="ai-agent-defaults-tone"
          class="ltr:pr-6 rtl:pl-6"
          :class="FIELD_CLASS"
        >
          <option
            v-for="option in TONES"
            :key="option.value"
            :value="option.value"
          >
            {{ option.label }}
          </option>
        </select>
      </label>
      <p class="mb-0 text-xs break-words sm:col-span-2 text-n-slate-11">
        {{ t('CRM_AI.AGENT_DEFAULTS.STYLE_HELP') }}
      </p>
    </div>

    <p
      v-if="errorMessage"
      role="alert"
      class="rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main mb-0 break-words"
      data-testid="ai-agent-defaults-error"
    >
      {{ errorMessage }}
    </p>
    <div>
      <NextButton
        type="submit"
        data-testid="ai-agent-defaults-save"
        :label="t('CRM_AI.AGENT_DEFAULTS.SAVE')"
        sm
        :is-loading="isSaving"
        :disabled="isSaving"
      />
    </div>
  </form>
</template>
