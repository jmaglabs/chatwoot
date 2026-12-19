<script setup>
import { computed, inject, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import CrmChatbotsAPI from 'dashboard/api/crmChatbots';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import AutomationActionWhatsAppTemplateInput from 'dashboard/components/widgets/AutomationActionWhatsAppTemplateInput.vue';
import { MEDIA_ACCEPT, MEDIA_ICONS } from '../helpers/constants';

// The file of a message block and the approved WhatsApp template that goes
// instead of the message when the 24 hours of WhatsApp are over.
const { t } = useI18n();
const editor = inject('chatbotEditor');
const block = computed(() => editor.selectedBlock.value);
const set = changes => editor.update(block.value.id, changes);

const whatsAppInboxes = useMapGetter('inboxes/getWhatsAppInboxes');
const hasTemplate = computed(() => Boolean(block.value.whatsapp_template));
const showTemplate = computed(
  () => hasTemplate.value || whatsAppInboxes.value.length > 0
);

const fileInput = ref(null);
const isUploading = ref(false);
const uploadError = ref('');
watch(
  () => block.value?.id,
  () => {
    uploadError.value = '';
  }
);

const pickFile = () => fileInput.value?.click();

const upload = async event => {
  const [file] = event.target.files || [];
  event.target.value = '';
  if (!file) return;

  // The person may open another block while the file goes up.
  const blockId = block.value.id;
  isUploading.value = true;
  uploadError.value = '';
  try {
    const { data } = await CrmChatbotsAPI.uploadMedia(
      editor.chatbotId.value,
      file
    );
    editor.update(blockId, { media: data });
  } catch (failure) {
    uploadError.value =
      failure?.response?.data?.message || t('CRM_CHATBOTS.ERROR');
  } finally {
    isUploading.value = false;
  }
};

// With one WhatsApp inbox, it is already chosen.
const addTemplate = () => {
  const inboxes = whatsAppInboxes.value;
  set({
    whatsapp_template: {
      inbox_id: inboxes.length === 1 ? inboxes[0].id : null,
    },
  });
};
</script>

<template>
  <div class="flex flex-col gap-4">
    <div class="flex flex-col gap-2" data-test="message-media">
      <span class="text-sm font-medium text-n-slate-12">
        {{ t('CRM_CHATBOTS.FORM.FILE') }}
      </span>
      <div
        v-if="block.media"
        class="flex items-center min-w-0 gap-2 px-3 py-2 border rounded-lg border-n-weak"
      >
        <Icon
          :icon="MEDIA_ICONS[block.media.file_type] || MEDIA_ICONS.file"
          class="flex-shrink-0 size-4 text-n-slate-11"
        />
        <span
          class="flex-1 min-w-0 text-sm truncate text-n-slate-12"
          :title="block.media.name"
          data-test="media-name"
        >
          {{ block.media.name }}
        </span>
        <Button
          icon="i-lucide-x"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          :aria-label="t('CRM_CHATBOTS.REMOVE')"
          :title="t('CRM_CHATBOTS.REMOVE')"
          data-test="media-remove"
          @click="set({ media: null })"
        />
      </div>
      <input
        ref="fileInput"
        type="file"
        class="hidden"
        :accept="MEDIA_ACCEPT"
        data-test="media-input"
        @change="upload"
      />
      <Button
        :label="
          isUploading
            ? t('CRM_CHATBOTS.FORM.UPLOADING')
            : block.media
              ? t('CRM_CHATBOTS.FORM.CHANGE_FILE')
              : t('CRM_CHATBOTS.FORM.ADD_FILE')
        "
        icon="i-lucide-paperclip"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        class="self-start"
        :is-loading="isUploading"
        :disabled="isUploading || !editor.chatbotId.value"
        data-test="media-add"
        @click="pickFile"
      />
      <p
        v-if="uploadError"
        role="alert"
        class="mb-0 text-xs text-n-ruby-11"
        data-test="media-error"
      >
        {{ uploadError }}
      </p>
    </div>

    <div
      v-if="showTemplate"
      class="flex flex-col gap-2"
      data-test="message-template"
    >
      <div class="flex items-center gap-2">
        <span class="flex-1 text-sm font-medium text-n-slate-12">
          {{ t('CRM_CHATBOTS.FORM.OUT_OF_WINDOW') }}
        </span>
        <Button
          v-if="hasTemplate"
          icon="i-lucide-x"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          :aria-label="t('CRM_CHATBOTS.REMOVE')"
          :title="t('CRM_CHATBOTS.REMOVE')"
          data-test="template-remove"
          @click="set({ whatsapp_template: null })"
        />
      </div>
      <AutomationActionWhatsAppTemplateInput
        v-if="hasTemplate"
        :key="block.id"
        :model-value="block.whatsapp_template"
        @update:model-value="set({ whatsapp_template: $event })"
      />
      <template v-else>
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('CRM_CHATBOTS.FORM.OUT_OF_WINDOW_HELP') }}
        </p>
        <Button
          :label="t('CRM_CHATBOTS.FORM.ADD_TEMPLATE')"
          icon="i-lucide-plus"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          class="self-start"
          data-test="template-add"
          @click="addTemplate"
        />
      </template>
    </div>
  </div>
</template>
