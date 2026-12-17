<script setup>
import { computed, ref, onBeforeMount } from 'vue';
import { useI18n } from 'vue-i18n';
import { onClickOutside } from '@vueuse/core';
import { dynamicTime, shortTimestamp } from 'shared/helpers/timeHelper';
import { getInboxIconByType } from 'dashboard/helper/inbox';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';
import {
  snoozedReopenTimeToTimestamp,
  shortenSnoozeTime,
} from 'dashboard/helper/snoozeHelpers';
import {
  isEmailNotification,
  reasonBadgeOf,
} from 'dashboard/routes/dashboard/inbox/helpers/inboxFilters';

import Icon from 'dashboard/components-next/icon/Icon.vue';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import CardPriorityIcon from 'dashboard/components-next/Conversation/ConversationCard/CardPriorityIcon.vue';
import SLACardLabel from 'dashboard/components-next/Conversation/ConversationCard/SLACardLabel.vue';
import InboxContextMenu from 'dashboard/routes/dashboard/inbox/components/InboxContextMenu.vue';

const props = defineProps({
  inboxItem: { type: Object, default: () => ({}) },
  stateInbox: { type: Object, default: () => ({}) },
  accountLabels: { type: Array, default: () => [] },
  isFocused: { type: Boolean, default: false },
  // Selection for bulk actions: the checkbox takes the avatar place while
  // something is selected, and on hover with a mouse.
  selectionMode: { type: Boolean, default: false },
  isSelected: { type: Boolean, default: false },
});

const emit = defineEmits([
  'click',
  'contextMenuOpen',
  'contextMenuClose',
  'markNotificationAsRead',
  'markNotificationAsUnRead',
  'deleteNotification',
  'snoozeNotification',
  'toggleSelect',
]);

const MAX_LABELS = 2;
const STATUS_ICONS = {
  open: 'i-lucide-circle-dot',
  resolved: 'i-lucide-circle-check',
  pending: 'i-lucide-circle-dashed',
  snoozed: 'i-lucide-alarm-clock',
};

const exactTimestamp = useExactTimestamp();
const { t } = useI18n();

const isContextMenuOpen = ref(false);
const contextMenuPosition = ref({ x: null, y: null });
const slaCardLabel = ref(null);

const primaryActor = computed(() => props.inboxItem?.primaryActor);
const isAvailable = computed(
  () => props.inboxItem?.available !== false && !!primaryActor.value
);
const contact = computed(() => primaryActor.value?.meta?.sender || {});
const isUnread = computed(() => !props.inboxItem?.readAt);
const isEmail = computed(() => isEmailNotification(props.inboxItem));

const title = computed(() => {
  if (!isAvailable.value) return t('INBOX.LIST.CONVERSATION_UNAVAILABLE');
  return contact.value.name || t('INBOX.CARD.NO_NAME');
});

const emailSubject = computed(() => {
  if (!isAvailable.value || !isEmail.value) return '';
  return (
    primaryActor.value?.additionalAttributes?.mailSubject ||
    t('INBOX.CARD.NO_SUBJECT')
  );
});

// "Sender: message" from the notification; the sender gets emphasis.
const messageParts = computed(() => {
  if (!isAvailable.value) return { senderLabel: '', message: '' };

  const body = props.inboxItem?.pushMessageBody || '';
  if (body.startsWith(': ')) return { senderLabel: '', message: body.slice(2) };

  const match = body.match(/^[^:]+:/);
  const senderLabel = match ? match[0] : '';
  const message = body.slice(senderLabel.length);
  // The contact is already the card title: no need to repeat the name.
  if (senderLabel.slice(0, -1).trim() === contact.value.name) {
    return { senderLabel: '', message: message.trim() };
  }
  return { senderLabel, message };
});

const hasPreview = computed(
  () => !!(messageParts.value.senderLabel || messageParts.value.message.trim())
);

const reasonBadge = computed(() => {
  if (!isAvailable.value) return null;
  const badge = reasonBadgeOf(props.inboxItem);
  if (!badge) return null;
  return {
    ...badge,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    text: t(`INBOX.REASON_BADGE.${badge.key.toUpperCase()}`, {
      name: badge.name,
    }),
  };
});

