<script setup>
import { ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAlert } from 'dashboard/composables';
import { isPendingRuleOn } from 'dashboard/helper/pendingRule';
import Switch from 'next/switch/Switch.vue';

// "Conversa nova nasce pendente" (Conversations::PendingRule). Off unless an
// administrator turns it on.
const { t } = useI18n();
const { currentAccount, updateAccount } = useAccount();

const isEnabled = ref(false);
const isSaving = ref(false);

watch(
  () => currentAccount.value?.settings,
  settings => {
    isEnabled.value = isPendingRuleOn(settings);
  },
  { deep: true, immediate: true }
);

const onToggle = async () => {
  isSaving.value = true;
  try {
    await updateAccount(
      { new_conversations_pending: isEnabled.value },
      { silent: true }
    );
    useAlert(t('GENERAL_SETTINGS.FORM.PENDING_RULE.API.SUCCESS'));
  } catch (error) {
    useAlert(t('GENERAL_SETTINGS.FORM.PENDING_RULE.API.ERROR'));
    isEnabled.value = isPendingRuleOn(currentAccount.value?.settings);
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <div
    class="flex flex-col gap-2 items-start px-5 py-4 w-full outline-1 outline outline-n-container rounded-xl bg-n-solid-2"
    data-testid="pending-rule-settings"
  >
    <div class="flex justify-between items-start gap-3 w-full">
      <h3 class="text-heading-2 text-n-slate-12 min-w-0 break-words">
        {{ t('GENERAL_SETTINGS.FORM.PENDING_RULE.TITLE') }}
      </h3>
      <Switch
        v-model="isEnabled"
        :disabled="isSaving"
        data-testid="pending-rule-switch"
        class="mt-1"
        @change="onToggle"
      />
    </div>
    <p class="mb-0 text-body-para text-n-slate-11 break-words">
      {{ t('GENERAL_SETTINGS.FORM.PENDING_RULE.NOTE') }}
    </p>
  </div>
</template>
