<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useEmitter } from 'dashboard/composables/emitter';
import { useAccountModules } from 'dashboard/composables/useAccountModules';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmConversationAnalysesAPI from 'dashboard/api/crmConversationAnalyses';
import Button from 'dashboard/components-next/button/Button.vue';
import AiAnalysisSummary from 'dashboard/routes/dashboard/crm/attendance/AiAnalysisSummary.vue';
import {
  errorText,
  requestErrorText,
} from 'dashboard/routes/dashboard/crm/attendance/pendingAnalysis';

// Under the conversation header: what the last AI analysis says is left to do
// in this conversation (Atendimento > Pendências). Closed it shows the
// situation and the reason; open, the next step and the date, and
// "Analisar de novo" for administrators. Nothing shows before a first analysis:
// administrators start it from the "…" menu of the header. The AI only reads
// the conversation: it never answers the customer or changes it.
const props = defineProps({
  conversationId: { type: [Number, String], required: true },
});

const { t } = useI18n();
const { isModuleOn } = useAccountModules();

const analysis = ref(null);
const canAnalyze = ref(false);
const isOpen = ref(false);
const isAnalyzing = ref(false);

const isOn = computed(() => isModuleOn(FEATURE_FLAGS.AI_AGENTS));

let lastRequest = 0;
const load = async () => {
  lastRequest += 1;
  const request = lastRequest;
  analysis.value = null;
  canAnalyze.value = false;
  isOpen.value = false;
  if (!isOn.value || !props.conversationId) return;
  try {
    const { data } = await CrmConversationAnalysesAPI.show(
      props.conversationId
    );
    if (request !== lastRequest) return;
    analysis.value = data.analysis || null;
    canAnalyze.value = Boolean(data.can_analyze);
  } catch (error) {
    // No access or the module is off: nothing to show.
  }
};

watch(() => props.conversationId, load, { immediate: true });

const analyze = async () => {
  if (isAnalyzing.value) return;
  const id = props.conversationId;
  isAnalyzing.value = true;
  try {
    const { data } = await CrmConversationAnalysesAPI.analyze(id);
    if (id !== props.conversationId) return;
    analysis.value = data.analysis || null;
    canAnalyze.value = Boolean(data.can_analyze);
    isOpen.value = true;
    const failure = data.analysis?.error_code;
    useAlert(failure ? errorText(t, failure) : t('CRM_PENDING_ANALYSIS.DONE'));
  } catch (error) {
    useAlert(requestErrorText(t, error));
  } finally {
    isAnalyzing.value = false;
  }
};

useEmitter(BUS_EVENTS.CRM_PENDING_ANALYSIS_REQUESTED, id => {
  if (String(id) === String(props.conversationId)) analyze();
});
</script>

<template>
  <div
    v-if="isOn && (analysis || isAnalyzing)"
    data-testid="conversation-ai-analysis"
    class="flex flex-col min-w-0 gap-2 px-4 py-2 border-b border-n-weak bg-n-alpha-1"
  >
    <p
      v-if="isAnalyzing && !analysis"
      class="flex items-center gap-2 mb-0 text-sm text-n-slate-11"
      role="status"
    >
      <span
        aria-hidden="true"
        class="i-lucide-loader-circle size-4 animate-spin motion-reduce:animate-none"
      />
      {{ t('CRM_PENDING_ANALYSIS.ANALYZING') }}
    </p>
    <div v-else class="flex items-start min-w-0 gap-2">
      <AiAnalysisSummary
        :analysis="analysis"
        :compact="!isOpen"
        class="flex-1 min-w-0"
      />
      <Button
        data-testid="conversation-ai-analysis-toggle"
        :icon="isOpen ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
        variant="ghost"
        color="slate"
        size="sm"
        type="button"
        class="shrink-0"
        :aria-expanded="isOpen ? 'true' : 'false'"
        :aria-label="
          isOpen
            ? t('CRM_PENDING_ANALYSIS.SHOW_LESS')
            : t('CRM_PENDING_ANALYSIS.SHOW_MORE')
        "
        :title="
          isOpen
            ? t('CRM_PENDING_ANALYSIS.SHOW_LESS')
            : t('CRM_PENDING_ANALYSIS.SHOW_MORE')
        "
        @click="isOpen = !isOpen"
      />
    </div>
    <div
      v-if="analysis && isOpen && canAnalyze"
      class="flex flex-wrap items-center min-w-0 gap-2"
    >
      <Button
        data-testid="conversation-ai-analysis-again"
        :label="t('CRM_PENDING_ANALYSIS.ANALYZE_AGAIN')"
        icon="i-lucide-refresh-cw"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        :is-loading="isAnalyzing"
        @click="analyze"
      />
      <span class="min-w-0 text-xs break-words text-n-slate-11">
        {{ t('CRM_PENDING_ANALYSIS.NEVER_SENDS') }}
      </span>
    </div>
  </div>
</template>
