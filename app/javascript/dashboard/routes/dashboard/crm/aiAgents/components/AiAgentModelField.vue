<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

// Model of one AI agent. The options are the models of the provider the account
// chose in Settings > Inteligência artificial, plus a saved model outside the
// list. An account with its own API address types the name of the model.
const props = defineProps({
  // Answer of the CRM AI settings endpoint, or null while it loads.
  aiSettings: { type: Object, default: null },
  fieldClass: { type: String, default: '' },
});
const model = defineModel({ type: String, default: '' });
const { t } = useI18n();

const status = computed(() => props.aiSettings?.provider_status);
const defaultModel = computed(() => status.value?.effective_model);
const hasOwnAddress = computed(() =>
  Boolean(props.aiSettings?.settings?.api_base_url)
);

const defaultLabel = computed(() =>
  defaultModel.value
    ? t('CRM_AI_AGENTS.FORM.MODEL_DEFAULT', { model: defaultModel.value })
    : t('CRM_AI_AGENTS.FORM.MODEL_DEFAULT_UNKNOWN')
);

const models = computed(() => {
  const provider = status.value?.providers?.find(
    item => item.id === status.value.effective_provider
  );
  return [...new Set([model.value, ...(provider?.models || [])])].filter(
    Boolean
  );
});
</script>

<template>
  <label class="flex flex-col gap-1 text-sm text-n-slate-12">
    {{ t('CRM_AI_AGENTS.FORM.MODEL') }}
    <input
      v-if="hasOwnAddress"
      v-model="model"
      data-testid="ai-agent-model"
      type="text"
      maxlength="120"
      autocomplete="off"
      spellcheck="false"
      :placeholder="defaultLabel"
      :class="fieldClass"
    />
    <select
      v-else
      v-model="model"
      data-testid="ai-agent-model"
      class="ltr:pr-6 rtl:pl-6"
      :class="fieldClass"
    >
      <option value="">{{ defaultLabel }}</option>
      <option v-for="name in models" :key="name" :value="name">
        {{ name }}
      </option>
    </select>
    <span class="text-xs text-n-slate-11">
      {{
        hasOwnAddress
          ? t('CRM_AI_AGENTS.FORM.MODEL_ADDRESS_HELP')
          : t('CRM_AI_AGENTS.FORM.MODEL_HELP')
      }}
    </span>
  </label>
</template>
