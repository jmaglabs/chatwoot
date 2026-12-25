<script setup>
import { useI18n } from 'vue-i18n';

// A WhatsApp group never gets an AI answer (the server blocks it): says so
// above the reply box, so nobody waits for the AI there.
const { t } = useI18n();
</script>

<template>
  <div
    role="status"
    data-testid="group-chat-ai-notice"
    class="flex items-start gap-2 mx-2 mb-2 px-3 py-2 rounded-lg bg-n-slate-3 text-n-slate-12 text-sm min-w-0"
  >
    <span
      class="i-lucide-bot-off size-4 flex-shrink-0 mt-0.5 text-n-slate-11"
      aria-hidden="true"
    />
    <p class="mb-0 flex-1 min-w-0 break-words">
      {{ t('CONVERSATION.GROUP_AI_OFF') }}
    </p>
  </div>
</template>
