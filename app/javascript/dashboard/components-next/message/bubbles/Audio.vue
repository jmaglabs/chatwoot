<script setup>
import { computed } from 'vue';
import BaseBubble from './Base.vue';
import AudioChip from 'next/message/chips/Audio.vue';
import TranslationToggle from '../TranslationToggle.vue';
import { useMessageContext } from '../provider.js';
import { useTranslations } from 'dashboard/composables/useTranslations';
import { MESSAGE_VARIANTS } from '../constants';
import { spokenText } from '../helpers/spokenText';

const {
  attachments,
  content,
  contentAttributes,
  contactSide,
  showingOriginal,
  variant,
} = useMessageContext();
const { translationContent } = useTranslations(contentAttributes, contactSide);

const attachment = computed(() => {
  return attachments.value[0];
});

// A voice reply of the AI keeps the text it speaks as the content of the message.
const isSpokenReply = computed(
  () => !!attachment.value.spokenContent && !!content.value
);

const transcript = computed(() => {
  if (!isSpokenReply.value) return attachment.value.transcribedText || '';
  return spokenText(
    showingOriginal.value
      ? content.value
      : translationContent.value || content.value
  );
});

const SENT_COLORS = {
  [MESSAGE_VARIANTS.AGENT]: '!bg-n-solid-blue',
  [MESSAGE_VARIANTS.BOT]: '!bg-n-solid-iris',
  [MESSAGE_VARIANTS.ERROR]: '!bg-n-ruby-4',
};
const cardColor = computed(() =>
  transcript.value ? SENT_COLORS[variant.value] : ''
);
</script>

<template>
  <BaseBubble class="bg-transparent" data-bubble-name="audio">
    <AudioChip
      :attachment="attachment"
      :transcript="transcript"
      class="p-2 text-n-slate-12 skip-context-menu"
      :class="cardColor"
    >
      <TranslationToggle
        v-if="isSpokenReply"
        class="!flex w-fit max-w-full mt-1"
        :showing-original="showingOriginal"
        @toggle="showingOriginal = !showingOriginal"
      />
    </AudioChip>
  </BaseBubble>
</template>
