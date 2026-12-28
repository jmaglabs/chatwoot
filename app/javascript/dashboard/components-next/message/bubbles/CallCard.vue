<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMessageTimestamp } from 'shared/composables/useMessageTimestamp';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import CallCaptures from './CallCaptures.vue';
import { callSummary } from '../helpers/callSummary';
import { useMessageContext } from '../provider.js';

// One call in the conversation, in one line: its number, what happened, and the recording
// and the transcript when there are any. It only breaks when it does not fit.
const props = defineProps({
  call: { type: Object, required: true }, // from callOfMessage
});

const messageTime = useMessageTimestamp();

const { t } = useI18n();
const { content, createdAt } = useMessageContext();

const ICONS = {
  video: 'i-lucide-video',
  inbound: 'i-lucide-phone-incoming',
  outbound: 'i-lucide-phone-outgoing',
};
const icon = computed(
  () =>
    ICONS[props.call.source] || ICONS[props.call.direction] || 'i-lucide-phone'
);
const title = computed(() =>
  props.call.number
    ? t('WHATSAPP_VOICE_CALL.CAPTURES.CARD_TITLE', {
        number: props.call.number,
      })
    : t('WHATSAPP_VOICE_CALL.CAPTURES.CARD_TITLE_PLAIN')
);
const summary = computed(() => callSummary(content.value));
const readableTime = computed(() => messageTime(createdAt.value));
</script>

<template>
  <CallCaptures
    :call-id="call.id"
    :number="call.number"
    :created-at="createdAt"
    :source="call.source"
    :recording="call.recording"
    :transcript="call.transcript"
    :parts="call.parts"
    class="max-w-3xl"
    data-bubble-name="call"
  >
    <template #icon>
      <Icon
        :icon="icon"
        class="flex-shrink-0 size-4 mt-0.5"
        aria-hidden="true"
      />
    </template>
    <template #title>
      <span v-tooltip.top="readableTime" data-test-id="call-line">
        <span
          class="font-medium tabular-nums text-n-slate-12"
          data-test-id="call-title"
        >
          {{ title }}
        </span>
        <span data-test-id="call-summary">{{ ` · ${summary}` }}</span>
      </span>
    </template>
  </CallCaptures>
</template>
