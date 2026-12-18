<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { messageTimestamp } from 'shared/helpers/timeHelper';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import CallCaptures from './CallCaptures.vue';
import { useMessageContext } from '../provider.js';

// One call in the conversation: its number, what happened, and the recording and the
// transcript when there are any. The sentence is the content of the message.
const props = defineProps({
  call: { type: Object, required: true }, // from callOfMessage
});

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
const readableTime = computed(() =>
  messageTimestamp(createdAt.value, 'LLL d, h:mm a')
);
</script>

<template>
  <CallCaptures
    :call-id="call.id"
    :number="call.number"
    :source="call.source"
    :recording="call.recording"
    :transcript="call.transcript"
    :parts="call.parts"
    class="max-w-md"
    data-bubble-name="call"
  >
    <template #title>
      <span
        class="flex items-center gap-1.5 font-medium tabular-nums text-n-slate-12"
        data-test-id="call-title"
      >
        <Icon
          :icon="icon"
          class="flex-shrink-0 size-4 text-n-slate-11"
          aria-hidden="true"
        />
        {{
          call.number
            ? t('WHATSAPP_VOICE_CALL.CAPTURES.CARD_TITLE', {
                number: call.number,
              })
            : t('WHATSAPP_VOICE_CALL.CAPTURES.CARD_TITLE_PLAIN')
        }}
      </span>
    </template>
    <template #summary>
      <p
        v-tooltip.top="readableTime"
        class="m-0 break-words"
        data-test-id="call-summary"
      >
        {{ content }}
      </p>
    </template>
  </CallCaptures>
</template>
