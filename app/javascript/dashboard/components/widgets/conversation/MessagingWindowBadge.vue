<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import {
  ENDING_SOON_SECONDS,
  durationParts,
  shortDurationParts,
  useMessagingWindow,
} from 'dashboard/composables/useMessagingWindow';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Popover from 'dashboard/components-next/popover/Popover.vue';

// The WhatsApp service window in the conversation header: a short badge beside the call
// button. The details, and the way to answer when it is closed, open in a small box.
const props = defineProps({
  conversation: { type: Object, required: true },
  canPickTemplate: { type: Boolean, default: false },
  policyLink: { type: String, default: '' },
  // Little room in the header (phone, narrow column): shorter text, no icon.
  compact: { type: Boolean, default: false },
});

const emit = defineEmits(['pickTemplate']);

const { t, locale } = useI18n();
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
const isAmber = computed(
  () => !isOpen.value || secondsLeft.value <= ENDING_SOON_SECONDS
);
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

const badgeText = computed(() => {
  if (isOpen.value) {
    const { key, values } = shortDurationParts(secondsLeft.value);
    return t(`CONVERSATION.MESSAGING_WINDOW.SHORT_DURATION.${key}`, values);
  }
  return props.compact
    ? t('CONVERSATION.MESSAGING_WINDOW.CLOSED_SHORT')
    : t('CONVERSATION.MESSAGING_WINDOW.CLOSED');
});

const title = computed(() => {
  if (isOpen.value) return t('CONVERSATION.MESSAGING_WINDOW.OPEN');
  if (status.value === 'never_opened') {
    return t('CONVERSATION.MESSAGING_WINDOW.NEVER_OPENED');
  }
  return t('CONVERSATION.MESSAGING_WINDOW.EXPIRED', {
    date: formatDate(messagingWindow.value.expires_at),
  });
});

const description = computed(() => {
  if (isOpen.value) {
    return t('CONVERSATION.MESSAGING_WINDOW.OPEN_UNTIL', {
      time: formatDuration(secondsLeft.value),
      date: formatDate(messagingWindow.value.expires_at),
    });
  }
  return status.value === 'never_opened'
    ? t('CONVERSATION.MESSAGING_WINDOW.NEVER_OPENED_HINT')
    : t('CONVERSATION.MESSAGING_WINDOW.EXPIRED_HINT');
});

const summary = computed(() =>
  isOpen.value ? `${title.value}. ${description.value}` : title.value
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

const badgeRef = ref(null);
const boxRef = ref(null);

// The box is drawn at the end of the page, far from the badge for who uses the keyboard:
// the focus goes into it and comes back when it closes.
const focusBox = async () => {
  await nextTick();
  boxRef.value?.focus({ preventScroll: true });
};
const returnFocus = () => {
  if (boxRef.value?.contains(document.activeElement)) badgeRef.value?.focus();
};

const pickTemplate = hide => {
  hide();
  emit('pickTemplate');
};
</script>

<template>
  <div class="contents">
    <span role="status" class="sr-only">{{ isOpen ? '' : title }}</span>
    <Popover
      v-if="!isOpen || showInfo"
      class="shrink-0"
      @show="focusBox"
      @hide="returnFocus"
    >
      <template #default="{ isOpen: isBoxOpen }">
        <button
          ref="badgeRef"
          v-tooltip.bottom="isBoxOpen ? '' : summary"
          type="button"
          data-test-id="window-badge"
          class="inline-flex items-center h-8 gap-1.5 text-xs font-medium rounded-lg whitespace-nowrap tabular-nums"
          :class="[
            compact ? 'px-1.5' : 'px-2.5',
            isAmber
              ? 'bg-n-amber-3 text-n-amber-11 hover:bg-n-amber-4'
              : 'bg-n-alpha-2 text-n-slate-11 hover:bg-n-alpha-3',
          ]"
          aria-haspopup="dialog"
          :aria-expanded="isBoxOpen"
          :aria-label="`${badgeText}. ${summary}`"
        >
          <Icon
            v-if="!compact"
            icon="i-lucide-clock"
            class="shrink-0 size-3.5"
            :class="{ 'text-n-teal-11': !isAmber }"
          />
          {{ badgeText }}
        </button>
      </template>
      <template #content="{ hide }">
        <div
          ref="boxRef"
          role="dialog"
          tabindex="-1"
          :aria-label="title"
          data-test-id="window-details"
          class="flex flex-col w-full gap-3 p-4 text-xs leading-5 md:w-80 text-start text-n-slate-11 focus:outline-none"
        >
          <div class="flex flex-col gap-1">
            <span
              class="font-medium"
              :class="isAmber ? 'text-n-amber-11' : 'text-n-slate-12'"
            >
              {{ title }}
            </span>
            <span>
              {{ description }}
              <a
                v-if="!isOpen && policyLink"
                :href="policyLink"
                target="_blank"
                rel="noopener noreferrer nofollow"
                class="text-xs underline text-n-slate-12"
              >
                {{ $t('CONVERSATION.MESSAGING_WINDOW.POLICY_LINK') }}
              </a>
            </span>
          </div>
          <div
            v-if="showAd"
            data-test-id="window-ad"
            class="flex flex-col gap-1 pt-3 border-t border-n-weak"
          >
            <span class="flex items-center gap-1.5 font-medium text-n-slate-12">
              <Icon
                icon="i-lucide-megaphone"
                class="shrink-0 size-3.5 text-n-blue-11"
              />
              {{ $t('CONVERSATION.MESSAGING_WINDOW.AD.ACTIVE') }}
            </span>
            <span>
              {{ adText }}.
              {{ $t('CONVERSATION.MESSAGING_WINDOW.AD.BILLING_ONLY') }}
            </span>
          </div>
          <NextButton
            v-if="!isOpen && canPickTemplate"
            sm
            amber
            icon="i-lucide-layout-template"
            class="self-start"
            data-test-id="window-pick-template"
            :label="$t('CONVERSATION.MESSAGING_WINDOW.PICK_TEMPLATE')"
            @click="pickTemplate(hide)"
          />
        </div>
      </template>
    </Popover>
  </div>
</template>
