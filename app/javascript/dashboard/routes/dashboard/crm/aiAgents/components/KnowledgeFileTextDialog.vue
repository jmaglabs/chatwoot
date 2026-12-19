<script setup>
import { ref, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

// The text read from a file, as the AI gets it. Plain text: a file is not
// trusted, so nothing in it becomes a link or a format.
const { t } = useI18n();

const dialog = useTemplateRef('dialog');
const file = ref(null);
const text = ref('');
const isLoading = ref(false);
const hasError = ref(false);

const load = async () => {
  const { id } = file.value;
  isLoading.value = true;
  hasError.value = false;
  text.value = '';
  try {
    const { data } = await CrmKnowledgeFilesAPI.show(id);
    if (file.value.id !== id) return;
    text.value = data.payload.text;
  } catch (error) {
    if (file.value.id !== id) return;
    hasError.value = true;
  }
  isLoading.value = false;
};

const open = chosen => {
  file.value = chosen;
  dialog.value.open();
  load();
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    width="3xl"
    :title="t('CRM_KNOWLEDGE.FILES.TEXT_TITLE')"
    :show-confirm-button="false"
    :cancel-button-label="t('CRM_KNOWLEDGE.FILES.CLOSE')"
  >
    <template #description>
      <p class="mb-0 text-sm break-words text-n-slate-11">
        {{ file?.name }}
      </p>
    </template>
    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div v-else-if="hasError" class="flex flex-col items-center gap-3 py-6">
      <p role="alert" class="mb-0 text-sm text-center text-n-ruby-11">
        {{ t('CRM_KNOWLEDGE.FILES.TEXT_ERROR') }}
      </p>
      <Button
        :label="t('CRM_KNOWLEDGE.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <div
      v-else
      tabindex="0"
      class="p-3 overflow-y-auto text-sm break-words whitespace-pre-wrap border rounded-lg max-h-[60vh] border-n-weak bg-n-alpha-1 text-n-slate-12"
      data-testid="knowledge-file-text"
    >
      {{ text }}
    </div>
  </Dialog>
</template>
