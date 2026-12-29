<script setup>
import { computed, ref, watch } from 'vue';
import { getLastMessage } from 'dashboard/helper/conversationHelper';
import Avatar from 'next/avatar/Avatar.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import MessagePreview from './MessagePreview.vue';
import InboxName from '../InboxName.vue';
import TimeAgo from 'dashboard/components/ui/TimeAgo.vue';
import CardLabels from './conversationCardComponents/CardLabels.vue';
import CardPriorityIcon from 'dashboard/components-next/Conversation/ConversationCard/CardPriorityIcon.vue';
import UnreadBadge from 'dashboard/components-next/Conversation/ConversationCard/UnreadBadge.vue';
import SLACardLabel from './components/SLACardLabel.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import { useMapGetter } from 'dashboard/composables/store';
import { usePendingRule } from 'dashboard/composables/usePendingRule';
import { aiActivityText } from 'dashboard/helper/conversationLiveStatus';
import InternalNameLock from 'dashboard/components-next/Contacts/ContactNames/InternalNameLock.vue';
import { contactDisplayName } from 'dashboard/helper/contactNames';

const props = defineProps({
  chat: { type: Object, required: true },
  currentContact: { type: Object, required: true },
  assignee: { type: Object, default: () => ({}) },
  inbox: { type: Object, default: () => ({}) },
  selected: { type: Boolean, default: false },
  isActiveChat: { type: Boolean, default: false },
  showAssignee: { type: Boolean, default: false },
  showInboxName: { type: Boolean, default: false },
  hideThumbnail: { type: Boolean, default: false },
  compact: { type: Boolean, default: false },
  // The list shows every status together ("Todas"): each card says its own.
  showStatus: { type: Boolean, default: false },
  showId: { type: Boolean, default: false },
});

const emit = defineEmits([
  'click',
  'contextmenu',
  'selectConversation',
  'deSelectConversation',
]);

// Internal name, else the name, else the WhatsApp name, else the phone.
const contactName = computed(() => contactDisplayName(props.currentContact));

const hovered = ref(false);

const STATUS_BADGES = {
  open: { text: 'INBOX.CARD.STATUS.OPEN', color: 'bg-n-blue-3 text-n-blue-11' },
  pending: {
    text: 'INBOX.CARD.STATUS.PENDING',
    color: 'bg-n-slate-3 text-n-slate-11',
  },
  snoozed: {
    text: 'INBOX.CARD.STATUS.SNOOZED',
    color: 'bg-n-iris-3 text-n-iris-11',
  },
  resolved: {
    text: 'INBOX.CARD.STATUS.RESOLVED',
    color: 'bg-n-teal-3 text-n-teal-11',
  },
};
const NEEDS_PERSON_COLOR = 'bg-n-amber-3 text-n-amber-11';

// Under "Conversa nova nasce pendente" the list shows open and pending together,
// so the pending ones have their badge there too.
const { waitsToBeTaken } = usePendingRule();
const statusBadge = computed(() => {
  const { status, needs_person: needsPerson } = props.chat;
  if (!props.showStatus && !waitsToBeTaken(props.chat)) return null;
  const badge = STATUS_BADGES[status];
  return badge && status === 'pending' && needsPerson
    ? { ...badge, color: NEEDS_PERSON_COLOR }
    : badge;
});

// While the AI answers, the preview line says so (the store drops it at expires_at).
const aiActivityOf = useMapGetter('conversationLiveStatus/getAiActivity');
const aiActivityLine = computed(() =>
  aiActivityText(aiActivityOf.value?.(props.chat.id), { list: true })
);

const unreadCount = computed(() => props.chat.unread_count);
const hasUnread = computed(() => unreadCount.value > 0);
const lastMessageInChat = computed(() => getLastMessage(props.chat));

const hasAssigneeName = computed(
  () => props.showAssignee && Boolean(props.assignee.name)
);

const showMetaSection = computed(() => {
  return (
    props.showId ||
    props.showInboxName ||
    statusBadge.value ||
    hasAssigneeName.value ||
    props.chat.priority
  );
});

