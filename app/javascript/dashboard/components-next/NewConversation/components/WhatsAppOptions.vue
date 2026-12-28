<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';

import Button from 'dashboard/components-next/button/Button.vue';
import Popover from 'dashboard/components-next/popover/Popover.vue';
import TemplateList from 'dashboard/components-next/whatsapp/templatePicker/TemplateList.vue';
import WhatsappTemplate from './WhatsappTemplate.vue';

defineProps({
  inboxId: {
    type: Number,
    required: true,
  },
});

const emit = defineEmits(['sendMessage']);

const { t } = useI18n();
const inboxesUiFlags = useMapGetter('inboxes/getUIFlags');

const selectedTemplate = ref(null);
let pickedCard = null;

// Gates the trigger while ComposeConversation's on-open refetch is in flight,
// so an agent can't open the picker before a stale template list is refreshed.
const isRefreshingTemplates = computed(() => inboxesUiFlags.value.isFetching);

const handlePopoverShow = () => {
  selectedTemplate.value = null;
};

const handlePopoverHide = () => {
  selectedTemplate.value = null;
};

const handleTemplateClick = template => {
  pickedCard = document.activeElement;
  selectedTemplate.value = template;
};

// The list stayed as it was, so the person goes back to the same card.
const handleBack = async () => {
  selectedTemplate.value = null;
  await nextTick();
  pickedCard?.focus({ preventScroll: true });
};

const handleSendMessage = (template, hide) => {
  emit('sendMessage', template);
  hide();
};
</script>

<template>
  <Popover
    align="start"
    disable-mobile-view
    @show="handlePopoverShow"
    @hide="handlePopoverHide"
  >
    <Button
      icon="i-ri-whatsapp-line"
      :label="t('COMPOSE_NEW_CONVERSATION.FORM.WHATSAPP_OPTIONS.LABEL')"
      color="slate"
      size="sm"
      :disabled="selectedTemplate || isRefreshingTemplates"
      class="!text-xs font-medium"
    />
    <template #content="{ hide }">
      <TemplateList
        v-show="!selectedTemplate"
        class="pt-4 w-[26rem] max-w-[calc(100vw-2rem)] max-h-[min(32rem,70dvh)]"
        :inbox-id="inboxId"
        @select="handleTemplateClick"
      />
      <WhatsappTemplate
        v-if="selectedTemplate"
        :template="selectedTemplate"
        @send-message="payload => handleSendMessage(payload, hide)"
        @back="handleBack"
      />
    </template>
  </Popover>
</template>
