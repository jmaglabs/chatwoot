<script setup>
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

const handleSendMessage = payload => {
  emit('sendMessage', payload);
};

const handleResetTemplate = () => {
  emit('resetTemplate');
};
</script>

<template>
  <div class="flex flex-col min-h-0">
    <WhatsAppTemplateParser
      class="flex-1"
      :template="template"
      :send-rendered-content="sendRenderedContent"
      wide
      send-on-enter
      @send-message="handleSendMessage"
      @reset-template="handleResetTemplate"
    >
      <template #actions="{ sendMessage, resetTemplate, disabled, sendLabel }">
        <NextButton
          faded
          slate
          type="button"
          icon="i-lucide-arrow-left"
          :label="$t('WHATSAPP_TEMPLATES.PARSER.GO_BACK_LABEL')"
          class="max-sm:flex-auto"
          data-template-back
          data-test-id="template-back"
          @click="resetTemplate"
        />
        <NextButton
          type="button"
          :label="sendLabel"
          :disabled="disabled"
          class="max-sm:flex-auto"
          data-template-send
          data-test-id="template-send"
          @click="sendMessage"
        />
      </template>
    </WhatsAppTemplateParser>
  </div>
</template>
