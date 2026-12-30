<script setup>
import { computed, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'vuex';
import { useElementSize, useMediaQuery } from '@vueuse/core';
import BackButton from '../BackButton.vue';
import InboxName from '../InboxName.vue';
import UnverifiedVisitorBadge from 'dashboard/components-next/Conversation/UnverifiedVisitorBadge.vue';
import MoreActions from './MoreActions.vue';
import Avatar from 'next/avatar/Avatar.vue';
import SLACardLabel from './components/SLACardLabel.vue';
import ConversationCallMenu from './ConversationCallMenu.vue';
import MessagingWindowBadge from './MessagingWindowBadge.vue';
import AiSilenceBadge from 'dashboard/routes/dashboard/crm/alerts/AiSilenceBadge.vue';
import {
  CALL_CONVERSATION_ROUTE,
  isCallLogPath,
} from 'dashboard/routes/dashboard/conversation/helpers/channelHome';
import wootConstants from 'dashboard/constants/globals';
import { conversationListPageURL } from 'dashboard/helper/URLHelper';
import { snoozedReopenTime } from 'dashboard/helper/snoozeHelpers';
import { useInbox } from 'dashboard/composables/useInbox';
import { useSessionVerification } from 'dashboard/composables/useSessionVerification';
import { useNarrowTouchScreen } from 'dashboard/composables/useNarrowTouchScreen';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useAlert } from 'dashboard/composables';
import { useI18n } from 'vue-i18n';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { useAttendanceWindows } from 'dashboard/composables/useAttendanceWindows';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useFunctionKeys } from 'dashboard/composables/useFunctionKeys';
import { useEscapeToLeaveConversation } from 'dashboard/composables/useEscapeToLeaveConversation';
import { isAIAssigneeType } from 'dashboard/helper/agentHelper';
import { isAConversationRoute } from 'dashboard/helper/routeHelpers';
import InternalNameLock from 'dashboard/components-next/Contacts/ContactNames/InternalNameLock.vue';
import { contactDisplayName } from 'dashboard/helper/contactNames';

const props = defineProps({
  chat: {
    type: Object,
    default: () => ({}),
  },
  showBackButton: {
    type: Boolean,
    default: false,
  },
  canPickTemplate: {
    type: Boolean,
    default: false,
  },
  windowPolicyLink: {
    type: String,
    default: '',
  },
});

const emit = defineEmits(['pickTemplate']);

// Below this the full badge would leave too little room for the name of the contact.
const FULL_BADGE_MIN_WIDTH = 600;
const FULL_CALL_MIN_WIDTH = 480;
// Below `xl` the buttons have a line of their own, so they need less width, but the badge,
// the call and the resolve buttons still have to fit there (tablet, narrow window, zoom).
const TWO_LINES_FULL_CALL_MIN_WIDTH = 360;
const TWO_LINES_FULL_RESOLVE_MIN_WIDTH = 290;
const SLA_LABEL_WIDTH = 100;
// The "IA em silêncio" icon and its gap, only while the AI is quiet.
const AI_SILENCE_WIDTH = 40;
// On a small phone (360 px of screen or less) that icon takes the place of the photo, or the
// name would disappear. The name opens the contact panel too.
const PHONE_PHOTO_MIN_WIDTH = 350;

const { t } = useI18n();
const store = useStore();
const route = useRoute();
const router = useRouter();
const { can } = usePolicy();
const conversationHeader = ref(null);
const { width } = useElementSize(conversationHeader);
const { isAnEmailChannel } = useInbox();
// Phone: everything in one line (arrow, photo, name and #, call, resolve, ⋮).
const isCompact = useNarrowTouchScreen();
// From `xl` the name and the buttons share one line: in a narrow column (contact panel
// open) the call button is only its icon, or the name would disappear.
const isOneLine = useMediaQuery('(min-width: 1280px)');
const { uiSettings, updateUISettings } = useUISettings();

