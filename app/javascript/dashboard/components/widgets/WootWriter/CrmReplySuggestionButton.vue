<script setup>
import { onBeforeUnmount, onMounted, ref, toRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import {
  useCrmReplySuggestion,
  suggestionErrorReason,
} from 'dashboard/composables/useCrmReplySuggestion';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import NextButton from 'dashboard/components-next/button/Button.vue';

// "Suggest reply": asks the CRM AI for a draft and puts it in the reply
// editor at the cursor. Nothing is sent; the agent reviews and sends.
// Shown only when the AI of the conversation can run: on, with budget and key.
const props = defineProps({
  conversationId: { type: Number, default: null },
  disabled: { type: Boolean, default: false },
  // Icon only, for narrow reply boxes; the name stays in the tooltip.
  compact: { type: Boolean, default: false },
});

const { t } = useI18n();
const { accountId } = useAccount();
const { isAvailable, loadAvailability, suggest } = useCrmReplySuggestion(
  accountId,
  toRef(props, 'conversationId')
);
const isLoading = ref(false);
// Set when the button leaves the screen (other conversation, private note,
// narrow panel). A late draft then goes nowhere: another editor may be
// listening for the insert event by now.
let isUnmounted = false;

const errorMessage = reason => {
  const messages = {
    disabled: () => t('CRM_REPLY_SUGGESTION.ERRORS.DISABLED'),
    no_budget: () => t('CRM_REPLY_SUGGESTION.ERRORS.NO_BUDGET'),
    provider_missing: () => t('CRM_REPLY_SUGGESTION.ERRORS.PROVIDER_MISSING'),
    over_budget: () => t('CRM_REPLY_SUGGESTION.ERRORS.OVER_BUDGET'),
    empty_conversation: () =>
      t('CRM_REPLY_SUGGESTION.ERRORS.EMPTY_CONVERSATION'),
  };
  return messages[reason]?.() || t('CRM_REPLY_SUGGESTION.ERRORS.FAILED');
};

const onClick = async () => {
  const conversationId = props.conversationId;
  if (isLoading.value || props.disabled || !conversationId) return;

  isLoading.value = true;
  try {
    const content = await suggest(conversationId);
    // The agent may have opened another conversation meanwhile: the draft
    // belongs to the one it was asked for, so it is dropped.
    if (isUnmounted || props.conversationId !== conversationId) return;
    if (!content.trim()) {
      useAlert(t('CRM_REPLY_SUGGESTION.ERRORS.FAILED'));
      return;
    }
    emitter.emit(BUS_EVENTS.INSERT_INTO_RICH_EDITOR, content);
    useAlert(t('CRM_REPLY_SUGGESTION.INSERTED'));
  } catch (error) {
    if (isUnmounted || props.conversationId !== conversationId) return;
    useAlert(errorMessage(suggestionErrorReason(error)));
  } finally {
    if (!isUnmounted) isLoading.value = false;
  }
};

onMounted(loadAvailability);
onBeforeUnmount(() => {
  isUnmounted = true;
});
watch([accountId, () => props.conversationId], loadAvailability);
</script>

<template>
  <!-- display: contents keeps the flex gap of the panel when hidden -->
  <div class="contents">
    <NextButton
      v-if="isAvailable"
      ghost
      sm
      icon="i-ph-sparkle"
      class="flex-shrink-0 text-n-violet-11 hover:enabled:!bg-n-violet-3"
      :disabled="disabled || isLoading"
      :is-loading="isLoading"
      :title="t('CRM_REPLY_SUGGESTION.HINT')"
      :aria-label="t('CRM_REPLY_SUGGESTION.BUTTON')"
      :label="compact ? '' : t('CRM_REPLY_SUGGESTION.BUTTON')"
      data-testid="crm-reply-suggestion"
      @click="onClick"
    />
  </div>
</template>
