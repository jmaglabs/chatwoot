<script setup>
// Before the connections are here: loading, or what to do when it failed.
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

defineProps({
  failed: { type: Boolean, default: false },
});
const emit = defineEmits(['retry']);

const { t } = useI18n();
</script>

<template>
  <div
    v-if="failed"
    role="alert"
    class="flex flex-wrap items-center justify-between gap-3 px-4 py-3 rounded-xl bg-n-ruby-3 text-n-ruby-12 text-body-main"
  >
    <span class="min-w-0 break-words">
      {{ t('GOOGLE_BUSINESS.LOAD_ERROR') }}
    </span>
    <NextButton
      data-testid="google-business-retry"
      :label="t('GOOGLE_BUSINESS.RETRY')"
      slate
      faded
      sm
      @click="emit('retry')"
    />
  </div>
  <div
    v-else
    class="flex items-center gap-2 text-n-slate-11 text-body-main"
    data-testid="google-business-loading"
  >
    <Spinner />
    {{ t('GOOGLE_BUSINESS.LOADING') }}
  </div>
</template>
