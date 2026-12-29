<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmConversationAnalysesAPI from 'dashboard/api/crmConversationAnalyses';
import Button from 'dashboard/components-next/button/Button.vue';
import AiAnalysisSummary from 'dashboard/routes/dashboard/crm/attendance/AiAnalysisSummary.vue';
import {
  analysisRequest,
  readConversation,
  readingOf,
  takeAnalysisRequest,
} from 'dashboard/routes/dashboard/crm/attendance/analysisRequest';
import {
  errorText,
  requestErrorText,
} from 'dashboard/routes/dashboard/crm/attendance/pendingAnalysis';

// In "Avaliações" of the contact panel: what the last AI analysis says is left
// to do in this conversation (Atendimento > Pendências). Administrators run it
// here or from the "…" menu of the header; the others see nothing before a
// first analysis. The AI only reads the conversation: it never answers the
// customer or changes it.
const props = defineProps({
  conversationId: { type: [Number, String], required: true },
});

const { t } = useI18n();

const analysis = ref(null);
const canAnalyze = ref(false);
const isAnalyzing = computed(() => Boolean(readingOf(props.conversationId)));

let lastRequest = 0;
const showResult = (id, data) => {
  if (id !== props.conversationId) return;
  // A load still on its way must not bring the old result back.
  lastRequest += 1;
  analysis.value = data.analysis || null;
  canAnalyze.value = Boolean(data.can_analyze);
};

// A reading asked for before this section opened. Who asked says how it ended.
const followReading = async id => {
  try {
    const { data } = await readingOf(id);
    showResult(id, data);
  } catch (error) {
    // The result before stays.
  }
};

const load = async () => {
  lastRequest += 1;
  const request = lastRequest;
  if (isAnalyzing.value) followReading(props.conversationId);
  analysis.value = null;
  canAnalyze.value = false;
  try {
    const { data } = await CrmConversationAnalysesAPI.show(
      props.conversationId
    );
    if (request !== lastRequest) return;
    analysis.value = data.analysis || null;
    canAnalyze.value = Boolean(data.can_analyze);
  } catch (error) {
    // No access: nothing to show.
  }
};

const analyze = async () => {
  if (isAnalyzing.value) return;
  const id = props.conversationId;
  try {
    const { data } = await readConversation(id);
    if (id !== props.conversationId) return;
    showResult(id, data);
    const failure = data.analysis?.error_code;
    useAlert(failure ? errorText(t, failure) : t('CRM_PENDING_ANALYSIS.DONE'));
  } catch (error) {
    useAlert(requestErrorText(t, error));
  }
};

watch(() => props.conversationId, load, { immediate: true });
watch(
  analysisRequest,
  () => takeAnalysisRequest(props.conversationId) && analyze(),
  { immediate: true }
);
</script>

<template>
  <div
    v-if="analysis || isAnalyzing || canAnalyze"
    data-testid="conversation-ai-analysis"
    class="flex flex-col items-start min-w-0 gap-2"
  >
    <AiAnalysisSummary v-if="analysis" :analysis="analysis" class="w-full" />
    <p
      v-if="isAnalyzing"
      class="flex items-center gap-2 mb-0 text-sm text-n-slate-11"
      role="status"
    >
      <span
        aria-hidden="true"
        class="i-lucide-loader-circle size-4 animate-spin motion-reduce:animate-none"
      />
      {{ t('CRM_PENDING_ANALYSIS.ANALYZING') }}
    </p>
    <template v-else-if="canAnalyze">
      <Button
        data-testid="conversation-ai-analysis-run"
        :label="
          analysis
            ? t('CRM_PENDING_ANALYSIS.ANALYZE_AGAIN')
            : t('CRM_PENDING_ANALYSIS.ANALYZE')
        "
        :icon="analysis ? 'i-lucide-refresh-cw' : 'i-lucide-sparkles'"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        @click="analyze"
      />
      <span class="min-w-0 text-xs break-words text-n-slate-11">
        {{ t('CRM_PENDING_ANALYSIS.NEVER_SENDS') }}
      </span>
    </template>
  </div>
</template>
