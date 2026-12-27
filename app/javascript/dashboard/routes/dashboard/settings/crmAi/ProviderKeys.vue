<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import ProviderKeyCard from './ProviderKeyCard.vue';
import VoiceKeyCard from './VoiceKeyCard.vue';

// Every key the account saved of one AI provider, each with its card, and the
// form of one more. Which one the agents use, and the reserves, are chosen in
// Configurações da IA (AccountAiChain.vue). OpenRouter has the card of the voice
// keys, because its key serves the voices too.
const props = defineProps({
  // One item of provider_status.providers of the CRM AI settings endpoint.
  provider: { type: Object, required: true },
  // The whole answer of that endpoint.
  data: { type: Object, required: true },
  encryptionMissing: { type: Boolean, default: false },
  isOpenrouter: { type: Boolean, default: false },
});
const emit = defineEmits(['updated']);
const { t } = useI18n();

// As CrmAiAccountKey::MAX_PER_PROVIDER.
const MAX_KEYS = 10;

const isAdding = ref(false);
const keys = computed(() => props.provider.keys || []);
const card = computed(() =>
  props.isOpenrouter ? VoiceKeyCard : ProviderKeyCard
);
const cardProps = computed(() => ({
  provider: props.provider,
  encryptionMissing: props.encryptionMissing,
  accountAi: {
    chain: props.data.settings?.ai_chain || [],
    usedBy: props.data.account_ai?.used_by || [],
    ready: Boolean(props.data.account_ai?.ready),
  },
  ...(props.isOpenrouter && { everywhere: true }),
}));
watch(
  () => props.provider.id,
  () => {
    isAdding.value = false;
  }
);
</script>

<template>
  <ul
    class="flex flex-col m-0 list-none divide-y divide-n-weak"
    data-testid="ai-provider-key-list"
  >
    <li
      v-if="isOpenrouter && keys.length"
      class="p-4 text-body-main text-n-slate-11 break-words"
      data-testid="ai-voice-unlocks"
    >
      {{ t('CRM_AI.OPENROUTER.UNLOCKS') }}
    </li>
    <component
      :is="card"
      v-for="key in keys"
      :key="key.id"
      v-bind="cardProps"
      :saved-key="key"
      @updated="emit('updated', $event)"
    />
    <component
      :is="card"
      v-if="!keys.length"
      v-bind="cardProps"
      @updated="emit('updated', $event)"
    />
    <component
      :is="card"
      v-else-if="isAdding"
      v-bind="cardProps"
      is-new
      @updated="emit('updated', $event)"
      @cancel="isAdding = false"
    />
    <li
      v-else-if="keys.length < MAX_KEYS"
      class="flex flex-col items-start gap-2 p-4 min-w-0"
    >
      <NextButton
        type="button"
        data-testid="ai-provider-add-another"
        icon="i-lucide-plus"
        :label="t('CRM_AI.KEYS.ADD_ANOTHER')"
        :disabled="encryptionMissing"
        slate
        faded
        sm
        @click="isAdding = true"
      />
      <p class="mb-0 text-label-small text-n-slate-11 break-words">
        {{ t('CRM_AI.KEYS.ADD_ANOTHER_HELP') }}
      </p>
    </li>
  </ul>
</template>
