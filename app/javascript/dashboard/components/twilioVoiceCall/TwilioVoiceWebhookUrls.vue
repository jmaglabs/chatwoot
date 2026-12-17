<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import NextButton from 'dashboard/components-next/button/Button.vue';

// Where each URL goes in the Twilio console (TwiML App and phone number).
// They carry the inbox's secret webhook token, so only administrators get them.
const props = defineProps({
  urls: { type: Object, default: () => ({}) },
});

const { t } = useI18n();

const ITEMS = [
  { key: 'twiml_app_voice_url', label: 'TWIML_APP' },
  { key: 'number_voice_url', label: 'NUMBER_VOICE' },
  { key: 'number_status_callback_url', label: 'NUMBER_STATUS' },
];

const rows = computed(() =>
  ITEMS.filter(item => props.urls?.[item.key]).map(item => ({
    ...item,
    url: props.urls[item.key],
  }))
);

const copy = async url => {
  await copyTextToClipboard(url);
  useAlert(t('TWILIO_VOICE_CALL.CHANNEL.WEBHOOKS.COPIED'));
};
</script>

<template>
  <div v-if="rows.length" class="flex flex-col gap-3 text-start">
    <p class="text-sm text-n-slate-11">
      {{ t('TWILIO_VOICE_CALL.CHANNEL.WEBHOOKS.DESCRIPTION') }}
    </p>
    <div
      v-for="row in rows"
      :key="row.key"
      class="flex flex-col gap-1"
      :data-test-id="`twilio-voice-url-${row.key}`"
    >
      <span class="text-xs font-medium text-n-slate-12">
        {{ t(`TWILIO_VOICE_CALL.CHANNEL.WEBHOOKS.${row.label}`) }}
      </span>
      <div class="flex items-start gap-2">
        <code
          class="flex-1 min-w-0 break-all rounded bg-n-alpha-2 px-2 py-1 text-xs text-n-slate-12"
        >
          {{ row.url }}
        </code>
        <NextButton
          type="button"
          icon="i-lucide-copy"
          :aria-label="t('TWILIO_VOICE_CALL.CHANNEL.WEBHOOKS.COPY')"
          slate
          faded
          xs
          @click="copy(row.url)"
        />
      </div>
    </div>
  </div>
</template>
