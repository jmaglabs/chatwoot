<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useAttendanceWindows } from 'dashboard/composables/useAttendanceWindows';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { isAIAssigneeType } from 'dashboard/helper/agentHelper';
import {
  canManageAttendance,
  coAssigneesOf,
  hasNobodyAnswering,
  invitedPeopleOf,
  isGuestOf,
  personAssigneeOf,
  replyLockOf,
} from 'dashboard/helper/replyRule';
import ContactDetailsItem from './ContactDetailsItem.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';

// Who answers this conversation, with "Só o atribuído responde" on: the
// responsible person transfers it or invites, a guest only leaves. Every step is
// confirmed in a window (useAttendanceWindows).
const { t } = useI18n();
const { can } = usePolicy();
const {
  askToTake,
  openTransfer,
  openInvite,
  openNotices,
  askToLeave,
  askToRemove,
  partOf,
} = useAttendanceWindows();
const chat = useMapGetter('getSelectedChat');
const currentUser = useMapGetter('getCurrentUser');

const part = computed(() => partOf(chat.value));
const myId = computed(() => currentUser.value?.id);
const assignee = computed(() => chat.value?.meta?.assignee || null);
const isMine = computed(
  () => !!myId.value && personAssigneeOf(chat.value)?.id === myId.value
);
const nobodyAnswers = computed(() =>
  hasNobodyAnswering(chat.value, part.value.settings)
);
const guests = computed(() => coAssigneesOf(chat.value));
const invited = computed(() => invitedPeopleOf(chat.value));
const isGuest = computed(() => isGuestOf(chat.value, myId.value));
const isInvited = computed(() =>
  invited.value.some(person => person.id === myId.value)
);

const canManage = computed(
  () => can('conversation_assign') && canManageAttendance(part.value)
);
const canInvite = computed(
  () =>
    canManage.value && !nobodyAnswers.value && chat.value.status !== 'resolved'
);
const canTake = computed(() => {
  if (isMine.value) return nobodyAnswers.value;
  return part.value.isAdmin || !!replyLockOf(part.value)?.canTake;
});

const assigneeName = computed(() => {
  if (!assignee.value) return t('CONVERSATION_ATTENDANCE.PANEL.NOBODY');
  const { name } = assignee.value;
  return isMine.value ? t('CONVERSATION_ATTENDANCE.PANEL.YOU', { name }) : name;
});
const isBot = computed(() => isAIAssigneeType(chat.value?.meta?.assignee_type));
const nameOf = person =>
  person.id === myId.value
    ? t('CONVERSATION_ATTENDANCE.PANEL.YOU', { name: person.name })
    : person.name;
</script>

<template>
  <div data-testid="conversation-attendance" class="flex flex-col min-w-0 mb-2">
    <ContactDetailsItem
      compact
      :title="t('CONVERSATION_SIDEBAR.ASSIGNEE_LABEL')"
    />
    <div class="flex items-center min-w-0 gap-2">
      <Avatar
        v-if="assignee"
        :src="assignee.thumbnail || assignee.avatar_url || ''"
        :name="assignee.name"
        :size="24"
        :status="isBot ? null : assignee.availability_status"
        rounded-full
      />
      <span
        data-testid="attendance-assignee"
        class="min-w-0 text-sm break-words"
        :class="assignee ? 'text-n-slate-12' : 'text-n-slate-11'"
      >
        {{ assigneeName }}
      </span>
    </div>
    <div class="flex flex-wrap gap-2 mt-2 empty:hidden">
      <NextButton
        v-if="canTake"
        sm
        :blue="nobodyAnswers"
        :slate="!nobodyAnswers"
        :faded="!nobodyAnswers"
        icon="i-lucide-user-round-check"
        data-testid="attendance-take"
        :label="t('CONVERSATION_ATTENDANCE.PANEL.TAKE')"
        @click="askToTake(chat)"
      />
      <NextButton
        v-if="canManage"
        sm
        faded
        slate
        icon="i-lucide-arrow-right-left"
        data-testid="attendance-transfer"
        :label="t('CONVERSATION_ATTENDANCE.PANEL.TRANSFER')"
        @click="openTransfer(chat)"
      />
      <NextButton
        v-if="canInvite"
        sm
        faded
        slate
        icon="i-lucide-user-round-plus"
        data-testid="attendance-invite"
        :label="t('CONVERSATION_ATTENDANCE.PANEL.INVITE')"
        @click="openInvite(chat)"
      />
      <NextButton
        v-if="isInvited"
        sm
        blue
        icon="i-lucide-mail-open"
        data-testid="attendance-answer-invite"
        :label="t('CONVERSATION_ATTENDANCE.LOCK.ANSWER_INVITE')"
        @click="openNotices"
      />
      <NextButton
        v-if="isGuest"
        sm
        faded
        ruby
        icon="i-lucide-log-out"
        data-testid="attendance-leave"
        :label="t('CONVERSATION_ATTENDANCE.PANEL.LEAVE')"
        @click="askToLeave(chat)"
      />
    </div>
    <template
      v-for="group in [
        { key: 'guest', title: 'GUESTS', people: guests, button: 'REMOVE' },
        {
          key: 'invited',
          title: 'INVITED',
          people: invited,
          button: 'CANCEL_INVITE',
        },
      ]"
      :key="group.key"
    >
      <div v-if="group.people.length" class="mt-3">
        <!-- eslint-disable @intlify/vue-i18n/no-dynamic-keys -->
        <p class="mb-1 text-sm break-words text-n-slate-11">
          {{ t(`CONVERSATION_ATTENDANCE.PANEL.${group.title}`) }}
        </p>
        <ul class="flex flex-wrap gap-1.5 m-0 list-none">
          <li
            v-for="person in group.people"
            :key="person.id"
            :data-testid="`attendance-${group.key}`"
            class="flex items-center min-w-0 max-w-full gap-1.5 px-1.5 py-1 rounded-lg bg-n-alpha-2"
          >
            <Avatar
              :src="person.thumbnail || person.avatar_url || ''"
              :name="person.name"
              :size="16"
              rounded-full
            />
            <span class="min-w-0 text-sm break-words text-n-slate-12">
              {{ nameOf(person) }}
            </span>
            <button
              v-if="canManage && person.id !== myId"
              type="button"
              :data-testid="`attendance-${group.key}-remove`"
              class="flex items-center justify-center p-0 rounded size-5 shrink-0 text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12"
              :title="
                t(`CONVERSATION_ATTENDANCE.PANEL.${group.button}`, {
                  name: person.name,
                })
              "
              :aria-label="
                t(`CONVERSATION_ATTENDANCE.PANEL.${group.button}`, {
                  name: person.name,
                })
              "
              @click="
                askToRemove(chat, person, {
                  isInvited: group.key === 'invited',
                })
              "
            >
              <span aria-hidden="true" class="i-lucide-x size-3.5" />
            </button>
          </li>
        </ul>
        <!-- eslint-enable @intlify/vue-i18n/no-dynamic-keys -->
      </div>
    </template>
  </div>
</template>
