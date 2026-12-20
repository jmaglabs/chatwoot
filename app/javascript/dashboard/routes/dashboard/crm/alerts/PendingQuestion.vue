<script setup>
import { useI18n } from 'vue-i18n';

// "O que a IA não conseguiu responder": the customer's doubt in one short line
// (pending_question of the handoff or case; the API falls back to the first
// sentence of the summary). Shown in the Central de alertas, in the notice of a
// quiet conversation and in "Devolver à IA com orientação". Read in full: it
// wraps, it is never cut by the layout.
defineProps({
  question: { type: String, required: true },
  // In a card or a notice: smaller, no box of its own.
  compact: { type: Boolean, default: false },
});

const { t } = useI18n();
</script>

<template>
  <div
    data-testid="pending-question"
    class="flex items-start min-w-0 gap-2"
    :class="
      compact
        ? ''
        : 'px-3 py-2 rounded-lg outline outline-1 -outline-offset-1 outline-n-amber-6 bg-n-amber-2'
    "
  >
    <span
      aria-hidden="true"
      class="i-lucide-circle-help shrink-0 text-n-amber-11"
      :class="compact ? 'size-3.5 mt-0.5' : 'size-4 mt-0.5'"
    />
    <p class="flex flex-col min-w-0 gap-0.5 mb-0">
      <span
        class="font-medium break-words text-n-amber-11"
        :class="compact ? 'text-xs' : 'text-xs uppercase tracking-wide'"
      >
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
