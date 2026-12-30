<script setup>
import { computed, ref, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import AttendancePoints from 'dashboard/components/attendance/AttendancePoints.vue';
import { useAttendanceWindows } from 'dashboard/composables/useAttendanceWindows';
import PendingQuestion from './PendingQuestion.vue';

// "Assumir" while the conversation can still go back to the AI: says what giving
// it back is good for and asks before the person takes it (request of
// 29/12/2026). Giving it back is the main button. Opened by GiveBackFlow.
const emit = defineEmits(['take', 'giveBack']);

const { t } = useI18n();
const dialog = useTemplateRef('dialog');
const target = ref(null);
const { isRuleOn } = useAttendanceWindows();

// chosen: the target of the give back dialogs, with
//   needsGuidance: the AI waits for an answer of the team
//   untilResolved: once taken it does not go back to the AI ("Conversa nova nasce pendente")
//   takesCase: what the person takes is the case the AI opened
const open = chosen => {
  target.value = chosen;
  dialog.value.open();
};

const title = computed(() => {
  const id = target.value?.conversationId || '';
  return target.value?.takesCase
    ? t('CRM_AI_AGENTS.TAKE_OVER.TITLE_CASE', { id })
    : t('CRM_AI_AGENTS.TAKE_OVER.TITLE', { id });
});
const description = computed(() => {
  if (target.value?.takesCase) {
    return t('CRM_AI_AGENTS.TAKE_OVER.DESCRIPTION_CASE');
  }
  return target.value?.untilResolved
    ? t('CRM_AI_AGENTS.TAKE_OVER.DESCRIPTION_UNTIL_RESOLVED')
    : t('CRM_AI_AGENTS.TAKE_OVER.DESCRIPTION');
});
const benefits = computed(() =>
  target.value?.needsGuidance
    ? [
        t('CRM_AI_AGENTS.TAKE_OVER.BENEFIT_GUIDANCE'),
        t('CRM_AI_AGENTS.TAKE_OVER.BENEFIT_TIME'),
        t('CRM_AI_AGENTS.TAKE_OVER.BENEFIT_KNOWLEDGE'),
      ]
    : [
        t('CRM_AI_AGENTS.TAKE_OVER.BENEFIT_DIRECT'),
        t('CRM_AI_AGENTS.TAKE_OVER.BENEFIT_TIME'),
      ]
);

const take = () => {
  dialog.value.close();
  emit('take');
};
const giveBack = () => {
  dialog.value.close();
  emit('giveBack');
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    width="xl"
    overflow-y-auto
    :title="title"
    @confirm="giveBack"
  >
    <template #description>
      <p
        data-testid="take-over-description"
        class="mb-0 text-sm break-words text-n-slate-11"
      >
        {{ description }}
      </p>
    </template>
    <div class="flex flex-col min-w-0 gap-4">
      <PendingQuestion v-if="target?.question" :question="target.question" />
      <div class="flex flex-col min-w-0 gap-2 p-3 rounded-lg bg-n-alpha-2">
        <span class="text-sm font-medium break-words text-n-slate-12">
          {{ t('CRM_AI_AGENTS.TAKE_OVER.BENEFITS') }}
        </span>
        <ul class="flex flex-col gap-2 m-0 list-none">
          <li
            v-for="benefit in benefits"
            :key="benefit"
            data-testid="take-over-benefit"
            class="flex items-start min-w-0 gap-2 text-sm text-n-slate-11"
          >
            <span
              aria-hidden="true"
              class="i-lucide-check size-4 mt-0.5 shrink-0 text-n-teal-11"
            />
            <span class="min-w-0 break-words">{{ benefit }}</span>
          </li>
        </ul>
      </div>
      <AttendancePoints
        v-if="isRuleOn() && !target?.takesCase"
        :points="[t('CONVERSATION_ATTENDANCE.TAKE.STAYS')]"
      />
    </div>
    <template #footer>
      <div
        class="flex flex-col-reverse w-full gap-2 sm:flex-row sm:flex-wrap sm:justify-end"
        data-testid="take-over-footer"
      >
        <Button
          data-testid="take-over-cancel"
          variant="ghost"
          color="slate"
          :label="t('CRM_AI_AGENTS.GUIDANCE.CANCEL')"
          class="w-full sm:w-auto"
          type="button"
          @click="dialog.close()"
        />
        <Button
          data-testid="take-over-confirm"
          variant="faded"
          color="slate"
          :label="t('CRM_AI_AGENTS.TAKE_OVER.CONFIRM')"
          class="w-full sm:w-auto"
          type="button"
          @click="take"
        />
        <Button
          data-testid="take-over-give-back"
          color="blue"
          :label="t('CRM_AI_AGENTS.GIVE_BACK.OPEN')"
          class="w-full sm:w-auto"
          type="submit"
        />
      </div>
    </template>
  </Dialog>
</template>
