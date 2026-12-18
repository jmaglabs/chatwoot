<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';

// Confirmation of publish, deprecate and delete (useFlowActions), one
// paragraph for each thing that happens.
defineProps({
  texts: {
    type: Object,
    required: true,
  },
  isLoading: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['confirm']);
const { t } = useI18n();
const dialogRef = ref(null);
const close = () => dialogRef.value?.close();

defineExpose({ open: () => dialogRef.value?.open(), close });
</script>

<template>
  <Dialog
    ref="dialogRef"
    type="alert"
    :title="texts.title"
    :confirm-button-label="texts.confirm"
    :is-loading="isLoading"
    @confirm="emit('confirm')"
  >
    <template #description>
      <p
        v-for="line in texts.lines"
        :key="line"
        class="mb-0 break-words text-sm text-n-slate-11"
        data-test-id="flow-action-line"
      >
        {{ line }}
      </p>
    </template>
    <!-- One button per line on phones: side by side the long labels are cut. -->
    <template #footer>
      <div class="flex flex-col-reverse w-full gap-3 sm:flex-row">
        <Button
          variant="faded"
          color="slate"
          :label="t('DIALOG.BUTTONS.CANCEL')"
          class="w-full"
          type="button"
          @click="close"
        />
        <Button
          color="ruby"
          :label="texts.confirm"
          class="w-full"
          :is-loading="isLoading"
          :disabled="isLoading"
          type="submit"
        />
      </div>
    </template>
  </Dialog>
</template>
