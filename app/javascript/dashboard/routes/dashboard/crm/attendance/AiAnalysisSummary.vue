<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { errorText, situationClass, situationLabel } from './pendingAnalysis';

// What the AI said is left to do in a conversation: the situation, why (one
// line), the next step and when it read it. "Mudou depois da análise" when a
// message came after it. The AI only reads: it never answers the customer.
const props = defineProps({
  analysis: { type: Object, required: true },
  // compact: the chip and the reason only (the Atendimento card).
  compact: { type: Boolean, default: false },
});

const { t, locale } = useI18n();

const date = computed(() => {
  const value = props.analysis.analyzed_at;
  if (!value) return '';
  return new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
    dateStyle: 'short',
    timeStyle: 'short',
  }).format(new Date(value));
});

const hasResult = computed(() => Boolean(props.analysis.situation));
const failure = computed(() => errorText(t, props.analysis.error_code));
</script>

<template>
  <div
    data-testid="ai-analysis"
    :data-situation="analysis.situation || ''"
    class="flex flex-col min-w-0 gap-1 text-sm"
  >
    <div class="flex flex-wrap items-center min-w-0 gap-x-2 gap-y-1">
      <span
        class="inline-flex items-center gap-1 text-xs font-medium text-n-slate-11 shrink-0"
      >
        <span aria-hidden="true" class="i-lucide-sparkles size-3.5" />
        {{ t('CRM_PENDING_ANALYSIS.TITLE') }}
      </span>
      <span
        v-if="hasResult"
        data-testid="ai-analysis-situation"
        class="px-1.5 py-0.5 text-xs rounded-md"
        :class="situationClass(analysis.situation)"
      >
        {{ situationLabel(t, analysis.situation) }}
      </span>
      <span
        v-if="hasResult && analysis.changed_since"
        data-testid="ai-analysis-changed"
        class="px-1.5 py-0.5 text-xs rounded-md bg-n-blue-3 text-n-blue-11"
      >
        {{ t('CRM_PENDING_ANALYSIS.CHANGED') }}
      </span>
      <span
        v-if="analysis.queued"
        data-testid="ai-analysis-queued"
        class="px-1.5 py-0.5 text-xs rounded-md bg-n-slate-3 text-n-slate-11"
      >
        {{ t('CRM_PENDING_ANALYSIS.QUEUED') }}
      </span>
    </div>
    <p
      v-if="hasResult && analysis.reason"
      data-testid="ai-analysis-reason"
      class="mb-0 break-words text-n-slate-12"
    >
      {{ analysis.reason }}
    </p>
    <p
      v-if="hasResult && analysis.next_step && !compact"
      data-testid="ai-analysis-next-step"
      class="mb-0 break-words text-n-slate-12"
    >
      <span class="text-n-slate-11">
        {{ t('CRM_PENDING_ANALYSIS.NEXT_STEP') }}
      </span>
      {{ analysis.next_step }}
    </p>
    <p
      v-if="failure"
      data-testid="ai-analysis-failed"
      class="mb-0 text-xs break-words text-n-ruby-11"
    >
      {{ t('CRM_PENDING_ANALYSIS.FAILED', { reason: failure }) }}
    </p>
    <p
      v-if="date && !compact"
      data-testid="ai-analysis-date"
      class="mb-0 text-xs text-n-slate-11"
    >
      {{ t('CRM_PENDING_ANALYSIS.ANALYZED_AT', { date }) }}
    </p>
  </div>
</template>