const conversationLabels = computed(() => {
  const titles = new Set(primaryActor.value?.labels || []);
  return props.accountLabels.filter(label => titles.has(label.title));
});
const visibleLabels = computed(() =>
  conversationLabels.value.slice(0, MAX_LABELS)
);
const hiddenLabelCount = computed(
  () => conversationLabels.value.length - visibleLabels.value.length
);

// "Open" is the normal state: the stacked card leaves it out, the wide row
// (status column) shows it.
const statusColumn = computed(() => {
  const status = primaryActor.value?.status;
  if (!STATUS_ICONS[status]) return null;
  return {
    icon: STATUS_ICONS[status],
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    text: t(`INBOX.CARD.STATUS.${status.toUpperCase()}`),
  };
});
const conversationStatus = computed(() =>
  primaryActor.value?.status === 'open' ? null : statusColumn.value
);

const inboxInfo = computed(() => {
  const inbox = props.stateInbox || {};
  if (!isAvailable.value || !inbox.name) return null;
  return {
    name: inbox.name,
    icon: getInboxIconByType(inbox.channelType, inbox.medium, 'line'),
  };
});

const assigneeName = computed(
  () => primaryActor.value?.meta?.assignee?.name || ''
);
const assigneeText = computed(
  () => assigneeName.value || t('INBOX.CARD.NO_ASSIGNEE')
);

const hasSlaThreshold = computed(() => {
  return slaCardLabel.value?.hasSlaThreshold && primaryActor.value?.slaPolicyId;
});

const lastActivityAt = computed(() => {
  const timestamp = props.inboxItem?.lastActivityAt;
  return timestamp ? shortTimestamp(dynamicTime(timestamp)) : '';
});

const snoozedUntilTime = computed(() => {
  const { snoozedUntil } = props.inboxItem;
  if (!snoozedUntil) return null;
  return shortenSnoozeTime(
    dynamicTime(snoozedReopenTimeToTimestamp(snoozedUntil))
  );
});

const hasLastSnoozed = computed(() => props.inboxItem?.meta?.lastSnoozedAt);

const snoozedText = computed(() => {
  if (!snoozedUntilTime.value && !hasLastSnoozed.value) return '';
  return !hasLastSnoozed.value
    ? t('INBOX.TYPES_NEXT.SNOOZED_UNTIL', {
        time: shortTimestamp(snoozedUntilTime.value),
      })
    : t('INBOX.TYPES_NEXT.SNOOZED_ENDS');
});

// Footer of the stacked card. From xl on, labels and status move to their
// own columns; inbox and assignee show in the footer only between md and xl.
const footerClass = computed(() => {
  if (!isAvailable.value) return 'hidden';
  if (
    snoozedText.value ||
    reasonBadge.value ||
    primaryActor.value?.priority ||
    primaryActor.value?.slaPolicyId
  ) {
    return 'flex';
  }
  if (conversationLabels.value.length || conversationStatus.value) {
    return 'flex xl:hidden';
  }
  return 'hidden md:flex xl:hidden';
});

const readToggle = computed(() =>
  isUnread.value
    ? {
        key: 'mark_as_read',
        icon: 'i-lucide-mail-open',
        label: t('INBOX.MENU_ITEM.MARK_AS_READ'),
      }
    : {
        key: 'mark_as_unread',
        icon: 'i-lucide-mail',
        label: t('INBOX.MENU_ITEM.MARK_AS_UNREAD'),
      }
);

const menuItems = computed(() => {
  const deleteItem = {
    key: 'delete',
    icon: 'delete',
    label: t('INBOX.MENU_ITEM.DELETE'),
  };
  if (!isAvailable.value) return [deleteItem];

  return [
    {
      key: readToggle.value.key,
      icon: isUnread.value ? 'mail' : 'mail-unread',
      label: readToggle.value.label,
    },
    { key: 'snooze', icon: 'snooze', label: t('INBOX.MENU_ITEM.SNOOZE') },
    deleteItem,
  ];
});

// --- Swipe on touch screens -------------------------------------------------
// Dragging the card to the left shows "read/unread", "snooze" and "delete";
// dragging back, a tap on the card or a tap elsewhere closes it. Only touch and
// pen move the card: the mouse keeps the hover buttons. Vertical moves stay
// with the page scroll (touch-action: pan-y).
const SWIPE_ACTION_WIDTH = 72;
const SWIPE_START = 10;
const cardRoot = ref(null);
const swipeOffset = ref(0);
const isDragging = ref(false);
const swipe = { startX: 0, startY: 0, startOffset: 0, axis: null, id: null };
let ignoreNextClick = false;

