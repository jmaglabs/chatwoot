<script setup>
import { computed, ref, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import SupportCasesAPI from 'dashboard/api/supportCases';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import { apiErrorMessage } from '../aiAgents/helpers';
import PendingQuestion from './PendingQuestion.vue';

// "Devolver à IA com orientação": the person tells the AI what to know or do,
// and the AI goes on with the customer right away. The customer never sees the
// text; a private note keeps it in the conversation with who wrote it.
// - handoff: the alert is given back to the AI, which answers following it;
// - case: the text is the answer of the case (done), which the AI passes on.
// "Guardar também na Base de conhecimento" sends it for an administrator to
// approve. Used by Atendimento and by the conversation notice.
// The text is required here (MIN characters at least). Giving back without one is
// GiveBackDirectDialog, only when the AI has no doubt.
// On top, "O que a IA não conseguiu responder" (question) and, on request, the
// full summary of the alert or the details of the case (summary).
const emit = defineEmits(['done', 'failed']);

const MAX = 2000;
const MIN = 5;
const { t } = useI18n();
const dialog = useTemplateRef('dialog');
const target = ref(null);
const text = ref('');
const saveToKnowledge = ref(false);
const isSaving = ref(false);
const token = ref('');
const showSummary = ref(false);

const isCase = computed(() => target.value?.kind === 'case');
const length = computed(() => text.value.trim().length);
const question = computed(() => target.value?.question?.trim() || '');
const summary = computed(() => {
  const full = target.value?.summary?.trim() || '';
  return full === question.value ? '' : full;
});
const canSubmit = computed(() => length.value >= MIN && length.value <= MAX);

// kind: 'handoff' or 'case'; id; conversationId: the number shown to people;
// question: the short line; summary: the summary of the alert or case details.
const open = chosen => {
  target.value = chosen;
  text.value = '';
  showSummary.value = false;
  saveToKnowledge.value = false;
  token.value = `${Date.now()}-${Math.random().toString(36).slice(2)}`;
  dialog.value.open();
};

const request = () => {
  const params = {
    save_to_knowledge: saveToKnowledge.value,
  };
  if (isCase.value) {
    return SupportCasesAPI.reply(target.value.id, {
      ...params,
      outcome: 'done',
      content: text.value.trim(),
      request_token: token.value,
      guidance: true,
    });
  }
  return CrmAiAgentsAPI.resolveHandoff(target.value.id, {
    ...params,
    guidance: text.value.trim(),
  });
};

const doneMessage = data => {
  if (isCase.value) return t('CRM_AI_AGENTS.GUIDANCE.DONE_CASE');
  return data?.payload?.ai_active === false
    ? t('CRM_AI_AGENTS.GUIDANCE.DONE_NO_AI')
    : t('CRM_AI_AGENTS.GUIDANCE.DONE');
};

const knowledgeMessage = data => {
  const knowledge = (data?.payload || data)?.guidance?.knowledge;
  if (knowledge === 'suggested') return t('CRM_AI_AGENTS.GUIDANCE.SUGGESTED');
  if (knowledge === 'queue_full') return t('CRM_AI_AGENTS.GUIDANCE.QUEUE_FULL');
  return '';
};

const submit = async () => {
  if (!canSubmit.value || isSaving.value) return;
  isSaving.value = true;
  const chosen = target.value;
  try {
    const { data } = await request();
    useAlert([doneMessage(data), knowledgeMessage(data)].join(' ').trim());
    dialog.value.close();
    emit('done', chosen);
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_AI_AGENTS.GUIDANCE.ERROR')));
    emit('failed', chosen);
  } finally {
    isSaving.value = false;
  }
};

const cancel = () => {
  if (!isSaving.value) dialog.value.close();
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    width="xl"
    overflow-y-auto
    :title="t('CRM_AI_AGENTS.GUIDANCE.TITLE')"
    :confirm-button-label="t('CRM_AI_AGENTS.GUIDANCE.SUBMIT')"
    :cancel-button-label="t('CRM_AI_AGENTS.GUIDANCE.CANCEL')"
    :disable-confirm-button="!canSubmit"
    :disable-close="isSaving"
    :is-loading="isSaving"
    @confirm="submit"
  >
    <template #description>
      <p
        data-testid="guidance-description"
        class="mb-0 text-sm break-words text-n-slate-11"
      >
        {{
          isCase
            ? t('CRM_AI_AGENTS.GUIDANCE.DESCRIPTION_CASE', {
                id: target?.conversationId,
              })
            : t('CRM_AI_AGENTS.GUIDANCE.DESCRIPTION', {
                id: target?.conversationId,
              })
        }}
      </p>
    </template>
    <div class="flex flex-col min-w-0 gap-4">
      <div
        v-if="question || summary"
        data-testid="guidance-question"
        class="flex flex-col items-start min-w-0 gap-2"
      >
        <PendingQuestion v-if="question" :question="question" class="w-full" />
        <Button
          v-if="summary"
          data-testid="guidance-summary-toggle"
          variant="link"
          color="blue"
          size="sm"
          type="button"
          class="!h-auto !p-0 max-w-full text-start !whitespace-normal"
          :aria-expanded="showSummary ? 'true' : 'false'"
          aria-controls="guidance-summary"
          @click="showSummary = !showSummary"
        >
          <span class="break-words">
            {{
              showSummary
                ? t('CRM_AI_AGENTS.PENDING_QUESTION.HIDE_SUMMARY')
                : t('CRM_AI_AGENTS.PENDING_QUESTION.SHOW_SUMMARY')
            }}
          </span>
        </Button>
        <div
          v-if="summary && showSummary"
          id="guidance-summary"
          data-testid="guidance-summary"
          class="w-full max-h-48 overflow-y-auto ps-3 border-s-2 border-n-weak"
          :aria-label="t('CRM_AI_AGENTS.PENDING_QUESTION.SUMMARY')"
          role="region"
        >
          <p
            class="mb-0 text-sm break-words whitespace-pre-line text-n-slate-11"
          >
            {{ summary }}
          </p>
        </div>
      </div>
      <div class="flex flex-col min-w-0 gap-1">
        <TextArea
          v-model="text"
          data-testid="guidance-text"
          :label="t('CRM_AI_AGENTS.GUIDANCE.LABEL')"
          :placeholder="t('CRM_AI_AGENTS.GUIDANCE.PLACEHOLDER')"
          :max-length="MAX"
          show-character-count
          auto-height
          min-height="7rem"
          max-height="16rem"
          autofocus
          :disabled="isSaving"
        />
        <p
          v-if="length > 0 && length < MIN"
          data-testid="guidance-min-hint"
          class="mb-0 text-xs font-medium break-words text-n-amber-11"
        >
          {{ t('CRM_AI_AGENTS.GUIDANCE.MIN_HINT', { min: MIN }) }}
        </p>
        <p
          data-testid="guidance-hint"
          class="mb-0 text-xs break-words text-n-slate-11"
        >
          {{
            isCase
              ? t('CRM_AI_AGENTS.GUIDANCE.HINT_CASE')
              : t('CRM_AI_AGENTS.GUIDANCE.HINT')
          }}
        </p>
      </div>
      <label
        class="flex items-start gap-3 mb-0 cursor-pointer"
        data-testid="guidance-save-knowledge"
      >
        <input
          v-model="saveToKnowledge"
          type="checkbox"
          class="mt-0.5 mb-0 shrink-0"
          :disabled="isSaving"
        />
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="text-sm font-medium break-words text-n-slate-12">
            {{ t('CRM_AI_AGENTS.GUIDANCE.SAVE_KNOWLEDGE') }}
          </span>
          <span class="text-xs break-words text-n-slate-11">
            {{ t('CRM_AI_AGENTS.GUIDANCE.SAVE_KNOWLEDGE_HINT') }}
          </span>
        </span>
      </label>
    </div>
    <!-- Stacked on phones, so "Devolver e continuar" is read in full. -->
    <template #footer>
      <div
        class="flex flex-col-reverse w-full gap-3 sm:flex-row"
        data-testid="guidance-footer"
      >
        <Button
          variant="faded"
          color="slate"
          :label="t('CRM_AI_AGENTS.GUIDANCE.CANCEL')"
          class="w-full sm:flex-1"
          type="button"
          :disabled="isSaving"
          @click="cancel"
        />
        <Button
          data-testid="guidance-submit"
          color="blue"
          :label="t('CRM_AI_AGENTS.GUIDANCE.SUBMIT')"
          class="w-full sm:flex-1"
          :is-loading="isSaving"
          :disabled="!canSubmit || isSaving"
          type="submit"
        />
      </div>
    </template>
  </Dialog>
</template>
