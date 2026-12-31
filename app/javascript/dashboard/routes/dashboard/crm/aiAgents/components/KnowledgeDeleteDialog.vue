<script setup>
import { ref, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';

// Asks before deleting an article, a file or a fact, and before what spends
// the AI. `ask` takes what to say and what to do on "Excluir" (or on
// `confirmLabel`, with `type` 'edit'); the action tells its own errors.
const { t } = useI18n();

const dialog = useTemplateRef('dialog');
const request = ref({ title: '', description: '', action: null });
const isDeleting = ref(false);

const ask = next => {
  request.value = next;
  dialog.value.open();
};

const confirm = async () => {
  if (isDeleting.value || !request.value.action) return;
  isDeleting.value = true;
  try {
    await request.value.action();
  } finally {
    isDeleting.value = false;
    dialog.value?.close();
  }
};

defineExpose({ ask });
</script>

<template>
  <Dialog
    ref="dialog"
    :type="request.type || 'alert'"
    :title="request.title"
    :description="request.description"
    :confirm-button-label="request.confirmLabel || t('CRM_KNOWLEDGE.DELETE')"
    :cancel-button-label="t('CRM_KNOWLEDGE.CANCEL')"
    :is-loading="isDeleting"
    :disable-close="isDeleting"
    data-testid="knowledge-delete-dialog"
    @confirm="confirm"
  />
</template>
