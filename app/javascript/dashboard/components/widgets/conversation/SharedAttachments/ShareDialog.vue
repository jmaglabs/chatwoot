<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

// Frame of the location and contact modals, with the reasons not to send.
defineProps({
  title: { type: String, required: true },
  isLoading: { type: Boolean, default: false },
  isSending: { type: Boolean, default: false },
  canReply: { type: Boolean, default: true },
  canSend: { type: Boolean, default: true },
  blockedMessage: { type: String, default: '' },
});

const emit = defineEmits(['confirm', 'close']);

const { t } = useI18n();
const dialogRef = ref(null);

defineExpose({
  open: () => dialogRef.value?.open(),
  close: () => dialogRef.value?.close(),
});
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="title"
    :confirm-button-label="t('SHARE_IN_CHAT.SEND')"
    :cancel-button-label="t('SHARE_IN_CHAT.CANCEL')"
    :show-confirm-button="canReply"
    :disable-confirm-button="!canSend"
    :is-loading="isSending"
    width="lg"
    overflow-y-auto
    @confirm="emit('confirm')"
    @close="emit('close')"
  >
    <div class="flex flex-col gap-4 min-w-0">
      <Spinner v-if="isLoading" class="mx-auto" />
      <div
        v-else-if="!canReply"
        class="flex flex-col gap-2 p-4 rounded-xl bg-n-amber-3"
        data-test-id="share-outside-window"
      >
        <p class="mb-0 text-sm font-medium text-n-amber-11">
          {{ t('SHARE_IN_CHAT.OUTSIDE_WINDOW_TITLE') }}
        </p>
        <p class="mb-0 text-sm text-n-amber-11">
          {{ t('SHARE_IN_CHAT.OUTSIDE_WINDOW_BODY') }}
        </p>
      </div>
      <template v-else>
        <p
          v-if="blockedMessage"
          class="p-3 mb-0 text-sm rounded-lg bg-n-amber-3 text-n-amber-11"
          data-test-id="share-blocked"
        >
          {{ blockedMessage }}
        </p>
        <slot />
      </template>
    </div>
  </Dialog>
</template>