// On a phone the floating contact button is hidden: a tap on the photo or the
// name opens the contact panel.
const toggleContactPanel = () => {
  updateUISettings({
    is_contact_sidebar_open: !uiSettings.value.is_contact_sidebar_open,
    is_copilot_panel_open: false,
  });
};

const currentChat = computed(() => store.getters.getSelectedChat);
// Nobody can answer an anonymous caller, so the window means nothing there.
const hasMessagingWindow = computed(
  () =>
    !!currentChat.value.messaging_window && !currentChat.value.anonymous_caller
);
const accountId = computed(() => store.getters.getCurrentAccountId);

const backButtonUrl = computed(() => {
  const {
    params: { inbox_id: inboxId, label, teamId, id: customViewId },
    name,
  } = route;

  // Back to "Ligações" with the same filters, search and page.
  const previousPath = window.history.state?.back;
  if (name === CALL_CONVERSATION_ROUTE && isCallLogPath(previousPath)) {
    return previousPath;
  }

  const conversationTypeMap = {
    conversation_through_mentions: 'mention',
    conversation_through_participating: 'participating',
    conversation_through_unattended: 'unattended',
    conversation_through_whatsapp_window: 'whatsapp_window',
    conversation_through_waiting: 'waiting',
    conversation_through_groups: 'groups',
    [CALL_CONVERSATION_ROUTE]: 'calls',
  };
  return conversationListPageURL({
    accountId: accountId.value,
    inboxId,
    label,
    teamId,
    conversationType: conversationTypeMap[name],
    customViewId,
  });
});

// Escape: back to the list, the same place as the back arrow on a phone.
useEscapeToLeaveConversation(() => {
  if (!isAConversationRoute(route.name)) return;
  router.push(backButtonUrl.value);
});

const { askToTake, isRuleOn } = useAttendanceWindows();

// F2: "Assign to me", as in the conversation actions of the contact panel.
const assignToMe = () => {
  const chat = currentChat.value;
  const me = store.getters.getCurrentUser;
  if (!chat?.id || !me?.id) return;
  const assignee = chat.meta?.assignee;
  const assigneeType = chat.meta?.assignee_type || 'User';
  const hasPerson = assignee && !isAIAssigneeType(assigneeType);
  if (hasPerson && assignee.id === me.id) {
    useAlert(t('KEYBOARD_SHORTCUTS.FUNCTION_KEYS.ALREADY_YOURS'));
    return;
  }
  if (isRuleOn()) {
    askToTake(chat);
    return;
  }
  // Taking it from another person is passing it on: only who may assign.
  if (hasPerson && !can('conversation_assign')) return;
  const agent = {
    account_id: me.account_id,
    availability_status: me.availability_status,
    available_name: me.available_name,
    email: me.email,
    id: me.id,
    name: me.name,
    role: me.role,
    thumbnail: me.avatar_url,
  };
  store.dispatch('setCurrentChatAssignee', {
    conversationId: chat.id,
    assignee: agent,
    assigneeType: 'User',
  });
  store
    .dispatch('assignAgent', {
      conversationId: chat.id,
      agentId: me.id,
      assigneeType: 'User',
    })
    .then(() => useAlert(t('CONVERSATION.CHANGE_AGENT')));
};

useFunctionKeys({ F2: assignToMe });

const { isUnverifiedSession } = useSessionVerification(() => props.chat);

const mailSubject = computed(() => {
  if (!isAnEmailChannel.value) return '';
  return props.chat.additional_attributes?.mail_subject;
});

const currentContact = computed(() =>
  store.getters['contacts/getContact'](props.chat.meta.sender.id)
);

// Internal name, else the name, else the WhatsApp name, else the phone.
const contactName = computed(() => contactDisplayName(currentContact.value));

const isSnoozed = computed(
  () => currentChat.value.status === wootConstants.STATUS_TYPE.SNOOZED
);

const snoozedDisplayText = computed(() => {
  const { snoozed_until: snoozedUntil } = currentChat.value;
  if (snoozedUntil) {
    return `${t('CONVERSATION.HEADER.SNOOZED_UNTIL')} ${snoozedReopenTime(snoozedUntil)}`;
  }
  return t('CONVERSATION.HEADER.SNOOZED_UNTIL_NEXT_REPLY');
});

