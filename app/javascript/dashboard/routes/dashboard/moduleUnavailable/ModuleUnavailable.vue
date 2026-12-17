<script setup>
// Shown in place of a page whose account module is off (helper/accountModules.js).
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import EmptyState from 'dashboard/components/widgets/EmptyState.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  module: { type: String, required: true },
});

const { t } = useI18n();
const router = useRouter();

const moduleName = computed(() => t(`ACCOUNT_MODULES.NAMES.${props.module}`));
</script>

<template>
  <div
    class="flex items-center justify-center w-full h-full px-4 overflow-y-auto"
    data-test-id="module-unavailable"
  >
    <EmptyState
      class="max-w-lg"
      :title="t('ACCOUNT_MODULES.UNAVAILABLE.TITLE')"
      :message="
        t('ACCOUNT_MODULES.UNAVAILABLE.MESSAGE', { module: moduleName })
      "
    >
      <div class="flex justify-center mt-2">
        <NextButton
          icon="i-lucide-messages-square"
          :label="t('ACCOUNT_MODULES.UNAVAILABLE.GO_HOME')"
          @click="router.push({ name: 'home' })"
        />
      </div>
    </EmptyState>
  </div>
</template>
