<script setup>
import { computed, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import {
  ENDING_SOON_SECONDS,
  durationParts,
  useMessagingWindow,
} from 'dashboard/composables/useMessagingWindow';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import { useNarrowTouchScreen } from 'dashboard/composables/useNarrowTouchScreen';

const props = defineProps({
  conversation: { type: Object, required: true },
  canPickTemplate: { type: Boolean, default: false },
  policyLink: { type: String, default: '' },
});

const emit = defineEmits(['pickTemplate']);

const { t, locale } = useI18n();
// Phone: the open window is one short line, without the date (it stays in
// the tooltip), and there is no room kept for the floating contact button.
const isCompact = useNarrowTouchScreen();
const store = useStore();
const { messagingWindow, status, secondsLeft, adStatus, adSecondsLeft } =
  useMessagingWindow(() => props.conversation);

// The server sends nothing when the time is over, so this screen tells the rest of it: reply box, calls, payments.
watch(
  () => status.value === 'expired' && messagingWindow.value.status === 'open',
  isOver => {
    if (!isOver) return;
    store.dispatch('updateMessagingWindow', {
      conversationIds: [props.conversation.id],
      canReply: false,
      messagingWindow: { ...messagingWindow.value, status: 'expired' },
    });
  },
  { immediate: true }
);

const isOpen = computed(() => status.value === 'open');
const isEndingSoon = computed(() => secondsLeft.value <= ENDING_SOON_SECONDS);
const showInfo = computed(() => messagingWindow.value.show_info);
const showAd = computed(
  () => showInfo.value && ['waiting', 'active'].includes(adStatus.value)
);

const formatDuration = seconds => {
  const { key, values } = durationParts(seconds);
  return t(`CONVERSATION.MESSAGING_WINDOW.DURATION.${key}`, values);
};

// In the time zone of who is reading
const formatDate = time =>
  new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
    day: '2-digit',
    month: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  }).format(new Date(time * 1000));

const openText = computed(() =>
  t('CONVERSATION.MESSAGING_WINDOW.OPEN_UNTIL', {
    time: formatDuration(secondsLeft.value),
    date: formatDate(messagingWindow.value.expires_at),
  })
);

const openShortText = computed(() =>
  t('CONVERSATION.MESSAGING_WINDOW.OPEN_UNTIL_SHORT', {
    time: formatDuration(secondsLeft.value),
  })
);

const closedTitle = computed(() =>
  status.value === 'never_opened'
    ? t('CONVERSATION.MESSAGING_WINDOW.NEVER_OPENED')
    : t('CONVERSATION.MESSAGING_WINDOW.EXPIRED', {
        date: formatDate(messagingWindow.value.expires_at),
      })
);

const closedHint = computed(() =>
  status.value === 'never_opened'
    ? t('CONVERSATION.MESSAGING_WINDOW.NEVER_OPENED_HINT')
    : t('CONVERSATION.MESSAGING_WINDOW.EXPIRED_HINT')
);

const adText = computed(() => {
  if (adStatus.value === 'waiting') {
    return t('CONVERSATION.MESSAGING_WINDOW.AD.WAITING');
  }
  const { expires_at: expiresAt, expiry_from_meta: isFromMeta } =
    messagingWindow.value.free_entry_point;
  const values = {
    time: formatDuration(adSecondsLeft.value),
    date: formatDate(expiresAt),
  };
  return isFromMeta
    ? t('CONVERSATION.MESSAGING_WINDOW.AD.ACTIVE_UNTIL', values)
    : t('CONVERSATION.MESSAGING_WINDOW.AD.ACTIVE_UNTIL_ESTIMATED', values);
});
</script>

<template>
  <!-- The wide end padding is the place of the contact button (SidepanelSwitch), which floats over this corner; on a phone that button is hidden -->
  <div
    v-if="!isOpen || showInfo"
    data-test-id="window-notice"
    class="flex flex-col text-xs rounded-lg"
    :class="[
      isOpen ? 'bg-n-slate-3 text-n-slate-12' : 'bg-n-amber-3 text-n-amber-12',
      isCompact
        ? 'gap-1 mx-2 mt-1.5 px-2.5 py-1'
        : 'gap-1.5 mx-2 mt-2 ps-3 pe-14 py-2',
    ]"
  >
    <div
      v-if="isOpen && isCompact"
      data-test-id="window-open"
      :title="openText"
      class="flex items-center min-w-0 gap-1.5"
    >
      <Icon
        icon="i-lucide-clock"
        class="flex-shrink-0 size-3.5"
        :class="isEndingSoon ? 'text-n-amber-11' : 'text-n-teal-11'"
      />
      <span class="font-medium shrink-0">
        {{ $t('CONVERSATION.MESSAGING_WINDOW.OPEN') }}
      </span>
      <span
        class="min-w-0 break-words"
        :class="isEndingSoon ? 'text-n-amber-11' : 'text-n-slate-11'"
      >
        {{ openShortText }}
      </span>
    </div>
    <div
      v-else-if="isOpen"
      data-test-id="window-open"
      class="flex flex-wrap items-center gap-x-1.5 gap-y-0.5"
    >
      <Icon
        icon="i-lucide-clock"
        class="flex-shrink-0 size-3.5"
        :class="isEndingSoon ? 'text-n-amber-11' : 'text-n-teal-11'"
      />
      <span class="font-medium">
        {{ $t('CONVERSATION.MESSAGING_WINDOW.OPEN') }}
      </span>
      <span :class="isEndingSoon ? 'text-n-amber-11' : 'text-n-slate-11'">
        {{ openText }}
      </span>
    </div>
    <div
      v-else
      role="status"
      data-test-id="window-closed"
      class="flex flex-wrap items-center justify-between gap-x-4 gap-y-2"
    >
      <div class="flex flex-col flex-1 gap-0.5 min-w-48">
        <span class="font-medium">{{ closedTitle }}</span>
        <span>
          {{ closedHint }}
          <a
            v-if="policyLink"
            :href="policyLink"
            target="_blank"
            rel="noopener noreferrer nofollow"
            class="text-xs underline text-n-amber-12"
          >
            {{ $t('CONVERSATION.MESSAGING_WINDOW.POLICY_LINK') }}
          </a>
        </span>
      </div>
      <NextButton
        v-if="canPickTemplate"
        xs
        amber
        icon="i-lucide-layout-template"
        class="flex-shrink-0"
        :label="$t('CONVERSATION.MESSAGING_WINDOW.PICK_TEMPLATE')"
        @click="emit('pickTemplate')"
      />
    </div>
    <div
      v-if="showAd"
      data-test-id="window-ad"
      class="flex flex-wrap items-center gap-x-1.5 gap-y-0.5"
    >
      <Icon
        icon="i-lucide-megaphone"
        class="flex-shrink-0 size-3.5 text-n-blue-11"
      />
      <span class="font-medium">
        {{ $t('CONVERSATION.MESSAGING_WINDOW.AD.ACTIVE') }}
      </span>
      <span :class="{ 'text-n-slate-11': isOpen }">{{ adText }}</span>
      <span :class="{ 'text-n-slate-11': isOpen }">
        {{ $t('CONVERSATION.MESSAGING_WINDOW.AD.BILLING_ONLY') }}
      </span>
    </div>
  </div>
</template>
