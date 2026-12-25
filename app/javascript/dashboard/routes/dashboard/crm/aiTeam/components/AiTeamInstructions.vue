<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';

// Instruções personalizadas of a fixed agent, inside the agent's dialog: a
// text added to the agent's rules, never in their place (the API puts it after
// the limits, the Lista de bloqueio and the human approval). Nothing is saved
// here: the dialog's Salvar sends it, and each saved version goes to the
// Registro de atividades. "Voltar ao padrão" empties the text.
const props = defineProps({
  kind: { type: String, required: true },
  max: { type: Number, default: 2000 },
  disabled: { type: Boolean, default: false },
  // The title of the field ('' for "Instruções personalizadas").
  label: { type: String, default: '' },
});
const text = defineModel({ type: String, default: '' });

const { t } = useI18n();

// Counted as the API counts it: without the spaces around, by character.
const count = computed(() => Array.from(text.value.trim()).length);
const tooLong = computed(() => count.value > props.max);
const fieldId = computed(() => `ai-team-instructions-${props.kind}`);
</script>

<template>
  <div
    class="flex flex-col min-w-0 gap-1.5"
    :data-testid="`ai-team-instructions-${kind}`"
  >
    <label :for="fieldId" class="text-sm font-medium text-n-slate-12">
      {{ label || t('CRM_AI_TEAM.SETTINGS.INSTRUCTIONS') }}
    </label>
    <p class="m-0 text-xs break-words text-n-slate-11">
      {{ t('CRM_AI_TEAM.SETTINGS.INSTRUCTIONS_HELP') }}
    </p>
    <textarea
      :id="fieldId"
      v-model="text"
      rows="5"
      class="!mb-0 text-sm"
      :disabled="disabled"
      :placeholder="t('CRM_AI_TEAM.SETTINGS.INSTRUCTIONS_PLACEHOLDER')"
      :aria-invalid="tooLong"
    />
    <div class="flex flex-wrap items-center justify-between gap-2">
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
      <Button
        v-if="!disabled && text"
        size="sm"
        type="button"
        variant="faded"
        color="slate"
        data-testid="ai-team-instructions-reset"
        :label="t('CRM_AI_TEAM.SETTINGS.INSTRUCTIONS_RESET')"
        @click="text = ''"
      />
    </div>
  </div>
</template>
