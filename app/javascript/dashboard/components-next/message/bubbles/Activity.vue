<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMessageTimestamp } from 'shared/composables/useMessageTimestamp';
import BaseBubble from './Base.vue';
import { useMessageContext } from '../provider.js';

const messageTime = useMessageTimestamp();
const { t, te } = useI18n();

const { content, contentAttributes, createdAt } = useMessageContext();

const readableTime = computed(() => messageTime(createdAt.value));

// Notes are saved in the account language. When a note carries its key, show it
// in the agent's own language; with no key (or no text for that language) keep the saved text.
const I18N_KEYS = {
  'labels.added': 'CONVERSATION.ACTIVITY_I18N.LABELS_ADDED',
  'labels.removed': 'CONVERSATION.ACTIVITY_I18N.LABELS_REMOVED',
};

const text = computed(() => {
  const activity = contentAttributes?.value?.activityTranslation;
  const key = activity && I18N_KEYS[activity.key];
  if (!key || !te(key)) return content.value;
  return t(key, activity.params || {});
});
</script>

<template>
  <BaseBubble
    v-tooltip.top="readableTime"
    class="px-3 py-1 !rounded-xl flex min-w-0 items-center gap-2"
    data-bubble-name="activity"
  >
    <span :title="text">{{ text }}</span>
  </BaseBubble>
</template>
