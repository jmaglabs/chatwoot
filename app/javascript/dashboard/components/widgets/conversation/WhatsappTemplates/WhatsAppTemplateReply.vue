<script setup>
import { onMounted, ref } from 'vue';
import WhatsAppTemplateParser from 'dashboard/components-next/whatsapp/WhatsAppTemplateParser.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

defineProps({
  template: {
    type: Object,
    default: () => ({}),
  },
  sendRenderedContent: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['sendMessage', 'resetTemplate']);

const rootRef = ref(null);

const handleSendMessage = payload => {
  emit('sendMessage', payload);
};

const handleResetTemplate = () => {
  emit('resetTemplate');
};

// The focus goes to the first field, or to the buttons when there is none. On
// a phone it always goes to the buttons, so the keyboard does not open.
onMounted(() => {
  const root = rootRef.value;
  const field = window.matchMedia?.('(pointer: fine)').matches
    ? root?.querySelector('input')
    : null;
  (field || root?.querySelector('[data-test-id="template-back"]'))?.focus({
    preventScroll: true,
  });
});
</script>

<template>
  <div ref="rootRef" class="flex flex-col min-h-0">
    <WhatsAppTemplateParser
      class="flex-1"
      :template="template"
      :send-rendered-content="sendRenderedContent"
      wide
      @send-message="handleSendMessage"
      @reset-template="handleResetTemplate"
    >
      <template #actions="{ sendMessage, resetTemplate, disabled }">
        <NextButton
          faded
          slate
          type="button"
          icon="i-lucide-arrow-left"
          :label="$t('WHATSAPP_TEMPLATES.PARSER.GO_BACK_LABEL')"
          class="max-sm:flex-auto"
          data-test-id="template-back"
          @click="resetTemplate"
        />
        <NextButton
          type="button"
          :label="$t('WHATSAPP_TEMPLATES.PARSER.SEND_MESSAGE_LABEL')"
          :disabled="disabled"
          class="max-sm:flex-auto"
          data-test-id="template-send"
          @click="sendMessage"
        />
      </template>
    </WhatsAppTemplateParser>
  </div>
</template>
