<script setup>
import { computed, ref, shallowRef, useTemplateRef } from 'vue';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { useAdmin } from 'dashboard/composables/useAdmin';
import {
  attendanceErrorText,
  useAttendanceWindows,
} from 'dashboard/composables/useAttendanceWindows';
import { isAIAssigneeType } from 'dashboard/helper/agentHelper';
import {
  hasNobodyAnswering,
  isResponsibleFor,
  personAssigneeOf,
} from 'dashboard/helper/replyRule';
import AssignableAgentsAPI from 'dashboard/api/assignableAgents';
import ConversationApi from 'dashboard/api/inbox/conversation';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import AttendancePoints from './AttendancePoints.vue';

// Passes a conversation on to a person of its inbox or to a team, saying what
// who has it loses. A bot, or nobody, only while nobody answers for it or by an
// administrator.
const MAX_NOTE = 1000;
const fieldClass =
  'w-full min-w-0 px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';

const store = useStore();
const { t } = useI18n();
const { isAdmin } = useAdmin();
const { partOf, showChanged } = useAttendanceWindows();
const currentUser = useMapGetter('getCurrentUser');
const teams = useMapGetter('teams/getTeams');

const dialog = useTemplateRef('dialog');
const chat = shallowRef(null);
const agents = ref([]);
const target = ref('');
const note = ref('');
const errorText = ref('');
const isSaving = ref(false);

// While nobody answers for it, nobody loses anything.
const holder = computed(() =>
  chat.value && !hasNobodyAnswering(chat.value, partOf(chat.value).settings)
    ? personAssigneeOf(chat.value)
    : null
);
const isMine = computed(
  () => !!holder.value && isResponsibleFor(chat.value, currentUser.value?.id)
);

const people = computed(() =>
  agents.value.filter(
    agent =>
      !isAIAssigneeType(agent.assignee_type) &&
      agent.confirmed &&
      agent.id !== holder.value?.id &&
      agent.id !== currentUser.value?.id
  )
);
const canRelease = computed(() => isAdmin.value || !holder.value);
const bots = computed(() =>
  canRelease.value
    ? agents.value.filter(agent => isAIAssigneeType(agent.assignee_type))
    : []
);
const chosen = computed(() => {
  if (target.value === 'nobody') return { id: null };
  const [kind, index] = target.value.split(':');
  if (kind === 'agent') return people.value.find(p => p.id === Number(index));
  if (kind === 'team') return teams.value.find(p => p.id === Number(index));
  return bots.value[Number(index)];
});
const toTeam = computed(() => target.value.startsWith('team:'));
const toNobody = computed(() => target.value === 'nobody');
// What changes the assignment alone: no note, no window for anybody.
const isDirect = computed(
  () => toNobody.value || target.value.startsWith('bot:')
);

const points = computed(() => {
  const list = [];
  if (isMine.value) {
    list.push(
      t('CONVERSATION_ATTENDANCE.TRANSFER.YOU_STOP'),
      t('CONVERSATION_ATTENDANCE.TRANSFER.YOU_LOSE_CSAT')
    );
  } else if (holder.value) {
    const { name } = holder.value;
    list.push(
      t('CONVERSATION_ATTENDANCE.TRANSFER.COLLEAGUE_STOPS', { name }),
      t('CONVERSATION_ATTENDANCE.TRANSFER.COLLEAGUE_LOSES_CSAT', { name })
    );
  }
  if (toTeam.value) list.push(t('CONVERSATION_ATTENDANCE.TRANSFER.TEAM_QUEUE'));
  if (toNobody.value) {
    list.push(t('CONVERSATION_ATTENDANCE.TRANSFER.NOBODY_WAITS'));
  }
  return list;
});

const open = async ({ chat: opened, target: wanted }) => {
  chat.value = opened;
  agents.value = [];
  note.value = '';
  errorText.value = '';
  target.value = wanted?.teamId ? `team:${wanted.teamId}` : '';
  dialog.value.open();
  if (!teams.value.length) store.dispatch('teams/get');
  try {
    const { data } = await AssignableAgentsAPI.get([opened.inbox_id], {
      includeAIAssignees: canRelease.value,
    });
    if (chat.value !== opened) return;
    agents.value = data.payload || [];
    if (
      wanted?.assigneeId &&
      people.value.some(person => person.id === wanted.assigneeId)
    ) {
      target.value = `agent:${wanted.assigneeId}`;
    }
  } catch (error) {
    errorText.value = t('CONVERSATION_ATTENDANCE.TRANSFER.LOADING_ERROR');
  }
};