const swipeActionCount = computed(() => (isAvailable.value ? 3 : 1));
const swipeWidth = computed(() => swipeActionCount.value * SWIPE_ACTION_WIDTH);
const isSwipeOpen = computed(() => swipeOffset.value !== 0);

const closeSwipe = () => {
  swipeOffset.value = 0;
};

const onPointerDown = event => {
  if (event.pointerType === 'mouse' || props.selectionMode) return;
  swipe.startX = event.clientX;
  swipe.startY = event.clientY;
  swipe.startOffset = swipeOffset.value;
  swipe.axis = null;
  swipe.id = event.pointerId;
};

const onPointerMove = event => {
  if (swipe.id !== event.pointerId) return;
  const dx = event.clientX - swipe.startX;
  const dy = event.clientY - swipe.startY;
  if (!swipe.axis) {
    if (Math.abs(dx) < SWIPE_START && Math.abs(dy) < SWIPE_START) return;
    swipe.axis = Math.abs(dx) > Math.abs(dy) ? 'x' : 'y';
    if (swipe.axis === 'x') {
      isDragging.value = true;
      try {
        event.currentTarget?.setPointerCapture?.(event.pointerId);
      } catch {
        // The pointer may already be gone; the drag still works without it.
      }
    }
  }
  if (swipe.axis !== 'x') return;
  const next = swipe.startOffset + dx;
  swipeOffset.value = Math.min(0, Math.max(-swipeWidth.value, next));
};

const onPointerEnd = event => {
  if (swipe.id !== event.pointerId) return;
  if (swipe.axis === 'x') {
    ignoreNextClick = true;
    swipeOffset.value =
      swipeOffset.value < -swipeWidth.value / 2 ? -swipeWidth.value : 0;
  }
  isDragging.value = false;
  swipe.id = null;
  swipe.axis = null;
};

onClickOutside(cardRoot, () => {
  if (isSwipeOpen.value) closeSwipe();
});

const handleAction = key => {
  closeSwipe();
  const actions = {
    mark_as_read: () => emit('markNotificationAsRead', props.inboxItem),
    mark_as_unread: () => emit('markNotificationAsUnRead', props.inboxItem),
    snooze: () => emit('snoozeNotification', props.inboxItem),
    delete: () => emit('deleteNotification', props.inboxItem),
  };
  actions[key]?.();
};

const contextMenuActions = {
  close: () => {
    isContextMenuOpen.value = false;
    contextMenuPosition.value = { x: null, y: null };
    emit('contextMenuClose');
  },
  open: e => {
    e.preventDefault();
    contextMenuPosition.value = {
      x: e.pageX || e.clientX,
      y: e.pageY || e.clientY,
    };
    isContextMenuOpen.value = true;
    emit('contextMenuOpen');
  },
};

// While selecting, a tap on the card selects it instead of opening it.
const onCardClick = () => {
  if (ignoreNextClick) {
    ignoreNextClick = false;
    return;
  }
  if (isSwipeOpen.value) {
    closeSwipe();
    return;
  }
  if (props.selectionMode) emit('toggleSelect', props.inboxItem);
  else if (isAvailable.value) emit('click');
};

onBeforeMount(contextMenuActions.close);
</script>

