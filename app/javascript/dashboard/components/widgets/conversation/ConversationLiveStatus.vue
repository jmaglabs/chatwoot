<script setup>
// Above the reply box: what the AI is doing now, who is typing and who else
// has the conversation open. Live over ActionCable (conversationLiveStatus and
// conversationTypingStatus stores); nothing here blocks the reply.
import { computed, ref, watch } from 'vue';
import { useResizeObserver } from '@vueuse/core';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { getTypingUsersText } from 'dashboard/helper/commons';
import {
  aiActivityText,
  otherViewers,
  viewersText,
} from 'dashboard/helper/conversationLiveStatus';

const props = defineProps({
  conversationId: { type: [Number, String], required: true },
  folded: { type: Boolean, default: false },
});

// The height of what floats over the end of the list (0 when nothing shows),
// so the list can leave that space and the time of the last message stays
// visible under "está digitando".
const emit = defineEmits(['height']);

const { t } = useI18n();
const currentUserId = useMapGetter('getCurrentUserID');
const typingUsersOf = useMapGetter('conversationTypingStatus/getUserList');
const viewersOf = useMapGetter('conversationLiveStatus/getViewers');
const aiActivityOf = useMapGetter('conversationLiveStatus/getAiActivity');

const translate = entry => (entry ? t(entry[0], entry[1]) : '');

const aiActivity = computed(() => aiActivityOf.value(props.conversationId));
const aiText = computed(() => translate(aiActivityText(aiActivity.value)));

const typingUsers = computed(() => typingUsersOf.value(props.conversationId));
const typingText = computed(() =>
  typingUsers.value.length
    ? translate(getTypingUsersText(typingUsers.value))
    : ''
);

const viewers = computed(() =>
  otherViewers(viewersOf.value(props.conversationId), currentUserId.value)
);
const viewersLine = computed(() => translate(viewersText(viewers.value)));

const hasAny = computed(
  () => !!(aiText.value || typingText.value || viewersLine.value)
);

const root = ref(null);
useResizeObserver(root, ([entry]) => {
  if (root.value) emit('height', Math.ceil(entry.contentRect.height));
});
watch(hasAny, shown => {
  if (!shown) emit('height', 0);
});
</script>

<template>
  <div
    v-if="hasAny"
    ref="root"
    class="absolute inset-x-0 bottom-full z-10 flex flex-col items-center gap-1.5 px-2 pointer-events-none"
    :class="folded ? 'mb-[4.25rem]' : 'mb-2.5'"
    data-test-id="conversation-live-status"
  >
    <div
      v-if="aiText"
      class="flex items-center gap-2 max-w-full py-1.5 ltr:pl-3 ltr:pr-4 rtl:pr-3 rtl:pl-4 shadow-md rounded-full bg-n-teal-3 dark:bg-n-teal-4 text-n-teal-11 text-xs font-semibold pointer-events-auto"
      role="status"
      aria-live="polite"
      :title="aiActivity?.agent_name || ''"
      data-test-id="ai-activity"
    >
      <Icon icon="i-lucide-bot" class="size-4 flex-shrink-0" />
      <span class="min-w-0 break-words">{{ aiText }}</span>
      <span class="flex gap-0.5 flex-shrink-0" aria-hidden="true">
        <span class="live-dot" />
        <span class="live-dot [animation-delay:150ms]" />
        <span class="live-dot [animation-delay:300ms]" />
      </span>
    </div>
    <div
      v-if="typingText"
      class="flex items-center max-w-full py-1.5 ltr:pl-4 ltr:pr-3 rtl:pr-4 rtl:pl-3 shadow-md rounded-full bg-white dark:bg-n-solid-3 text-n-slate-11 text-xs font-semibold pointer-events-auto"
      role="status"
      aria-live="polite"
      data-test-id="typing-users"
    >
      <span class="min-w-0 break-words">{{ typingText }}</span>
      <img
        class="w-6 ltr:ml-2 rtl:mr-2 flex-shrink-0"
        src="assets/images/typing.gif"
        alt=""
      />
    </div>
    <div
      v-if="viewersLine"
      class="flex items-center gap-1.5 max-w-full py-1 px-3 rounded-full bg-n-alpha-2 dark:bg-n-alpha-3 backdrop-blur-sm text-n-slate-11 text-xs pointer-events-auto"
      data-test-id="conversation-viewers"
    >
      <Icon icon="i-lucide-eye" class="size-3.5 flex-shrink-0" />
      <span class="min-w-0 break-words">{{ viewersLine }}</span>
    </div>
  </div>
</template>

<style scoped>
.live-dot {
  @apply size-1.5 rounded-full bg-current;
  animation: live-dot 1s ease-in-out infinite;
}

@keyframes live-dot {
  0%,
  80%,
  100% {
    opacity: 0.3;
  }
  40% {
    opacity: 1;
  }
}

@media (prefers-reduced-motion: reduce) {
  .live-dot {
    animation: none;
  }
}
</style>