const isAIAssignee = computed(() =>
  ['AgentBot', 'Captain::Assistant'].includes(props.chat?.meta?.assignee_type)
);

// "Também atendem": the people who answer next to the assigned agent.
const coAssignees = computed(() =>
  isAIAssignee.value ? [] : props.chat?.meta?.co_assignees || []
);
const coAssigneeNames = computed(() =>
  coAssignees.value.map(person => person.name).join(', ')
);

const hasSlaPolicyId = computed(
  () => props.chat?.applied_sla?.id && !props.currentContact?.blocked
);

const showLabelsSection = computed(() => {
  return props.chat.labels?.length > 0 || hasSlaPolicyId.value;
});

const messagePreviewClass = computed(() => {
  return [
    hasUnread.value ? 'font-medium text-n-slate-12' : 'text-n-slate-11',
    !props.compact && hasUnread.value ? 'ltr:pr-4 rtl:pl-4' : '',
    props.compact && hasUnread.value ? 'ltr:pr-6 rtl:pl-6' : '',
  ];
});

const onThumbnailHover = () => {
  hovered.value = !props.hideThumbnail;
};

const onThumbnailLeave = () => {
  hovered.value = false;
};

const onSelectConversation = checked => {
  if (checked) {
    emit('selectConversation', props.chat.id, props.inbox.id);
  } else {
    emit('deSelectConversation', props.chat.id, props.inbox.id);
  }
};

const selectedModel = computed({
  get: () => props.selected,
  set: value => onSelectConversation(value),
});

watch(
  () => props.chat.id,
  () => {
    hovered.value = false;
  }
);
</script>

