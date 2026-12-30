<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { useAttendanceWindows } from 'dashboard/composables/useAttendanceWindows';
import AttendancePoints from 'dashboard/components/attendance/AttendancePoints.vue';
import CrmAttendanceAPI from 'dashboard/api/crmAttendance';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { apiErrorMessage } from '../aiAgents/helpers';

// Passes a conversation to a person of its inbox or to a team, with an
// optional private note. Nothing is chosen when it opens.
const emit = defineEmits(['transferred', 'failed']);

const MAX_NOTE = 1000;
const fieldClass =
  'w-full px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';

const { t } = useI18n();
const dialog = ref(null);
const conversation = ref(null);
const agents = ref([]);
const teams = ref([]);
const target = ref('');
const note = ref('');
const loadError = ref(false);
const isSaving = ref(false);

// What whoever has it loses, with "Só o atribuído responde" on.
const { isRuleOn } = useAttendanceWindows();
const currentUserId = useMapGetter('getCurrentUserID');
const points = computed(() => {
  const item = conversation.value;
  if (!item || !isRuleOn()) return [];
  const list = [];
  if (item.assignee_id === currentUserId.value) {
    list.push(
      t('CONVERSATION_ATTENDANCE.TRANSFER.YOU_STOP'),
      t('CONVERSATION_ATTENDANCE.TRANSFER.YOU_LOSE_CSAT')
    );
  } else if (item.assignee_id) {
    const name = item.assignee_name;
    list.push(
      t('CONVERSATION_ATTENDANCE.TRANSFER.COLLEAGUE_STOPS', { name }),
      t('CONVERSATION_ATTENDANCE.TRANSFER.COLLEAGUE_LOSES_CSAT', { name })
    );
  }
  if (target.value.startsWith('team:')) {
    list.push(t('CONVERSATION_ATTENDANCE.TRANSFER.TEAM_QUEUE'));
  }
  return list;
});

const title = computed(() =>
  conversation.value
    ? t('CRM_ATTENDANCE.TRANSFER_DIALOG.TITLE', { id: conversation.value.id })
    : ''
);

const open = async item => {
  conversation.value = item;
  target.value = '';
  note.value = '';
  loadError.value = false;
  agents.value = [];
  teams.value = [];
  dialog.value?.open();
  try {
    const { data } = await CrmAttendanceAPI.targets(item.id);
    agents.value = data.agents || [];
    teams.value = data.teams || [];
  } catch (error) {
    loadError.value = true;
  }
};

const confirm = async () => {
  if (!target.value || isSaving.value) return;
  const [kind, id] = target.value.split(':');
  isSaving.value = true;
  try {
    await CrmAttendanceAPI.transfer(conversation.value.id, {
      assigneeId: kind === 'agent' ? Number(id) : null,
      teamId: kind === 'team' ? Number(id) : null,
      note: note.value.trim(),
    });
    dialog.value?.close();
    useAlert(t('CRM_ATTENDANCE.TRANSFER_DIALOG.DONE'));
    emit('transferred', conversation.value);
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_ATTENDANCE.ERROR')));
    emit('failed', conversation.value);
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
    :title="title"
    :description="t('CRM_ATTENDANCE.TRANSFER_DIALOG.DESCRIPTION')"
    :confirm-button-label="t('CRM_ATTENDANCE.TRANSFER_DIALOG.CONFIRM')"
    :cancel-button-label="t('CRM_ATTENDANCE.TRANSFER_DIALOG.CANCEL')"
    :disable-confirm-button="!target"
    :is-loading="isSaving"
    @confirm="confirm"
  >
    <p
      v-if="loadError"
      role="alert"
      data-testid="transfer-load-error"
      class="mb-0 text-sm text-n-ruby-11"
    >
      {{ t('CRM_ATTENDANCE.TRANSFER_DIALOG.LOADING_ERROR') }}
    </p>
    <label class="flex flex-col gap-1 text-sm text-n-slate-12">
      {{ t('CRM_ATTENDANCE.TRANSFER_DIALOG.TARGET') }}
      <select
        v-model="target"
        data-testid="transfer-target"
        :class="fieldClass"
      >
        <option value="" disabled>
          {{ t('CRM_ATTENDANCE.TRANSFER_DIALOG.CHOOSE') }}
        </option>
        <optgroup
          v-if="agents.length"
          :label="t('CRM_ATTENDANCE.TRANSFER_DIALOG.PEOPLE')"
        >
          <option
            v-for="agent in agents"
            :key="`agent-${agent.id}`"
            :value="`agent:${agent.id}`"
          >
            {{ agent.name }}
          </option>
        </optgroup>
        <optgroup
          v-if="teams.length"
          :label="t('CRM_ATTENDANCE.TRANSFER_DIALOG.TEAMS')"
        >
          <option
            v-for="team in teams"
            :key="`team-${team.id}`"
            :value="`team:${team.id}`"
          >
            {{ team.name }}
          </option>
        </optgroup>
      </select>
    </label>
    <label class="flex flex-col gap-1 text-sm text-n-slate-12">
      {{ t('CRM_ATTENDANCE.TRANSFER_DIALOG.NOTE') }}
      <textarea
        v-model="note"
        data-testid="transfer-note"
        rows="3"
        :maxlength="MAX_NOTE"
        :placeholder="t('CRM_ATTENDANCE.TRANSFER_DIALOG.NOTE_PLACEHOLDER')"
        :class="fieldClass"
      />
    </label>
    <AttendancePoints v-if="points.length" is-warning :points="points" />
  </Dialog>
</template>
