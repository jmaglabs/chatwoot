<script setup>
import { useI18n } from 'vue-i18n';

// "O que a IA não conseguiu responder": the customer's doubt in one short line
// (pending_question of the handoff or case; the API falls back to the first
// sentence of the summary). Shown in Atendimento and in "Devolver para a IA com
// orientação". Read in full: it wraps, it is never cut by the layout.
defineProps({
  question: { type: String, required: true },
});

const { t } = useI18n();
</script>

<template>
  <div data-testid="pending-question" class="flex items-start min-w-0 gap-2">
    <span
      aria-hidden="true"
      class="i-lucide-circle-help size-3.5 mt-0.5 shrink-0 text-n-amber-11"
    />
    <p class="flex flex-col min-w-0 gap-0.5 mb-0">
      <span class="text-xs font-medium break-words text-n-amber-11">
        {{ t('CRM_AI_AGENTS.PENDING_QUESTION.TITLE') }}
      </span>
      <span
        data-testid="pending-question-text"
        class="text-sm font-medium break-words text-n-slate-12"
      >
        {{ question }}
      </span>
    </p>
  </div>
</template>