const inbox = computed(() => {
  const { inbox_id: inboxId } = props.chat;
  return store.getters['inboxes/getInbox'](inboxId);
});

const hasMultipleInboxes = computed(
  () => store.getters['inboxes/getInboxes'].length > 1
);

const hasSlaPolicyId = computed(
  () => props.chat?.applied_sla?.id && !currentContact.value?.blocked
);

const isAiSilent = ref(false);
const roomWidth = computed(
  () => width.value - (isAiSilent.value ? AI_SILENCE_WIDTH : 0)
);
const hasPhonePhoto = computed(
  () =>
    !isAiSilent.value || !width.value || width.value >= PHONE_PHOTO_MIN_WIDTH
);
const buttonsLineWidth = computed(
  () => roomWidth.value - (hasSlaPolicyId.value ? SLA_LABEL_WIDTH : 0)
);
const isCallCompact = computed(() => {
  if (!width.value) return false;
  return isOneLine.value
    ? roomWidth.value < FULL_CALL_MIN_WIDTH
    : buttonsLineWidth.value < TWO_LINES_FULL_CALL_MIN_WIDTH;
});
// The last step: only icons, with snooze and "mark as pending" in the ⋮ menu.
const isResolveCompact = computed(
  () =>
    !isOneLine.value &&
    width.value > 0 &&
    buttonsLineWidth.value < TWO_LINES_FULL_RESOLVE_MIN_WIDTH
);

const copyConversationId = async () => {
  try {
    await copyTextToClipboard(String(props.chat.id));
    useAlert(t('CONVERSATION.HEADER.COPY_ID_SUCCESS'));
  } catch (error) {
    // error
  }
};
</script>

