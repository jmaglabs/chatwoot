<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import OpenrouterModelPicker from './OpenrouterModelPicker.vue';
import {
  ACCOUNT_AI,
  choiceName,
  providerName,
  providerReady,
} from '../../../settings/crmAi/helpers';

// Provider and model of one AI agent, or of the AI that runs without an agent.
// "IA principal da conta" (choiceProviders) has no model of its own: it follows
// the list of Configurações da IA. Besides it, only providers with a key are
// offered. A saved provider whose key was removed stays on screen, marked, and
// is never swapped for another one. A key with its own API address may serve
// any model, so there the name is typed. OpenRouter has hundreds of models: a
// search with the price of each one (OpenrouterModelPicker).
const props = defineProps({
  // Providers of the CRM AI settings endpoint, or null while they load.
  providers: { type: Array, default: null },
  // Label of the option with no provider; without it a provider is required.
  offLabel: { type: String, default: '' },
  // Label of the first field, when the options are not providers but keys
  // (each with its label), and whether to leave out the text about the model.
  providerLabel: { type: String, default: '' },
  hideHelp: { type: Boolean, default: false },
  testPrefix: { type: String, default: 'ai-agent' },
  fieldClass: { type: String, default: '' },
});
const provider = defineModel('provider', { type: String, default: '' });
const model = defineModel('model', { type: String, default: '' });
const { t } = useI18n();

const usable = computed(() => (props.providers || []).filter(providerReady));
const current = computed(() =>
  usable.value.find(item => item.id === provider.value)
);
const isMissingKey = computed(() =>
  Boolean(props.providers && provider.value && !current.value)
);

const providerOptions = computed(() => {
  const options = usable.value.map(item => ({
    value: item.id,
    label: item.label || choiceName(t, item.id),
  }));
  if (provider.value && !current.value) {
    const name = choiceName(t, provider.value);
    options.unshift({
      value: provider.value,
      label: isMissingKey.value
        ? t('CRM_AI.CHOICE.PROVIDER_WITHOUT_KEY', { provider: name })
        : name,
      disabled: isMissingKey.value,
    });
  }
  return options;
});

const models = computed(() =>
  [...new Set([model.value, ...(current.value?.models || [])])].filter(Boolean)
);
const hasOwnAddress = computed(() => Boolean(current.value?.api_base_url));
const hasCatalog = computed(() => Boolean(current.value?.catalog));

const placeholder = computed(() =>
  props.providerLabel
    ? t('CRM_AI.CHAIN.KEY_PLACEHOLDER')
    : t('CRM_AI.CHOICE.PROVIDER_PLACEHOLDER')
);
const isAccountAi = computed(() => provider.value === ACCOUNT_AI);

const helpText = computed(() => {
  if (isAccountAi.value) {
    const { main } = current.value;
    return t('CRM_AI.CHOICE.ACCOUNT_HELP', {
      ai: [providerName(main?.provider), main?.model]
        .filter(Boolean)
        .join(' · '),
    });
  }
  if (hasCatalog.value) return t('CRM_AI.CHOICE.OPENROUTER.HELP');
  return hasOwnAddress.value
    ? t('CRM_AI.CHOICE.MODEL_ADDRESS_HELP')
    : t('CRM_AI.CHOICE.MODEL_HELP');
});

// A model belongs to its provider: changing the provider clears it.
const setProvider = event => {
  if (event.target.value === provider.value) return;
  provider.value = event.target.value;
  model.value = '';
};
</script>

<template>
  <div class="grid gap-4 sm:grid-cols-2">
    <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
      {{ providerLabel || t('CRM_AI.CHOICE.PROVIDER') }}
      <select
        :value="provider"
        :data-testid="`${testPrefix}-provider`"
        class="ltr:pr-6 rtl:pl-6"
        :class="fieldClass"
        @change="setProvider"
      >
        <option value="" :disabled="!offLabel">
          {{ offLabel || placeholder }}
        </option>
        <option
          v-for="option in providerOptions"
          :key="option.value"
          :value="option.value"
          :disabled="option.disabled"
        >
          {{ option.label }}
        </option>
      </select>
    </label>
    <OpenrouterModelPicker
      v-if="hasCatalog"
      v-model="model"
      :test-prefix="testPrefix"
      :field-class="fieldClass"
    />
    <label
      v-else-if="(provider || !offLabel) && !isAccountAi"
      class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12"
    >
      {{ t('CRM_AI.CHOICE.MODEL') }}
      <input
        v-if="hasOwnAddress"
        v-model="model"
        :data-testid="`${testPrefix}-model`"
        type="text"
        maxlength="120"
        autocomplete="off"
        spellcheck="false"
        :placeholder="t('CRM_AI.CHOICE.MODEL_ADDRESS_PLACEHOLDER')"
        :class="fieldClass"
      />
      <select
        v-else
        v-model="model"
        :data-testid="`${testPrefix}-model`"
        class="ltr:pr-6 rtl:pl-6 disabled:opacity-60"
        :class="fieldClass"
        :disabled="!current"
      >
        <option value="" disabled>
          {{ t('CRM_AI.CHOICE.MODEL_PLACEHOLDER') }}
        </option>
        <option v-for="name in models" :key="name" :value="name">
          {{ name }}
        </option>
      </select>
    </label>
    <p
      v-if="provider && current && !hideHelp"
      class="mb-0 text-xs break-words sm:col-span-2 text-n-slate-11"
      :data-testid="`${testPrefix}-choice-help`"
    >
      {{ helpText }}
    </p>
  </div>
</template>
