<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import Button from 'dashboard/components-next/button/Button.vue';
import { apiError } from '../helpers';

// Instruções personalizadas of a fixed agent (administrators): a text added to
// the agent's rules, never in their place (the API puts it after the limits,
// the Lista de bloqueio and the human approval). Each saved version goes to
// the Registro de atividades; "Voltar ao padrão" saves an empty text.
const props = defineProps({
  agent: { type: Object, required: true },
  disabled: { type: Boolean, default: false },
});
const emit = defineEmits(['saved']);

const { t } = useI18n();

const saved = computed(() => props.agent.custom_instructions || '');
const max = computed(() => props.agent.max_instructions || 2000);
const text = ref(saved.value);
watch(saved, value => {
  text.value = value;
});

const saving = ref('');
// Counted as the API counts it: without the spaces around, by character.
const count = computed(() => Array.from(text.value.trim()).length);
const tooLong = computed(() => count.value > max.value);
const isDirty = computed(() => text.value.trim() !== saved.value);
const fieldId = computed(() => `ai-team-instructions-${props.agent.kind}`);

const save = async (value, action) => {
  saving.value = action;
  try {
    const { data } = await AiTeamAgentsAPI.update(props.agent.kind, {
      custom_instructions: value,
    });
    text.value = data.custom_instructions || '';
    emit('saved', data);
    useAlert(t('CRM_AI_TEAM.SETTINGS.SAVED'));
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR')));
  } finally {
    saving.value = '';
  }
};
</script>

<template>
  <div
    class="flex flex-col min-w-0 gap-1.5"
    :data-testid="`ai-team-instructions-${agent.kind}`"
  >
    <label :for="fieldId" class="text-xs font-medium text-n-slate-12">
      {{ t('CRM_AI_TEAM.SETTINGS.INSTRUCTIONS') }}
    </label>
    <p class="m-0 text-xs break-words text-n-slate-11">
      {{ t('CRM_AI_TEAM.SETTINGS.INSTRUCTIONS_HELP') }}
    </p>
    <textarea
      :id="fieldId"
      v-model="text"
      rows="4"
      class="!mb-0 text-sm"
      :disabled="disabled || Boolean(saving)"
      :placeholder="t('CRM_AI_TEAM.SETTINGS.INSTRUCTIONS_PLACEHOLDER')"
      :aria-invalid="tooLong"
    />
    <p
      class="m-0 text-xs break-words"
      :class="tooLong ? 'text-n-ruby-11' : 'text-n-slate-11'"
      data-testid="ai-team-instructions-count"
    >
      {{
        tooLong
          ? t('CRM_AI_TEAM.SETTINGS.INSTRUCTIONS_TOO_LONG', { max })
          : t('CRM_AI_TEAM.SETTINGS.INSTRUCTIONS_COUNT', { count, max })
      }}
    </p>
    <div v-if="!disabled && (isDirty || saved)" class="flex flex-wrap gap-2">
      <Button
        v-if="isDirty"
        size="sm"
        type="button"
        data-testid="ai-team-instructions-save"
        :label="t('CRM_AI_TEAM.SETTINGS.INSTRUCTIONS_SAVE')"
        :disabled="tooLong || Boolean(saving)"
        :is-loading="saving === 'save'"
        @click="save(text, 'save')"
      />
      <Button
        v-if="saved"
        size="sm"
        type="button"
        variant="faded"
        color="slate"
        data-testid="ai-team-instructions-reset"
        :label="t('CRM_AI_TEAM.SETTINGS.INSTRUCTIONS_RESET')"
        :disabled="Boolean(saving)"
        :is-loading="saving === 'reset'"
        @click="save('', 'reset')"
      />
    </div>
  </div>
</template>
