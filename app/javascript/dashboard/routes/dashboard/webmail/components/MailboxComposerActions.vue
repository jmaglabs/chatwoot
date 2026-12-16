<script setup>
import { computed, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import Button from 'dashboard/components-next/button/Button.vue';

// Bottom bar shared by the new email and reply composers. The signature
// button flips the email signature setting; the editor adds or removes the
// signature on its own when the setting changes.
defineProps({
  acceptedTypes: { type: String, default: '' },
  isSending: { type: Boolean, default: false },
  isSavingDraft: { type: Boolean, default: false },
});

const emit = defineEmits(['attach', 'discard', 'saveDraft', 'send']);

const { t } = useI18n();
const messageSignature = useMapGetter('getMessageSignature');
const { fetchSignatureFlagFromUISettings, setSignatureFlagForInbox } =
  useUISettings();

const signatureEnabled = computed(() =>
  Boolean(fetchSignatureFlagFromUISettings(INBOX_TYPES.EMAIL))
);

const toggleSignature = () => {
  setSignatureFlagForInbox(INBOX_TYPES.EMAIL, !signatureEnabled.value);
};

const fileInput = useTemplateRef('fileInput');

const openFilePicker = () => fileInput.value?.click();

const onFilesPicked = event => {
  const files = Array.from(event.target.files || []);
  // Lets the same file be picked again after it was removed.
  event.target.value = '';
  if (files.length) emit('attach', files);
};
</script>

<template>
  <div class="flex flex-wrap items-center gap-2 px-4 py-3">
    <div class="flex items-center gap-1">
      <input
        ref="fileInput"
        type="file"
        multiple
        class="hidden"
        :accept="acceptedTypes"
        data-test="composer-file-input"
        @change="onFilesPicked"
      />
      <Button
        type="button"
        icon="i-lucide-paperclip"
        variant="ghost"
        color="slate"
        size="sm"
        :aria-label="t('WEBMAIL.COMPOSER.ATTACH')"
        :title="t('WEBMAIL.COMPOSER.ATTACH')"
        :disabled="isSending"
        data-test="composer-attach"
        @click="openFilePicker"
      />
      <Button
        v-if="messageSignature"
        type="button"
        icon="i-lucide-signature"
        :variant="signatureEnabled ? 'faded' : 'ghost'"
        color="slate"
        size="sm"
        :aria-label="t('WEBMAIL.COMPOSER.SIGNATURE')"
        :title="t('WEBMAIL.COMPOSER.SIGNATURE')"
        :aria-pressed="signatureEnabled"
        data-test="composer-signature"
        @click="toggleSignature"
      />
    </div>
    <div class="flex items-center gap-2 ltr:ml-auto rtl:mr-auto">
      <Button
        type="button"
        :label="t('WEBMAIL.COMPOSER.DISCARD')"
        variant="ghost"
        color="slate"
        size="sm"
        :disabled="isSending"
        data-test="composer-discard"
        @click="emit('discard')"
      />
      <Button
        type="button"
        :label="t('WEBMAIL.COMPOSER.SAVE_DRAFT')"
        variant="faded"
        color="slate"
        size="sm"
        :is-loading="isSavingDraft"
        :disabled="isSending || isSavingDraft"
        data-test="composer-save-draft"
        @click="emit('saveDraft')"
      />
      <Button
        type="button"
        :label="t('WEBMAIL.COMPOSER.SEND')"
        icon="i-lucide-send"
        size="sm"
        :is-loading="isSending"
        :disabled="isSending || isSavingDraft"
        data-test="composer-send"
        @click="emit('send')"
      />
    </div>
  </div>
</template>
