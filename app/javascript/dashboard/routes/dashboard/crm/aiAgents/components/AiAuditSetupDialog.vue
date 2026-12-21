<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiAuditCriteria from './AiAuditCriteria.vue';
import AiAuditSettings from './AiAuditSettings.vue';

// Configurar auditoria: the criteria and how the daily audit runs (on or off,
// time, inboxes, whose service, daily limit), in a dialog over Uso e
// auditoria da IA. The page loads the setup and keeps it.
defineProps({
  setup: { type: Object, default: null },
  error: { type: Boolean, default: false },
});
const emit = defineEmits(['retry', 'changed', 'saved', 'close']);

const { t } = useI18n();
const dialog = ref(null);

defineExpose({
  open: () => dialog.value?.open(),
  close: () => dialog.value?.close(),
});
</script>

<template>
  <Dialog
    ref="dialog"
    width="3xl"
    overflow-y-auto
    :title="t('CRM_AI_AUDIT.SETUP_DIALOG.TITLE')"
    :description="t('CRM_AI_AUDIT.SETUP_DIALOG.DESCRIPTION')"
    :show-confirm-button="false"
    :cancel-button-label="t('CRM_AI_AUDIT.SETUP_DIALOG.CLOSE')"
    @close="emit('close')"
  >
    <div data-testid="audit-setup-dialog" class="flex flex-col min-w-0 gap-6">
      <div v-if="error" class="flex flex-col items-center gap-3 py-6">
        <p role="alert" class="mb-0 text-sm break-words text-n-ruby-11">
          {{ t('CRM_AI_AUDIT.LOAD_ERROR') }}
        </p>
        <Button
          :label="t('CRM_AI_AUDIT.RETRY')"
          variant="faded"
          size="sm"
          type="button"
          @click="emit('retry')"
        />
      </div>
      <div v-else-if="!setup" class="flex justify-center py-6">
        <Spinner />
      </div>
      <template v-else>
        <AiAuditCriteria
          :criteria="setup.criteria"
          @changed="emit('changed')"
        />
        <AiAuditSettings :data="setup" @saved="data => emit('saved', data)" />
      </template>
    </div>
  </Dialog>
</template>
