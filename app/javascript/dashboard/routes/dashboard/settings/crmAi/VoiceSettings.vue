<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import VoiceKeyCard from './VoiceKeyCard.vue';
import { providerName } from './helpers';

// Configurações da IA > Vozes das respostas em áudio: which voice services the
// agents can speak with, one card per service with its own key and its price.
// Each agent chooses the mode and the voice.
const props = defineProps({
  // voice of the CRM AI settings endpoint.
  voice: { type: Object, required: true },
  encryptionMissing: { type: Boolean, default: false },
});
const emit = defineEmits(['updated']);
const { t } = useI18n();

const providers = computed(() => props.voice.providers || []);
const ready = computed(() => providers.value.filter(item => item.ready));
</script>

<template>
  <section
    class="flex flex-col rounded-xl outline outline-1 -outline-offset-1 outline-n-weak min-w-0"
    data-testid="ai-voice"
  >
    <div class="flex flex-col gap-3 p-4 min-w-0">
      <div class="flex flex-col gap-1 min-w-0">
        <h3 class="text-heading-3 text-n-slate-12 mb-0 break-words">
          {{ t('CRM_AI.VOICE.TITLE') }}
        </h3>
        <p class="text-label-small text-n-slate-11 mb-0 break-words">
          {{ t('CRM_AI.VOICE.DESCRIPTION') }}
        </p>
      </div>
      <p
        role="status"
        class="rounded-xl px-4 py-3 text-body-main mb-0 break-words"
        :class="
          ready.length
            ? 'bg-n-teal-3 text-n-teal-11'
            : 'bg-n-amber-3 text-n-amber-11'
        "
        data-testid="ai-voice-status"
      >
        {{
          ready.length
            ? t('CRM_AI.VOICE.STATUS_READY', {
                providers: ready.map(item => providerName(item.id)).join(', '),
              })
            : t('CRM_AI.VOICE.STATUS_NONE')
        }}
      </p>
    </div>
    <ul
      class="flex flex-col m-0 list-none border-t divide-y border-n-weak divide-n-weak"
      data-testid="ai-voice-keys"
    >
      <VoiceKeyCard
        v-for="provider in providers"
        :key="provider.id"
        :provider="provider"
        :encryption-missing="encryptionMissing"
        @updated="data => emit('updated', data)"
      />
    </ul>
  </section>
</template>
