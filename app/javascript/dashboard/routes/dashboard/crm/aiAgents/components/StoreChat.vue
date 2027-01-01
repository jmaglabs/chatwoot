<script setup>
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Button from 'dashboard/components-next/button/Button.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';

// The messages and the text box of a conversation with the AI (interview or
// work request). The owner of the screen sends and keeps the messages.
const props = defineProps({
  messages: { type: Array, default: () => [] },
  isSending: { type: Boolean, default: false },
  canSend: { type: Boolean, default: true },
  maxLength: { type: Number, required: true },
  // Answers get a button to copy their text.
  copyable: { type: Boolean, default: false },
});
const emit = defineEmits(['send']);
const draft = defineModel('draft', { type: String, default: '' });

const { t } = useI18n();

const send = () => {
  if (!draft.value.trim() || props.isSending || !props.canSend) return;
  emit('send');
};

const onKeydown = event => {
  if (event.key === 'Enter' && (event.metaKey || event.ctrlKey)) send();
};

const copy = async text => {
  await copyTextToClipboard(text);
  useAlert(t('CRM_AI_STORE.CHAT.COPIED'));
};
</script>

<template>
  <div class="flex flex-col min-w-0 gap-3">
    <ol class="flex flex-col gap-2 p-0 m-0 list-none" aria-live="polite">
      <li
        v-for="(message, index) in messages"
        :key="index"
        class="flex flex-col min-w-0 max-w-[92%] gap-1 sm:max-w-[85%]"
        :class="message.role === 'user' ? 'self-end' : 'self-start'"
      >
        <p
          class="px-3 py-2 m-0 text-sm whitespace-pre-line rounded-xl [overflow-wrap:anywhere] text-n-slate-12"
          :class="message.role === 'user' ? 'bg-n-brand/10' : 'bg-n-alpha-2'"
          :data-testid="`store-chat-${message.role}`"
        >
          {{ message.content }}
        </p>
        <Button
          v-if="copyable && message.role === 'assistant'"
          class="self-start"
          data-testid="store-chat-copy"
          :label="t('CRM_AI_STORE.CHAT.COPY')"
          icon="i-lucide-copy"
          variant="ghost"
          color="slate"
          size="xs"
          type="button"
          @click="copy(message.content)"
        />
      </li>
      <li
        v-if="isSending"
        class="self-start px-3 py-2 text-sm rounded-xl bg-n-alpha-2 text-n-slate-11"
      >
        {{ t('CRM_AI_STORE.CHAT.THINKING') }}
      </li>
    </ol>

    <form v-if="canSend" class="flex flex-col gap-2" @submit.prevent="send">
      <TextArea
        v-model="draft"
        data-testid="store-chat-input"
        :placeholder="t('CRM_AI_STORE.CHAT.PLACEHOLDER')"
        :max-length="maxLength"
        :disabled="isSending"
        auto-height
        min-height="4rem"
        max-height="12rem"
        @keydown="onKeydown"
      />
      <Button
        class="self-end"
        data-testid="store-chat-send"
        :label="t('CRM_AI_STORE.CHAT.SEND')"
        icon="i-lucide-send"
        size="sm"
        type="submit"
        :is-loading="isSending"
        :disabled="!draft.trim() || isSending"
      />
    </form>
    <p v-else class="m-0 text-sm text-n-slate-11">
      {{ t('CRM_AI_STORE.CHAT.LIMIT') }}
    </p>
  </div>
</template>
