<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAPI from 'dashboard/api/crmAi';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { providerName } from './helpers';

// Configurações da IA > Agentes de IA: whether the AI keeps a memory of each
// contact, and which AI of the list does it (the server picks the cheapest).
// Saved at once: there is nothing else to fill in.
const props = defineProps({
  settings: { type: Object, required: true },
});
const emit = defineEmits(['updated']);
const { t } = useI18n();

const isOn = ref(true);
const isSaving = ref(false);
const errorMessage = ref('');

watch(
  () => props.settings.contact_memory_enabled,
  enabled => {
    isOn.value = enabled !== false;
  },
  { immediate: true }
);

const aiInUse = computed(() => props.settings.contact_memory_ai);

const toggle = async () => {
  if (isSaving.value) return;
  isSaving.value = true;
  errorMessage.value = '';
  try {
    const { data } = await CrmAiAPI.updateSettings({
      contact_memory_enabled: isOn.value,
    });
    useAlert(t('CRM_AI.CONTACT_MEMORY.SAVED'));
    emit('updated', data);
  } catch (error) {
    isOn.value = !isOn.value;
    errorMessage.value =
      error?.response?.data?.message || t('CRM_AI.SAVE_ERROR');
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <section
    class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4 min-w-0"
    data-testid="ai-contact-memory"
  >
    <div class="flex flex-col gap-1 min-w-0">
      <h3 class="text-heading-3 text-n-slate-12 mb-0 break-words">
        {{ t('CRM_AI.CONTACT_MEMORY.TITLE') }}
      </h3>
      <p class="text-label-small text-n-slate-11 mb-0 break-words">
        {{ t('CRM_AI.CONTACT_MEMORY.DESCRIPTION') }}
      </p>
    </div>
    <label class="flex items-start gap-3 min-w-0 cursor-pointer">
      <Switch
        v-model="isOn"
        class="mt-1"
        :disabled="isSaving"
        :aria-label="t('CRM_AI.CONTACT_MEMORY.ENABLED')"
        data-testid="ai-contact-memory-enabled"
        @change="toggle"
      />
      <span class="flex flex-col gap-0.5 min-w-0">
        <span class="text-body-main text-n-slate-12 break-words">
          {{ t('CRM_AI.CONTACT_MEMORY.ENABLED') }}
        </span>
        <span class="text-label-small text-n-slate-11 break-words">
          {{ t('CRM_AI.CONTACT_MEMORY.ENABLED_HELP') }}
        </span>
      </span>
    </label>
    <p
      class="text-label-small text-n-slate-11 mb-0 break-words"
      data-testid="ai-contact-memory-status"
    >
      <template v-if="!isOn">
        {{ t('CRM_AI.CONTACT_MEMORY.OFF_HELP') }}
      </template>
      <template v-else-if="aiInUse">
        {{
          t('CRM_AI.CONTACT_MEMORY.AI_IN_USE', {
            provider: providerName(aiInUse.provider),
            model: aiInUse.model,
          })
        }}
      </template>
      <template v-else>{{ t('CRM_AI.CONTACT_MEMORY.NO_AI') }}</template>
    </p>
    <p
      v-if="errorMessage"
      role="alert"
      class="rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main mb-0 break-words"
    >
      {{ errorMessage }}
    </p>
  </section>
</template>
