<script setup>
import { useI18n } from 'vue-i18n';

import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

// What a list shows in the place of its rows: the first load, an error or nothing found.
defineProps({
  isLoading: { type: Boolean, default: false },
  error: { type: String, default: '' },
  message: { type: String, default: '' },
  canRetry: { type: Boolean, default: true },
  canClear: { type: Boolean, default: false },
});

const emit = defineEmits(['retry', 'clear']);

const { t } = useI18n();
</script>

<template>
  <div
    class="flex flex-col items-center justify-center gap-4 px-2 py-14 text-center"
  >
    <div v-if="isLoading" role="status" class="text-n-slate-11">
      <Spinner />
      <span class="sr-only">{{ t('LISTING.LOADING') }}</span>
    </div>
    <template v-else-if="error">
      <p role="alert" class="mb-0 text-base text-n-ruby-11">{{ error }}</p>
      <Button
        v-if="canRetry"
        :label="t('LISTING.TRY_AGAIN')"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        @click="emit('retry')"
      />
    </template>
    <template v-else>
      <p role="status" class="mb-0 text-base text-n-slate-11">{{ message }}</p>
      <Button
        v-if="canClear"
        :label="t('LISTING.CLEAR_SEARCH')"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        @click="emit('clear')"
      />
    </template>
  </div>
</template>
