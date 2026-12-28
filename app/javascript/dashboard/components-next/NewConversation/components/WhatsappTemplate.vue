<script setup>
import WhatsAppTemplateParser from 'dashboard/components-next/whatsapp/WhatsAppTemplateParser.vue';
import TemplateTitle from 'dashboard/components-next/whatsapp/templatePicker/TemplateTitle.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import { useI18n } from 'vue-i18n';

defineProps({
  template: {
    type: Object,
    default: () => ({}),
  },
});

const emit = defineEmits(['sendMessage', 'back']);

const { t } = useI18n();

const handleSendMessage = payload => {
  emit('sendMessage', payload);
};

const handleBack = () => {
  emit('back');
};
</script>

<template>
  <div
    class="flex flex-col w-[28.75rem] max-w-[calc(100vw-2rem)] max-h-[min(36rem,75dvh)]"
  >
    <TemplateTitle :template="template" class="px-4 py-4 shrink-0" />
    <WhatsAppTemplateParser
      class="flex-1"
      :template="template"
      send-on-enter
      @send-message="handleSendMessage"
      @back="handleBack"
    >
      <template #actions="{ sendMessage, goBack, disabled, sendLabel }">
        <Button
          :label="
            t(
              'COMPOSE_NEW_CONVERSATION.FORM.WHATSAPP_OPTIONS.TEMPLATE_PARSER.BACK'
            )
          "
          icon="i-lucide-arrow-left"
          color="slate"
          variant="faded"
          data-template-back
          @click="goBack"
        />
        <Button
          :label="sendLabel"
          :disabled="disabled"
          data-template-send
          @click="sendMessage"
        />
      </template>
    </WhatsAppTemplateParser>
  </div>
</template>
