<script setup>
import { ref } from 'vue';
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
const dialogRef = ref(null);

defineExpose({
  open: () => dialogRef.value?.open(),
  close: () => dialogRef.value?.close(),
});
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
  </Dialog>
</template>
