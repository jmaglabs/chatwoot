<script setup>
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import Button from 'dashboard/components-next/button/Button.vue';
import { copyTextToClipboard } from 'shared/helpers/clipboard';

// WhatsApp callback URL with a copy button. The URL wraps on narrow screens
// instead of scrolling inside a code block, so it can be read in full.
const props = defineProps({
  url: {
    type: String,
    required: true,
  },
});

const { t } = useI18n();

const copyUrl = async () => {
  await copyTextToClipboard(props.url);
  useAlert(t('INBOX_MGMT.ADD.WHATSAPP.API_CALLBACK.URL_COPIED'));
};
</script>

<template>
  <div class="flex items-center gap-2 min-w-0 text-left">
    <code
      data-test-id="webhook-url"
      class="min-w-0 flex-1 break-all rounded-lg bg-n-alpha-1 px-3 py-2 text-sm text-n-slate-12"
    >
      {{ url }}
    </code>
    <Button
      type="button"
      :label="t('INBOX_MGMT.ADD.WHATSAPP.MANUAL_SETUP.VERIFY.COPY')"
      icon="i-lucide-copy"
      variant="outline"
      color="slate"
      size="sm"
      class="flex-shrink-0"
      data-test-id="webhook-url-copy"
      @click="copyUrl"
    />
  </div>
</template>