const assignDirectly = async conversationId => {
  const { id: agentId, assignee_type: assigneeType = null } = chosen.value;
  const { data } = await ConversationApi.assignAgent({
    conversationId,
    agentId,
    assigneeType,
  });
  store.dispatch('setCurrentChatAssignee', {
    conversationId,
    assignee: agentId ? data : null,
    assigneeType,
  });
};

const confirm = async () => {
  if (!chosen.value || isSaving.value) return;
  const { id, name } = chosen.value;
  const conversationId = chat.value.id;
  const toNobodyNow = toNobody.value;
  isSaving.value = true;
  errorText.value = '';
  try {
    if (isDirect.value) {
      await assignDirectly(conversationId);
    } else {
      const { data } = await ConversationApi.transferAttendance({
        conversationId,
        assigneeId: toTeam.value ? null : id,
        teamId: toTeam.value ? id : null,
        note: note.value.trim(),
      });
      showChanged(data);
    }
    dialog.value.close();
    useAlert(
      toNobodyNow
        ? t('CONVERSATION_ATTENDANCE.TRANSFER.DONE_NOBODY')
        : t('CONVERSATION_ATTENDANCE.TRANSFER.DONE', { name })
    );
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
    :title="t('CONVERSATION_ATTENDANCE.TRANSFER.TITLE', { id: chat?.id || '' })"
    :description="t('CONVERSATION_ATTENDANCE.TRANSFER.DESCRIPTION')"
    :confirm-button-label="t('CONVERSATION_ATTENDANCE.TRANSFER.CONFIRM')"
    :disable-confirm-button="!chosen"
    :is-loading="isSaving"
    :disable-close="isSaving"
    @confirm="confirm"
  >
    <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
      {{ t('CONVERSATION_ATTENDANCE.TRANSFER.TARGET') }}
      <select
        v-model="target"
        data-testid="attendance-transfer-target"
        :class="fieldClass"
      >
        <option value="" disabled>
          {{ t('CONVERSATION_ATTENDANCE.TRANSFER.CHOOSE') }}
        </option>
        <optgroup
          v-if="people.length"
          :label="t('CONVERSATION_ATTENDANCE.TRANSFER.PEOPLE')"
        >
          <option
            v-for="person in people"
            :key="person.id"
            :value="`agent:${person.id}`"
          >
            {{ person.name }}
          </option>
        </optgroup>
        <optgroup
          v-if="teams.length"
          :label="t('CONVERSATION_ATTENDANCE.TRANSFER.TEAMS')"
        >
          <option
            v-for="team in teams"
            :key="team.id"
            :value="`team:${team.id}`"
          >
            {{ team.name }}
          </option>
        </optgroup>
        <optgroup
          v-if="bots.length"
          :label="t('CONVERSATION_ATTENDANCE.TRANSFER.BOTS')"
        >
          <option
            v-for="(bot, index) in bots"
            :key="`${bot.assignee_type}-${bot.id}`"
            :value="`bot:${index}`"
          >
            {{ bot.name || '-' }}
          </option>
        </optgroup>
        <option v-if="canRelease && chat?.meta?.assignee" value="nobody">
          {{ t('CONVERSATION_ATTENDANCE.TRANSFER.NOBODY') }}
        </option>
      </select>
    </label>
    <label
      v-if="!isDirect"
      class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12"
    >
      {{ t('CONVERSATION_ATTENDANCE.NOTE') }}
      <textarea
        v-model="note"
        data-testid="attendance-transfer-note"
        rows="3"
        :maxlength="MAX_NOTE"
        :placeholder="t('CONVERSATION_ATTENDANCE.TRANSFER.NOTE_PLACEHOLDER')"
        :class="fieldClass"
      />
    </label>
    <AttendancePoints v-if="points.length" :points="points" is-warning />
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
