<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Select from 'dashboard/components-next/select/Select.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import { useFunnelFormat } from '../composables/useFunnelFormat';
import {
  AI_DESCRIPTION_MAX,
  NO_VALUE,
  STAGE_MEANINGS,
} from '../helpers/constants';

// "Significado" and "Descrição para a IA" of a stage. The select starts on
// "Selecione…"; "Sem significado" clears a saved meaning.
defineProps({
  disabled: { type: Boolean, default: false },
});

const meaning = defineModel('meaning', { type: String, default: '' });
const aiDescription = defineModel('aiDescription', {
  type: String,
  default: '',
});

const { t } = useI18n();
const { meaningLabel } = useFunnelFormat();

const meaningOptions = computed(() => [
  { value: NO_VALUE, label: t('CRM_FUNNELS.SETTINGS.STAGES.MEANING_NONE') },
  ...STAGE_MEANINGS.map(value => ({ value, label: meaningLabel(value) })),
]);
</script>

<template>
  <div class="flex flex-col gap-5">
    <label class="flex flex-col gap-1">
      <span class="text-sm font-medium text-n-slate-12">
        {{ t('CRM_FUNNELS.SETTINGS.STAGES.MEANING_LABEL') }}
      </span>
      <Select
        v-model="meaning"
        class="!w-full [&>select]:w-full"
        :options="meaningOptions"
        :placeholder="t('CRM_FUNNELS.SELECT_PLACEHOLDER')"
        :disabled="disabled"
      />
      <span class="text-sm text-n-slate-11">
        {{ t('CRM_FUNNELS.SETTINGS.STAGES.MEANING_HINT') }}
      </span>
    </label>

    <div class="flex flex-col gap-1">
      <TextArea
        id="crm-stage-ai-description"
        v-model="aiDescription"
        :label="t('CRM_FUNNELS.SETTINGS.STAGES.AI_DESCRIPTION_LABEL')"
        :placeholder="
          t('CRM_FUNNELS.SETTINGS.STAGES.AI_DESCRIPTION_PLACEHOLDER')
        "
        :max-length="AI_DESCRIPTION_MAX"
        :disabled="disabled"
        show-character-count
        auto-height
        min-height="5rem"
      />
      <span class="text-sm text-n-slate-11">
        {{ t('CRM_FUNNELS.SETTINGS.STAGES.AI_DESCRIPTION_HINT') }}
      </span>
    </div>
  </div>
</template>