<template>
  <div
    class="relative flex items-start flex-grow-0 flex-shrink-0 w-auto max-w-full py-0 cursor-pointer conversation border-b border-n-slate-3 hover:border-n-surface-1 hover:bg-n-alpha-1 dark:hover:bg-n-alpha-3 group hover:z-[1] before:content-[none] before:absolute before:-top-px before:inset-x-0 before:h-px before:bg-n-surface-1 before:pointer-events-none hover:before:content-['']"
    :class="{
      'active animate-card-select bg-n-background !border-n-surface-1':
        isActiveChat,
      'selected bg-n-slate-2 !border-n-surface-1': selected,
      'px-0': compact,
      'px-3': !compact,
    }"
    @click="$emit('click', $event)"
    @contextmenu="$emit('contextmenu', $event)"
  >
    <div
      class="relative"
      @mouseenter="onThumbnailHover"
      @mouseleave="onThumbnailLeave"
    >
      <Avatar
        v-if="!hideThumbnail"
        :name="currentContact.name || contactName"
        :src="currentContact.thumbnail"
        :size="32"
        :status="currentContact.availability_status"
        :class="showInboxName || statusBadge ? 'mt-8' : 'mt-4'"
        hide-offline-status
      >
        <template #overlay="{ size }">
          <label
            v-if="hovered || selected"
            class="flex items-center justify-center rounded-full cursor-pointer absolute inset-0 z-10 backdrop-blur-[2px]"
            :style="{ width: `${size}px`, height: `${size}px` }"
            @click.stop
          >
            <Checkbox v-model="selectedModel" />
          </label>
        </template>
      </Avatar>
    </div>
    <div class="px-0 py-3 flex-1 min-w-0 border-line">
      <div
        v-if="showMetaSection"
        class="flex items-center min-w-0 gap-1"
        :class="{
          'ltr:ml-2 rtl:mr-2': !compact,
          'mx-2': compact,
        }"
      >
        <span
          v-if="showId"
          data-testid="card-id"
          class="flex-shrink-0 text-xs font-medium leading-4 text-n-slate-12"
        >
          {{ `#${chat.id}` }}
        </span>
        <InboxName
          v-if="showInboxName"
          :inbox="inbox"
          :class="{
            'flex-1': !statusBadge && !hasAssigneeName,
            'grow shrink-0 basis-1/2': !statusBadge && hasAssigneeName,
            'flex-shrink-0 max-w-[50%]': statusBadge && hasAssigneeName,
          }"
        />
        <span
          v-if="statusBadge"
          data-testid="card-status"
          class="flex-shrink-0 px-1.5 text-xs font-medium leading-4 rounded"
          :class="statusBadge.color"
        >
          {{ $t(statusBadge.text) }}
        </span>
        <div
          class="flex items-baseline gap-2 min-w-0"
          :class="{
            'flex-1 justify-between': !showInboxName,
            'ms-auto': showInboxName,
            'flex-shrink-0': !hasAssigneeName,
          }"
        >
          <span
            v-if="hasAssigneeName"
            class="text-n-slate-11 text-xs font-medium leading-3 py-0.5 px-0 inline-flex items-center gap-px min-w-0"
            :title="assignee.name"
          >
            <Icon
              :icon="isAIAssignee ? 'i-lucide-bot' : 'i-lucide-user-round'"
              class="size-3 text-n-slate-11 flex-shrink-0"
            />
            <span class="truncate">{{ assignee.name }}</span>
            <span
              v-if="coAssignees.length"
              data-testid="card-co-assignees"
              class="flex-shrink-0 ltr:ml-0.5 rtl:mr-0.5"
              :title="coAssigneeNames"
            >
              +{{ coAssignees.length }}
            </span>
          </span>
          <CardPriorityIcon
            :priority="chat.priority"
            class="flex-shrink-0 !size-3.5"
          />
        </div>
      </div>
      <h4
        class="conversation--user text-sm my-0 mx-2 capitalize pt-0.5 text-ellipsis overflow-hidden whitespace-nowrap flex-1 min-w-0 ltr:pr-16 rtl:pl-16 text-n-slate-12"
        :class="hasUnread ? 'font-semibold' : 'font-medium'"
      >
        <InternalNameLock :contact="currentContact" class="ltr:mr-1 rtl:ml-1" />
        {{ contactName }}
      </h4>
      <p
        v-if="aiActivityLine"
        key="ai-activity"
        class="my-0 mx-2 leading-6 h-6 flex-1 min-w-0 text-sm text-n-teal-11 font-medium flex items-center gap-1 overflow-hidden ltr:pr-4 rtl:pl-4"
        data-test-id="conversation-card-ai-activity"
      >
        <Icon icon="i-lucide-bot" class="size-3.5 flex-shrink-0" />
        <span class="truncate">{{
          $t(aiActivityLine[0], aiActivityLine[1])
        }}</span>
      </p>
      <MessagePreview
        v-else-if="lastMessageInChat"
        key="message-preview"
        :message="lastMessageInChat"
        class="my-0 mx-2 leading-6 h-6 flex-1 min-w-0 text-sm"
        :class="messagePreviewClass"
      />
      <p
        v-else
        key="no-messages"
        class="text-n-slate-11 text-sm my-0 mx-2 leading-6 h-6 flex-1 min-w-0 overflow-hidden text-ellipsis whitespace-nowrap"
        :class="messagePreviewClass"
      >
        <fluent-icon
          size="16"
          class="-mt-0.5 align-middle inline-block text-n-slate-10"
          icon="info"
        />
        <span class="mx-0.5">
          {{ $t(`CHAT_LIST.NO_MESSAGES`) }}
        </span>
      </p>
      <div
        class="absolute flex flex-col ltr:right-3 rtl:left-3"
        :class="showMetaSection ? 'top-8' : 'top-4'"
      >
        <span class="ml-auto font-normal leading-4 text-xxs">
          <TimeAgo
            :last-activity-timestamp="chat.timestamp"
            :created-at-timestamp="chat.created_at"
            :conversation-id="chat.id"
          />
        </span>
        <UnreadBadge
          v-if="hasUnread"
          :count="unreadCount"
          class="ltr:ml-auto rtl:mr-auto mt-1"
        />
      </div>
      <CardLabels
        v-if="showLabelsSection"
        :conversation-labels="chat.labels"
        class="mt-0.5 mx-2 mb-0"
      >
        <template v-if="hasSlaPolicyId" #before>
          <SLACardLabel :chat="chat" class="ltr:mr-1 rtl:ml-1" />
        </template>
      </CardLabels>
    </div>
  </div>
</template>
