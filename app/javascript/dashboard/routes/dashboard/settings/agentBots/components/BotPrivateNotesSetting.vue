<script setup>
// Opção da conta: robôs externos (MCP e webhook de robô) podem ler notas
// privadas? Ligada quando nunca foi definida (comportamento de antes).
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import Switch from 'dashboard/components-next/switch/Switch.vue';

const { t } = useI18n();
const { currentAccount, updateAccount } = useAccount();

const isSaving = ref(false);
const pendingValue = ref(null);

const savedValue = computed(
  () => currentAccount.value?.settings?.bots_read_private_notes !== false
);
const enabled = computed(() => pendingValue.value ?? savedValue.value);

const toggle = async value => {
  if (isSaving.value) return;
  pendingValue.value = value;
  isSaving.value = true;
  try {
    await updateAccount({ bots_read_private_notes: value }, { silent: true });
    useAlert(t('AGENT_BOTS.PRIVATE_NOTES.SUCCESS'));
  } catch (error) {
    useAlert(t('AGENT_BOTS.PRIVATE_NOTES.ERROR'));
  } finally {
    pendingValue.value = null;
    isSaving.value = false;
  }
};
</script>

<template>
  <div
    class="mt-6 flex items-start justify-between gap-4 rounded-xl border border-n-weak bg-n-solid-1 px-4 py-3"
    data-testid="bot-private-notes-setting"
  >
    <div class="min-w-0 flex flex-col gap-1">
      <span
        id="bot-private-notes-label"
        class="text-body-main font-medium text-n-slate-12 break-words"
      >
        {{ t('AGENT_BOTS.PRIVATE_NOTES.TITLE') }}
      </span>
      <p class="m-0 text-body-main text-n-slate-11 break-words">
        {{
          enabled
            ? t('AGENT_BOTS.PRIVATE_NOTES.DESCRIPTION_ON')
            : t('AGENT_BOTS.PRIVATE_NOTES.DESCRIPTION_OFF')
        }}
      </p>
    </div>
    <Switch
      class="mt-1"
      :model-value="enabled"
      :disabled="isSaving"
      aria-labelledby="bot-private-notes-label"
      data-testid="bot-private-notes-switch"
      @update:model-value="toggle"
    />
  </div>
</template>
