<script setup>
import { ref, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { apiErrorMessage } from '../aiAgents/helpers';

// "Devolver para a IA", without a text: only for an alert where the AI has no doubt
// (needs_guidance false; the server refuses the others). Nothing is sent to the
// customer: the AI answers the next message. When the last message of the
// customer still has no answer, this asks first, so nobody is left waiting
// without someone knowing. Used by Atendimento and by the conversation notice.
const emit = defineEmits(['done', 'failed', 'guide']);

const LONG_ALERT = { duration: 8000 };
const { t } = useI18n();
const dialog = useTemplateRef('dialog');
const target = ref(null);
const isSaving = ref(false);

const doneMessage = (data, warned) => {
  const { ai_active: aiActive, customer_waiting: isWaiting } =
    data?.payload || {};
  if (aiActive === false) return t('CRM_AI_AGENTS.GIVE_BACK.DONE_NO_AI');
  return isWaiting && !warned
    ? t('CRM_AI_AGENTS.GIVE_BACK.DONE_WAITING')
    : t('CRM_AI_AGENTS.GIVE_BACK.DONE');
};

const resolve = async ({ warned = false } = {}) => {
  isSaving.value = true;
  const chosen = target.value;
  try {
    const { data } = await CrmAiAgentsAPI.resolveHandoff(chosen.id);
    useAlert(doneMessage(data, warned), LONG_ALERT);
    emit('done', chosen);
  } catch (error) {
    // A doubt that came meanwhile, or someone gave it back first: the text of the server says which.
    useAlert(
      apiErrorMessage(error, t('CRM_AI_AGENTS.GUIDANCE.ERROR')),
      LONG_ALERT
    );
    emit('failed', chosen);
  } finally {
    isSaving.value = false;
  }
};

// The alert as it is now: the person may have answered since the screen loaded.
const current = async () => {
  try {
    const { data } = await CrmAiAgentsAPI.getHandoffs({
      conversation_id: target.value.conversationId,
    });
    return (data.payload || []).find(item => item.id === target.value.id);
  } catch (error) {
    return null;
  }
};

// chosen: the same target of GiveBackGuidanceDialog (id, conversationId...).
// Resolves when it is given back, refused or waiting for the choice here.
const give = async chosen => {
  if (isSaving.value) return;
  target.value = chosen;
  isSaving.value = true;
  const alert = await current();
  isSaving.value = false;
  if (alert?.customer_waiting && !alert.needs_guidance) {
    dialog.value.open();
    return;
  }
  await resolve();
};

const giveAnyway = async () => {
  if (isSaving.value) return;
  await resolve({ warned: true });
  dialog.value.close();
};

const guide = () => {
  dialog.value.close();
  emit('guide', target.value);
};

const cancel = () => {
  if (!isSaving.value) dialog.value.close();
};

defineExpose({ give });
</script>

<template>
  <Dialog
    ref="dialog"
    width="xl"
    overflow-y-auto
    :title="t('CRM_AI_AGENTS.GIVE_BACK.WAITING_TITLE')"
    :description="
      t('CRM_AI_AGENTS.GIVE_BACK.WAITING_DESCRIPTION', {
        id: target?.conversationId,
      })
    "
    :disable-close="isSaving"
    @confirm="guide"
  >
    <template #footer>
      <div
        class="flex flex-col-reverse w-full gap-2 sm:flex-row sm:flex-wrap sm:justify-end"
        data-testid="give-back-footer"
      >
        <Button
          data-testid="give-back-cancel"
          variant="ghost"
          color="slate"
          :label="t('CRM_AI_AGENTS.GUIDANCE.CANCEL')"
          class="w-full sm:w-auto"
          type="button"
          :disabled="isSaving"
          @click="cancel"
        />
        <Button
          data-testid="give-back-anyway"
          variant="faded"
          color="slate"
          :label="t('CRM_AI_AGENTS.GIVE_BACK.ANYWAY')"
          class="w-full sm:w-auto"
          type="button"
          :is-loading="isSaving"
          :disabled="isSaving"
          @click="giveAnyway"
        />
        <Button
          data-testid="give-back-guide"
          color="blue"
          :label="t('CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT')"
          class="w-full sm:w-auto"
          type="submit"
          :disabled="isSaving"
        />
      </div>
    </template>
  </Dialog>
</template>