<template>
  <div
    ref="cardRoot"
    role="button"
    class="relative w-full min-w-0 overflow-hidden transition-colors duration-150 group"
    :class="{
      'cursor-pointer': isAvailable || selectionMode,
      'ring-1 ring-inset ring-n-brand rounded-lg': isFocused,
      'bg-n-brand/5': isSelected,
    }"
    :data-unread="isUnread"
    :data-swipe-open="isSwipeOpen"
    @contextmenu="contextMenuActions.open($event)"
    @click="onCardClick"
  >
    <div
      v-if="isSwipeOpen || isDragging"
      class="absolute inset-y-0 right-0 flex inbox-card-swipe-actions"
      :style="{ width: `${swipeWidth}px` }"
      @click.stop
    >
      <button
        v-if="isAvailable"
        type="button"
        class="flex flex-col items-center justify-center flex-1 min-w-0 gap-1 px-1 text-xs font-medium text-white bg-n-blue-9"
        :aria-label="readToggle.label"
        :data-swipe-action="readToggle.key"
        @click="handleAction(readToggle.key)"
      >
        <Icon :icon="readToggle.icon" class="flex-shrink-0 size-5" />
        <span class="text-center break-words">
          {{ isUnread ? $t('INBOX.SWIPE.READ') : $t('INBOX.SWIPE.UNREAD') }}
        </span>
      </button>
      <button
        v-if="isAvailable"
        type="button"
        class="flex flex-col items-center justify-center flex-1 min-w-0 gap-1 px-1 text-xs font-medium bg-n-amber-9 text-n-amber-12 dark:text-n-amber-3"
        :aria-label="$t('INBOX.MENU_ITEM.SNOOZE')"
        data-swipe-action="snooze"
        @click="handleAction('snooze')"
      >
        <Icon icon="i-lucide-alarm-clock" class="flex-shrink-0 size-5" />
        <span class="text-center break-words">
          {{ $t('INBOX.SWIPE.SNOOZE') }}
        </span>
      </button>
      <button
        type="button"
        class="flex flex-col items-center justify-center flex-1 min-w-0 gap-1 px-1 text-xs font-medium text-white bg-n-ruby-9"
        :aria-label="$t('INBOX.MENU_ITEM.DELETE')"
        data-swipe-action="delete"
        @click="handleAction('delete')"
      >
        <Icon icon="i-lucide-trash-2" class="flex-shrink-0 size-5" />
        <span class="text-center break-words">
          {{ $t('INBOX.SWIPE.DELETE') }}
        </span>
      </button>
    </div>
    <div
      class="relative flex w-full min-w-0 gap-3 p-3 touch-pan-y inbox-card-body"
      :class="{
        'transition-transform duration-200 ease-out': !isDragging,
        'bg-n-surface-1': isSwipeOpen || isDragging,
      }"
      :style="
        swipeOffset ? { transform: `translateX(${swipeOffset}px)` } : undefined
      "
      @pointerdown="onPointerDown"
      @pointermove="onPointerMove"
      @pointerup="onPointerEnd"
      @pointercancel="onPointerEnd"
    >
      <div class="relative flex-shrink-0 size-8">
        <Avatar
          :name="contact.name || ''"
          :src="contact.thumbnail"
          :size="32"
          :inbox="isAvailable ? stateInbox : null"
          rounded-full
          hide-offline-status
          :class="selectionMode ? 'invisible' : 'lg:group-hover:invisible'"
        />
        <label
          class="absolute inset-0 items-center justify-center cursor-pointer inbox-card-select"
          :class="selectionMode ? 'flex' : 'hidden lg:group-hover:flex'"
          @click.stop
        >
          <Checkbox
            :model-value="isSelected"
            @change="emit('toggleSelect', inboxItem)"
          />
          <span class="sr-only">
            {{ $t('INBOX.BULK.SELECT_ITEM', { name: title }) }}
          </span>
        </label>
      </div>
      <div class="flex flex-col flex-1 min-w-0 gap-0.5">
        <div class="flex items-start gap-2">
          <span
            class="flex-1 min-w-0 text-sm break-words inbox-card-title"
            :class="
              isUnread
                ? 'font-semibold text-n-slate-12'
                : 'font-medium text-n-slate-11'
            "
          >
            {{ title }}
          </span>
          <span
            v-if="lastActivityAt"
            v-tooltip.top="{
              content: exactTimestamp(inboxItem?.lastActivityAt),
              delay: { show: 500, hide: 0 },
            }"
            class="flex-shrink-0 text-xs leading-5 xl:hidden"
            :class="isUnread ? 'text-n-slate-12' : 'text-n-slate-10'"
          >
            {{ lastActivityAt }}
          </span>
          <span
            v-if="isUnread"
            class="flex-shrink-0 mt-1.5 rounded-full size-2 bg-n-brand unread-dot xl:hidden"
            :aria-label="$t('INBOX.CARD.UNREAD')"
          />
        </div>
        <p
          v-if="emailSubject"
          class="mb-0 text-sm break-words line-clamp-2 inbox-card-subject"
          :class="isUnread ? 'text-n-slate-12' : 'text-n-slate-11'"
        >
          {{ emailSubject }}
        </p>
        <p
          v-if="hasPreview"
          class="mb-0 text-sm break-words line-clamp-2 text-n-slate-11 inbox-card-preview"
        >
          <span
            v-if="messageParts.senderLabel"
            class="font-medium"
            :class="isUnread ? 'text-n-slate-12' : 'text-n-slate-11'"
          >
            {{ messageParts.senderLabel }}
          </span>
          <span>{{ messageParts.message }}</span>
        </p>
        <div
          class="flex-wrap items-center min-w-0 mt-1 gap-x-2 gap-y-1 inbox-card-footer"
          :class="footerClass"
        >
          <span
            v-if="inboxInfo"
            class="items-center hidden min-w-0 gap-1 text-xs md:inline-flex xl:hidden text-n-slate-11"
            data-card-info="inbox"
          >
            <Icon :icon="inboxInfo.icon" class="flex-shrink-0 size-3.5" />
            <span class="break-words">{{ inboxInfo.name }}</span>
          </span>
          <span
            v-if="isAvailable"
            class="items-center hidden min-w-0 gap-1 text-xs md:inline-flex xl:hidden text-n-slate-11"
            data-card-info="assignee"
          >
            <Icon icon="i-lucide-user-round" class="flex-shrink-0 size-3.5" />
            <span class="break-words">{{ assigneeText }}</span>
          </span>
          <span
            v-if="snoozedText"
            class="inline-flex items-center min-w-0 gap-1 text-xs font-medium text-n-slate-11"
          >
            <Icon
              :icon="
                hasLastSnoozed
                  ? 'i-lucide-alarm-clock-off'
                  : 'i-lucide-alarm-clock-plus'
              "
              class="flex-shrink-0 size-3.5"
            />
            <span class="break-words">{{ snoozedText }}</span>
          </span>
          <span
            v-if="reasonBadge"
            class="inline-flex items-center min-w-0 gap-1 px-1.5 py-0.5 text-xs font-medium rounded-md bg-n-alpha-2 reason-badge"
            :class="reasonBadge.color"
          >
            <Icon :icon="reasonBadge.icon" class="flex-shrink-0 size-3.5" />
            <span class="break-words">{{ reasonBadge.text }}</span>
          </span>
          <span
            v-for="label in visibleLabels"
            :key="label.id"
            class="inline-flex items-center min-w-0 gap-1 text-xs xl:hidden text-n-slate-11"
          >
            <span
              class="flex-shrink-0 rounded-sm size-2"
              :style="{ backgroundColor: label.color }"
            />
            <span class="break-words">{{ label.title }}</span>
          </span>
          <span
            v-if="hiddenLabelCount"
            class="text-xs xl:hidden text-n-slate-10"
          >
            {{ $t('INBOX.CARD.MORE_LABELS', { count: hiddenLabelCount }) }}
          </span>
          <span
            v-if="conversationStatus"
            class="inline-flex items-center gap-1 text-xs xl:hidden text-n-slate-11"
          >
            <Icon
              :icon="conversationStatus.icon"
              class="flex-shrink-0 size-3.5"
            />
            <span>{{ conversationStatus.text }}</span>
          </span>
          <CardPriorityIcon
            v-if="primaryActor?.priority"
            :priority="primaryActor?.priority"
            class="[&>svg]:size-4"
          />
          <SLACardLabel
            v-show="hasSlaThreshold"
            ref="slaCardLabel"
            :conversation="primaryActor"
            class="[&>span]:text-xs"
          />
        </div>
      </div>
      <div
        v-if="isAvailable"
        class="items-start flex-shrink-0 hidden gap-4 text-xs xl:flex text-n-slate-11 inbox-card-columns"
      >
        <span
          class="flex items-center min-w-0 gap-1.5 w-40 2xl:w-48"
          data-card-column="inbox"
        >
          <Icon
            v-if="inboxInfo"
            :icon="inboxInfo.icon"
            class="flex-shrink-0 size-3.5"
          />
          <span class="min-w-0 break-words">{{ inboxInfo?.name || '–' }}</span>
        </span>
        <span
          class="flex items-center min-w-0 gap-1.5 w-36 2xl:w-44"
          data-card-column="assignee"
        >
          <Avatar
            v-if="assigneeName"
            :name="assigneeName"
            :src="primaryActor?.meta?.assignee?.thumbnail || ''"
            :size="16"
            rounded-full
            hide-offline-status
            class="flex-shrink-0"
          />
          <Icon
            v-else
            icon="i-lucide-user-round-x"
            class="flex-shrink-0 size-3.5 text-n-slate-10"
          />
          <span
            class="min-w-0 break-words"
            :class="{ 'text-n-slate-10': !assigneeName }"
          >
            {{ assigneeText }}
          </span>
        </span>
        <span
          class="flex flex-wrap items-center min-w-0 w-48 gap-x-2 gap-y-1 2xl:w-56"
          data-card-column="status"
        >
          <span
            v-if="statusColumn"
            class="inline-flex items-center gap-1 font-medium"
          >
            <Icon :icon="statusColumn.icon" class="flex-shrink-0 size-3.5" />
            <span>{{ statusColumn.text }}</span>
          </span>
          <span
            v-for="label in visibleLabels"
            :key="label.id"
            class="inline-flex items-center min-w-0 gap-1"
          >
            <span
              class="flex-shrink-0 rounded-sm size-2"
              :style="{ backgroundColor: label.color }"
            />
            <span class="break-words">{{ label.title }}</span>
          </span>
          <span v-if="hiddenLabelCount" class="text-n-slate-10">
            {{ $t('INBOX.CARD.MORE_LABELS', { count: hiddenLabelCount }) }}
          </span>
        </span>
        <span
          v-tooltip.top="{
            content: exactTimestamp(inboxItem?.lastActivityAt),
            delay: { show: 500, hide: 0 },
          }"
          class="inline-flex items-center justify-end w-24 gap-1.5 lg:group-hover:invisible lg:group-focus-within:invisible"
          :class="isUnread ? 'font-medium text-n-slate-12' : 'text-n-slate-10'"
          data-card-column="time"
        >
          {{ lastActivityAt }}
          <span
            v-if="isUnread"
            role="img"
            class="flex-shrink-0 rounded-full size-2 bg-n-brand"
            :aria-label="$t('INBOX.CARD.UNREAD')"
          />
        </span>
      </div>
      <div
        class="absolute items-center hidden gap-0.5 p-0.5 rounded-lg shadow-sm top-2 ltr:right-2 rtl:left-2 xl:top-1/2 xl:-translate-y-1/2 bg-n-solid-2 outline outline-1 outline-n-container lg:group-hover:flex lg:group-focus-within:flex inbox-card-actions"
        @click.stop
      >
        <button
          v-if="isAvailable"
          v-tooltip.top="readToggle.label"
          type="button"
          class="flex items-center justify-center p-0 rounded-md size-7 text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12"
          :aria-label="readToggle.label"
          :data-action="readToggle.key"
          @click="handleAction(readToggle.key)"
        >
          <Icon :icon="readToggle.icon" class="size-4" />
        </button>
        <button
          v-if="isAvailable"
          v-tooltip.top="$t('INBOX.MENU_ITEM.SNOOZE')"
          type="button"
          class="flex items-center justify-center p-0 rounded-md size-7 text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12"
          :aria-label="$t('INBOX.MENU_ITEM.SNOOZE')"
          data-action="snooze"
          @click="handleAction('snooze')"
        >
          <Icon icon="i-lucide-alarm-clock" class="size-4" />
        </button>
        <button
          v-tooltip.top="$t('INBOX.MENU_ITEM.DELETE')"
          type="button"
          class="flex items-center justify-center p-0 rounded-md size-7 text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-ruby-11"
          :aria-label="$t('INBOX.MENU_ITEM.DELETE')"
          data-action="delete"
          @click="handleAction('delete')"
        >
          <Icon icon="i-lucide-trash-2" class="size-4" />
        </button>
      </div>
    </div>
    <InboxContextMenu
      v-if="isContextMenuOpen"
      :context-menu-position="contextMenuPosition"
      :menu-items="menuItems"
      @close="contextMenuActions.close"
      @select-action="handleAction"
    />
  </div>
</template>