<template>
  <div
    v-if="isCompact"
    ref="conversationHeader"
    data-testid="conversation-header-compact"
    class="flex flex-row items-center gap-1.5 w-full min-w-0 flex-1 px-2 py-1.5 min-h-12"
  >
    <BackButton v-if="showBackButton" :back-url="backButtonUrl" icon-only />
    <button
      v-if="hasPhonePhoto"
      type="button"
      class="shrink-0 p-0 rounded-full"
      :aria-label="$t('CONVERSATION.SIDEBAR.CONTACT')"
      data-testid="conversation-header-avatar"
      @click="toggleContactPanel"
    >
      <Avatar
        :name="currentContact.name || contactName"
        :src="currentContact.thumbnail"
        :size="32"
        :status="currentContact.availability_status"
        hide-offline-status
      />
    </button>
    <div class="flex flex-col items-start flex-1 min-w-0">
      <button
        type="button"
        class="flex items-center max-w-full min-w-0 gap-1 p-0 text-start"
        data-testid="conversation-header-contact"
        @click="toggleContactPanel"
      >
        <span
          class="text-sm font-medium truncate leading-tight text-n-slate-12"
          data-testid="conversation-header-name"
        >
          {{ contactName }}
        </span>
        <InternalNameLock :contact="currentContact" />
        <UnverifiedVisitorBadge v-if="isUnverifiedSession" />
      </button>
      <span
        class="flex items-center max-w-full min-w-0 gap-1 text-xs leading-tight text-n-slate-11"
      >
        <button
          type="button"
          class="shrink-0 !p-0 text-xs text-n-slate-11"
          @click="copyConversationId"
        >
          {{ `#${chat.id}` }}
        </button>
        <template v-if="hasMultipleInboxes">
          <span aria-hidden="true">•</span>
          <InboxName :inbox="inbox" class="!mx-0 min-w-0 truncate" />
        </template>
        <template v-if="mailSubject">
          <span aria-hidden="true">•</span>
          <span class="min-w-0 truncate">{{ mailSubject }}</span>
        </template>
        <template v-if="isSnoozed">
          <span aria-hidden="true">•</span>
          <span class="min-w-0 truncate font-medium text-n-amber-10">
            {{ snoozedDisplayText }}
          </span>
        </template>
      </span>
    </div>
    <div class="flex items-center shrink-0 gap-1 header-actions-wrap">
      <MessagingWindowBadge
        v-if="hasMessagingWindow"
        :key="currentChat.id"
        :conversation="currentChat"
        :can-pick-template="canPickTemplate"
        :policy-link="windowPolicyLink"
        compact
        @pick-template="emit('pickTemplate')"
      />
      <AiSilenceBadge
        :conversation-id="currentChat.id"
        @shown="isAiSilent = $event"
      />
      <ConversationCallMenu
        :conversation="currentChat"
        :inbox="inbox"
        :contact="currentContact"
        compact
      />
      <MoreActions :conversation-id="currentChat.id" compact />
    </div>
  </div>
  <div
    v-else
    ref="conversationHeader"
    class="flex flex-col gap-3 items-center justify-between flex-1 w-full min-w-0 xl:flex-row px-3 pt-3 pb-2 h-24 xl:h-12"
  >
    <div
      class="flex items-center justify-start w-full xl:w-auto max-w-full min-w-0 xl:flex-1"
    >
      <BackButton
        v-if="showBackButton"
        :back-url="backButtonUrl"
        class="me-2"
      />
      <Avatar
        :name="currentContact.name || contactName"
        :src="currentContact.thumbnail"
        :size="32"
        :status="currentContact.availability_status"
        hide-offline-status
      />
      <div class="flex flex-col items-start min-w-0 ms-2 overflow-hidden">
        <div class="flex flex-row items-center max-w-full gap-1 p-0 m-0">
          <span
            class="text-sm font-medium truncate leading-tight text-n-slate-12"
          >
            {{ contactName }}
          </span>
          <InternalNameLock :contact="currentContact" />
          <UnverifiedVisitorBadge v-if="isUnverifiedSession" />
        </div>

        <div
          class="flex items-center max-w-full gap-1 overflow-hidden text-xs conversation--header--actions text-n-slate-11 text-ellipsis whitespace-nowrap"
        >
          <button
            type="button"
            class="truncate shrink-0 text-label-small text-n-slate-11 hover:text-n-slate-12 !p-0 cucursor-pointer"
            @click="copyConversationId"
          >
            {{ `#${chat.id}` }}
          </button>
          <span v-if="hasMultipleInboxes">•</span>
          <InboxName v-if="hasMultipleInboxes" :inbox="inbox" class="!mx-0" />
          <span v-if="mailSubject">•</span>
          <span
            v-if="mailSubject"
            v-tooltip="mailSubject"
            class="flex-1 min-w-16 truncate text-label-small text-n-slate-11"
          >
            {{ mailSubject }}
          </span>
          <span v-if="isSnoozed">•</span>
          <span
            v-if="isSnoozed"
            class="min-w-0 truncate font-medium text-n-amber-10 shrink-0"
          >
            {{ snoozedDisplayText }}
          </span>
        </div>
      </div>
    </div>
    <div
      class="relative flex flex-row items-center justify-start xl:justify-end flex-shrink-0 gap-2 w-full xl:w-auto header-actions-wrap"
    >
      <SLACardLabel
        v-if="hasSlaPolicyId"
        :chat="chat"
        show-extended-info
        :parent-width="width"
        class="hidden md:flex"
      />
      <MessagingWindowBadge
        v-if="hasMessagingWindow"
        :key="currentChat.id"
        :conversation="currentChat"
        :can-pick-template="canPickTemplate"
        :policy-link="windowPolicyLink"
        :compact="roomWidth < FULL_BADGE_MIN_WIDTH"
        @pick-template="emit('pickTemplate')"
      />
      <AiSilenceBadge
        :conversation-id="currentChat.id"
        @shown="isAiSilent = $event"
      />
      <ConversationCallMenu
        :conversation="currentChat"
        :inbox="inbox"
        :contact="currentContact"
        :icon-only="isCallCompact"
      />
      <MoreActions
        :conversation-id="currentChat.id"
        :compact="isResolveCompact"
      />
    </div>
  </div>
</template>
