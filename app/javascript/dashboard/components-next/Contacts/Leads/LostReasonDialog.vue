<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLeadMark } from 'dashboard/composables/useLeadMark';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import { LOST_REASONS } from './lead';

// Asks why a lead was lost: `await ask()` gives the reason for the server, or
// null when the person gives up.
const TEXT_LIMIT = 255;

const { t } = useI18n();
const { lostReasonText } = useLeadMark();

const dialogRef = ref(null);
const title = ref('');
const reason = ref('');
const text = ref('');
let answer = null;

const canConfirm = computed(
  () => reason.value && (reason.value !== 'other' || text.value.trim())
);

const settle = value => {
  const resolve = answer;
  answer = null;
  resolve?.(value);
};

const ask = (name = '') => {
  settle(null);
  title.value = name
    ? t('CRM_LEADS.LOST_DIALOG.TITLE_ONE', { name })
    : t('CRM_LEADS.LOST_DIALOG.TITLE');
  reason.value = '';
  text.value = '';
  dialogRef.value.open();
  return new Promise(resolve => {
    answer = resolve;
  });
};

const confirm = () => {
  if (!canConfirm.value) return;
  settle({
    lost_reason: reason.value,
    lost_reason_text: reason.value === 'other' ? text.value.trim() : '',
  });
  dialogRef.value.close();
};

defineExpose({ ask });
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="title"
    :description="t('CRM_LEADS.LOST_DIALOG.DESCRIPTION')"
    :confirm-button-label="t('CRM_LEADS.LOST_DIALOG.CONFIRM')"
    :disable-confirm-button="!canConfirm"
    overflow-y-auto
    @confirm="confirm"
    @close="settle(null)"
  >
    <fieldset class="flex flex-col gap-1 p-0 m-0 border-0">
      <legend class="sr-only">{{ t('CRM_LEADS.LOST_DIALOG.REASON') }}</legend>
      <label
        v-for="option in LOST_REASONS"
        :key="option"
        class="flex items-center gap-2 px-2 py-2 text-sm rounded-lg cursor-pointer text-n-slate-12 hover:bg-n-alpha-2"
      >
        <input
          v-model="reason"
          type="radio"
          name="lead-lost-reason"
          class="!m-0 shrink-0"
          :value="option"
        />
        {{ lostReasonText(option) }}
      </label>
    </fieldset>
    <Input
      v-if="reason === 'other'"
      v-model="text"
      autofocus
      :maxlength="TEXT_LIMIT"
      :label="t('CRM_LEADS.LOST_DIALOG.TEXT_LABEL')"
      :placeholder="t('CRM_LEADS.LOST_DIALOG.TEXT_PLACEHOLDER')"
    />
  </Dialog>
</template>
