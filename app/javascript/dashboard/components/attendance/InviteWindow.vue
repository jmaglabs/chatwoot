<script setup>
import { computed, ref, shallowRef, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import {
  attendanceErrorText,
  useAttendanceWindows,
} from 'dashboard/composables/useAttendanceWindows';
import {
  coAssigneesOf,
  invitedPeopleOf,
  personAssigneeOf,
} from 'dashboard/helper/replyRule';
import AssignableAgentsAPI from 'dashboard/api/assignableAgents';
import ConversationApi from 'dashboard/api/inbox/conversation';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import AttendancePoints from './AttendancePoints.vue';

// Asks colleagues of the inbox to answer the conversation together. They answer
// the customer only after accepting (AttendanceNotices).
const MAX_NOTE = 1000;
const SEARCH_FROM = 8;
const fieldClass =
  'w-full min-w-0 px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';

const { t } = useI18n();
const { showChanged } = useAttendanceWindows();

const dialog = useTemplateRef('dialog');
const chat = shallowRef(null);
const agents = ref([]);
const chosenIds = ref([]);
const search = ref('');
const note = ref('');
const errorText = ref('');
const isLoading = ref(false);
const isSaving = ref(false);

// Who already answers it, or was already invited, is not asked again.
const people = computed(() => {
  const busy = [
    personAssigneeOf(chat.value),
    ...coAssigneesOf(chat.value),
    ...invitedPeopleOf(chat.value),
  ].map(person => person?.id);
  return agents.value.filter(
    agent => agent.confirmed && !busy.includes(agent.id)
  );
});
const shownPeople = computed(() => {
  const text = search.value.trim().toLowerCase();
  return people.value.filter(person =>
    (person.name || '').toLowerCase().includes(text)
  );
});

const toggle = (id, isChosen) => {
  chosenIds.value = isChosen
    ? [...chosenIds.value, id]
    : chosenIds.value.filter(chosen => chosen !== id);
};

const open = async ({ chat: opened }) => {
  chat.value = opened;
  agents.value = [];
  chosenIds.value = [];
  search.value = '';
  note.value = '';
  errorText.value = '';
  isLoading.value = true;
  dialog.value.open();
  try {
    const { data } = await AssignableAgentsAPI.get([opened.inbox_id]);
    if (chat.value === opened) agents.value = data.payload || [];
  } catch (error) {
    errorText.value = t('CONVERSATION_ATTENDANCE.INVITE.LOADING_ERROR');
  } finally {
    isLoading.value = false;
  }
};

const confirm = async () => {
  if (!chosenIds.value.length || isSaving.value) return;
  isSaving.value = true;
  errorText.value = '';
  try {
    const { data } = await ConversationApi.inviteToAttendance({
      conversationId: chat.value.id,
      userIds: chosenIds.value,
      note: note.value.trim(),
    });
    showChanged(data);
    const count = chosenIds.value.length;
    dialog.value.close();
    useAlert(t('CONVERSATION_ATTENDANCE.INVITE.DONE', { n: count }, count));
  } catch (error) {
    errorText.value = attendanceErrorText(
      error,
      t('CONVERSATION_ATTENDANCE.ERROR')
    );
  } finally {
    isSaving.value = false;
  }
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    overflow-y-auto
    :title="t('CONVERSATION_ATTENDANCE.INVITE.TITLE', { id: chat?.id || '' })"
    :description="t('CONVERSATION_ATTENDANCE.INVITE.DESCRIPTION')"
    :confirm-button-label="t('CONVERSATION_ATTENDANCE.INVITE.CONFIRM')"
    :disable-confirm-button="!chosenIds.length"
    :is-loading="isSaving"
    :disable-close="isSaving"
    @confirm="confirm"
  >
    <div class="flex flex-col min-w-0 gap-2">
      <input
        v-if="people.length > SEARCH_FROM"
        v-model="search"
        type="search"
        data-testid="attendance-invite-search"
        :placeholder="t('CONVERSATION_ATTENDANCE.INVITE.SEARCH')"
        :aria-label="t('CONVERSATION_ATTENDANCE.INVITE.SEARCH')"
        :class="fieldClass"
        @keydown.enter.prevent
      />
      <p v-if="isLoading" class="mb-0 text-sm text-n-slate-11">
        {{ t('CONVERSATION_ATTENDANCE.INVITE.LOADING') }}
      </p>
      <p
        v-else-if="!shownPeople.length && !errorText"
        data-testid="attendance-invite-empty"
        class="mb-0 text-sm break-words text-n-slate-11"
      >
        {{ t('CONVERSATION_ATTENDANCE.INVITE.EMPTY') }}
      </p>
      <ul
        v-if="shownPeople.length"
        class="flex flex-col gap-1 m-0 overflow-y-auto list-none max-h-60"
      >
        <li v-for="person in shownPeople" :key="person.id">
          <label
            data-testid="attendance-invite-person"
            class="flex items-center min-w-0 gap-3 px-2 py-2 text-sm rounded-lg cursor-pointer text-n-slate-12 hover:bg-n-alpha-2"
          >
            <Checkbox
              :model-value="chosenIds.includes(person.id)"
              @update:model-value="value => toggle(person.id, value)"
            />
            <Avatar
              :src="person.thumbnail || ''"
              :name="person.name"
              :size="24"
              :status="person.availability_status"
              rounded-full
            />
            <span class="min-w-0 break-words">{{ person.name }}</span>
          </label>
        </li>
      </ul>
    </div>
    <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
      {{ t('CONVERSATION_ATTENDANCE.NOTE') }}
      <textarea
        v-model="note"
        data-testid="attendance-invite-note"
        rows="2"
        :maxlength="MAX_NOTE"
        :placeholder="t('CONVERSATION_ATTENDANCE.INVITE.NOTE_PLACEHOLDER')"
        :class="fieldClass"
      />
    </label>
    <AttendancePoints
      :points="[
        t('CONVERSATION_ATTENDANCE.INVITE.MUST_ACCEPT'),
        t('CONVERSATION_ATTENDANCE.INVITE.WHAT_GUESTS_DO'),
      ]"
    />
    <p
      v-if="errorText"
      role="alert"
      data-testid="attendance-error"
      class="mb-0 text-sm break-words text-n-ruby-11"
    >
      {{ errorText }}
    </p>
  </Dialog>
</template>
