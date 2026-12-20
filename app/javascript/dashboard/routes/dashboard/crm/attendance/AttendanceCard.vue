<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import Button from 'dashboard/components-next/button/Button.vue';
import PendingQuestion from '../alerts/PendingQuestion.vue';
import { ACTION_CLASS, LABEL_CLASS } from '../alerts/alertActions';
import { CASE_ROUTE } from '../supportCaseRoutes';

// One conversation of Atendimento, with the AI alerts on it merged in: the
// handoff that keeps the AI quiet ("Passou para a equipe") and the cases the AI
// opened that are not resolved yet. A conversation shows up once, never once per
// alert.
//
// Actions, from the most to the least used:
// - "Assumir": takes the open handoff (and the conversation), else the open
//   case, else the conversation itself.
// - "Devolver com orientação": gives the handoff back to the AI, or answers a
//   case, with what the AI should know; there is no giving back without it.
// - "Transferir": goes into the "…" menu when the line already has two actions.
// - "Lembrar" (Atrasadas): schedules a reminder.
const props = defineProps({
  item: { type: Object, required: true },
  tab: { type: String, required: true },
  canTransfer: { type: Boolean, default: false },
  isBusy: { type: Boolean, default: false },
  disabled: { type: Boolean, default: false },
});

const emit = defineEmits(['take', 'guide', 'transfer', 'remind']);

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();
const isMenuOpen = ref(false);

const isLate = computed(() => props.tab === 'late');
const handoff = computed(() => props.item.handoff || null);
const cases = computed(() => props.item.cases || []);

const dateFormat = computed(
  () =>
    new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
      dateStyle: 'short',
      timeStyle: 'short',
    })
);
const formatDate = value =>
  value ? dateFormat.value.format(new Date(value)) : '';

const conversationRoute = computed(() =>
  accountScopedRoute('inbox_conversation', { conversation_id: props.item.id })
);
const caseRoute = item => accountScopedRoute(CASE_ROUTE, { caseId: item.id });

const timeLine = computed(() =>
  props.tab === 'queue' && props.item.waiting_since
    ? t('CRM_ATTENDANCE.WAITING_SINCE', {
        date: formatDate(props.item.waiting_since),
      })
    : t('CRM_ATTENDANCE.LAST_ACTIVITY', {
        date: formatDate(props.item.last_activity_at),
      })
);

// How long the customer of a late conversation has been waiting.
const waitedFor = computed(() => {
  const hours = Math.max(
    Math.floor(
      (Date.now() - new Date(props.item.waiting_since).getTime()) / 3600000
    ),
    0
  );
  return hours >= 48
    ? t('CRM_ATTENDANCE.LATE.DAYS', { days: Math.floor(hours / 24) })
    : t('CRM_ATTENDANCE.LATE.HOURS', { hours });
});

// Why the AI passed it on: the handoff on the card, else the reason the list
// sends for a paused conversation (the queue only, as before).
const passedReason = computed(() => {
  const reason =
    handoff.value?.reason ||
    (props.tab === 'queue' ? props.item.ai_paused_reason : null);
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return reason ? t(`CRM_AI_AGENTS.REASONS.${reason.toUpperCase()}`) : '';
});

const handoffStatus = computed(() => {
  const alert = handoff.value;
  if (!alert) return '';
  if (alert.status === 'acknowledged' && alert.acknowledged_by_name) {
    return t('CRM_ALERTS.ATTENDED_BY', {
      name: alert.acknowledged_by_name,
      date: formatDate(alert.acknowledged_at || alert.created_at),
    });
  }
  return props.item.assignee_name
    ? t('CRM_ALERTS.ASSIGNED_TO', { name: props.item.assignee_name })
    : t('CRM_ALERTS.UNASSIGNED');
});

const caseStatus = item => {
  const state = item.attention || item.waiting_on;
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  if (state) return t(`CRM_ALERTS.CASE_STATE.${state.toUpperCase()}`);
  if (item.status === 'acknowledged') {
    return t('CRM_ALERTS.CASE_TAKEN_BY', {
      name: item.acknowledged_by_name || '',
      date: formatDate(item.acknowledged_at || item.created_at),
    });
  }
  return t('CRM_ALERTS.CASE_NOT_TAKEN');
};

// A case without its own line falls back to its title, which the card shows.
const caseQuestion = item => {
  const line = item.pending_question || '';
  return line === item.title ? '' : line;
};

// A case waiting for its message or for the customer takes no answer now.
const canGuideCase = item => !item.waiting_on && !item.pilot_origin;

const openCase = computed(() =>
  cases.value.find(item => item.status === 'open')
);

// What "Assumir" takes, or null when there is nothing to take.
const takeTarget = computed(() => {
  if (handoff.value?.status === 'open') {
    return { kind: 'handoff', alert: handoff.value };
  }
  if (openCase.value) return { kind: 'case', alert: openCase.value };
  if (props.tab !== 'mine' && props.item.assignee_id === null) {
    return { kind: 'conversation' };
  }
  return null;
});

// What "Devolver com orientação" answers: the handoff, else a case that can.
const guideTarget = computed(() => {
  if (handoff.value) return { kind: 'handoff', alert: handoff.value };
  const guidable = cases.value.find(canGuideCase);
  return guidable ? { kind: 'case', alert: guidable } : null;
});

const actionCount = computed(
  () =>
    [isLate.value, takeTarget.value, guideTarget.value].filter(Boolean).length
);
// Transferir has a button of its own while it fits; with two actions on the
// line it goes into the "…" menu.
const transferInMenu = computed(
  () => props.canTransfer && actionCount.value >= 2
);
// Two actions share the line in equal halves; on a wide screen each half is as
// wide as the longer label, so "Devolver com orientação" is never cut.
const mainColumns = computed(() =>
  [takeTarget.value, guideTarget.value].filter(Boolean).length === 2
    ? 'grid-cols-2 sm:grid-cols-[1fr_1fr]'
    : 'grid-cols-1'
);

const transfer = () => {
  isMenuOpen.value = false;
  emit('transfer', props.item);
};
</script>

<template>
  <li
    data-testid="attendance-row"
    :data-alert="handoff || cases.length ? 'true' : 'false'"
    class="flex flex-col gap-3 px-4 py-3 sm:flex-row sm:items-start"
  >
    <div class="flex flex-col flex-1 w-full min-w-0 gap-1">
      <div
        v-if="handoff || cases.length"
        class="flex flex-wrap gap-1"
        data-testid="attendance-alert-types"
      >
        <span
          v-if="handoff"
          data-testid="attendance-type-handoff"
          class="max-w-full px-2 py-0.5 text-xs font-medium break-words rounded-md bg-n-teal-3 text-n-teal-11"
        >
          {{ t('CRM_ALERTS.TYPES.HANDOFF') }}
        </span>
        <span
          v-if="cases.length"
          data-testid="attendance-type-case"
          class="max-w-full px-2 py-0.5 text-xs font-medium break-words rounded-md bg-n-iris-3 text-n-iris-11"
        >
          {{ t('CRM_ALERTS.TYPES.CASE') }}
          <template v-if="cases.length > 1">· {{ cases.length }}</template>
        </span>
      </div>
      <router-link
        :to="conversationRoute"
        data-testid="attendance-conversation"
        class="text-sm font-medium break-words text-n-slate-12 hover:underline"
      >
        #{{ item.id }} ·
        {{ item.contact_name || t('CRM_ATTENDANCE.NO_CONTACT') }}
      </router-link>
      <template v-if="isLate">
        <span
          data-testid="attendance-late-wait"
          class="text-xs break-words text-n-amber-11"
          :title="formatDate(item.waiting_since)"
        >
          {{ waitedFor }} ·
          {{
            t('CRM_ATTENDANCE.LATE.SINCE', {
              date: formatDate(item.waiting_since),
            })
          }}
        </span>
        <span
          data-testid="attendance-late-assignee"
          class="text-xs break-words text-n-slate-11"
        >
          {{
            item.assignee_name
              ? t('CRM_ATTENDANCE.LATE.ASSIGNEE', { name: item.assignee_name })
              : t('CRM_RADAR.UNASSIGNED')
          }}
        </span>
      </template>
      <span v-else class="text-xs break-words text-n-slate-11">
        {{ item.inbox_name }}
        <template v-if="item.team_name"> · {{ item.team_name }} </template>
        · {{ timeLine }}
      </span>
      <span
        v-if="item.contact_owner_name"
        data-testid="attendance-owner"
        class="text-xs break-words text-n-slate-11"
      >
        {{
          item.contact_owned_by_me
            ? t('CRM_ATTENDANCE.YOUR_CONTACT')
            : t('CRM_ATTENDANCE.OWNER', { name: item.contact_owner_name })
        }}
      </span>
      <p
        v-if="item.preview"
        data-testid="attendance-preview"
        class="mb-0 text-sm break-words text-n-slate-12"
      >
        {{ item.preview }}
      </p>
      <span
        v-if="passedReason"
        data-testid="attendance-ai-passed"
        class="text-xs break-words text-n-amber-11"
      >
        {{ t('CRM_ATTENDANCE.AI_PASSED', { reason: passedReason }) }}
        <template v-if="handoff?.agent_name">
          · {{ handoff.agent_name }}
        </template>
      </span>
      <div
        v-if="handoff"
        data-testid="attendance-handoff"
        class="flex flex-col gap-1"
      >
        <PendingQuestion
          v-if="handoff.pending_question"
          :question="handoff.pending_question"
          compact
          data-testid="attendance-question"
        />
        <p
          v-if="handoff.summary"
          data-testid="attendance-handoff-summary"
          class="mb-0 text-sm break-words whitespace-pre-line text-n-slate-12"
        >
          {{ handoff.summary }}
        </p>
        <span
          data-testid="attendance-handoff-status"
          class="text-xs break-words text-n-slate-11"
        >
          {{ handoffStatus }}
        </span>
      </div>
      <div
        v-for="supportCase in cases"
        :key="supportCase.id"
        data-testid="attendance-case"
        class="flex flex-col gap-1"
      >
        <PendingQuestion
          v-if="caseQuestion(supportCase)"
          :question="caseQuestion(supportCase)"
          compact
          data-testid="attendance-question"
        />
        <router-link
          :to="caseRoute(supportCase)"
          data-testid="attendance-case-title"
          class="text-sm font-medium break-words text-n-slate-12 hover:underline"
        >
          {{ supportCase.title }}
        </router-link>
        <span
          data-testid="attendance-case-status"
          class="text-xs break-words text-n-slate-11"
        >
          {{ caseStatus(supportCase) }}
        </span>
      </div>
    </div>
    <div
      v-if="actionCount || canTransfer"
      data-testid="attendance-actions"
      class="flex flex-col w-full gap-2 sm:w-auto sm:shrink-0"
    >
      <div class="flex items-start w-full gap-2">
        <Button
          v-if="isLate"
          data-testid="attendance-remind"
          :label="t('CRM_REMINDERS.RADAR_ACTION')"
          icon="i-lucide-alarm-clock"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          :disabled="disabled"
          @click="emit('remind', item)"
        />
        <div
          v-if="takeTarget || guideTarget"
          class="grid flex-1 min-w-0 gap-2"
          :class="mainColumns"
        >
          <Button
            v-if="takeTarget"
            data-testid="attendance-take"
            :data-kind="takeTarget.kind"
            size="sm"
            type="button"
            :class="ACTION_CLASS"
            :is-loading="isBusy"
            :disabled="disabled"
            @click="emit('take', item, takeTarget)"
          >
            <span :class="LABEL_CLASS">{{ t('CRM_ATTENDANCE.TAKE') }}</span>
          </Button>
          <Button
            v-if="guideTarget"
            data-testid="attendance-guide"
            :data-kind="guideTarget.kind"
            :variant="takeTarget ? 'faded' : 'solid'"
            :color="takeTarget ? 'slate' : 'blue'"
            size="sm"
            type="button"
            :class="ACTION_CLASS"
            :disabled="disabled"
            @click="emit('guide', item, guideTarget)"
          >
            <span :class="LABEL_CLASS">
              {{ t('CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT') }}
            </span>
          </Button>
        </div>
        <Button
          v-if="canTransfer && !transferInMenu"
          data-testid="attendance-transfer"
          :label="t('CRM_ATTENDANCE.TRANSFER')"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          :disabled="disabled"
          @click="transfer"
        />
        <Button
          v-if="transferInMenu"
          data-testid="attendance-more"
          icon="i-lucide-ellipsis"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          class="shrink-0"
          :aria-label="t('CRM_ATTENDANCE.MORE')"
          :title="t('CRM_ATTENDANCE.MORE')"
          :aria-expanded="isMenuOpen ? 'true' : 'false'"
          :disabled="disabled"
          @click="isMenuOpen = !isMenuOpen"
        />
      </div>
      <div
        v-if="transferInMenu && isMenuOpen"
        role="group"
        data-testid="attendance-menu"
        :aria-label="t('CRM_ATTENDANCE.MORE')"
        class="flex justify-end"
      >
        <Button
          data-testid="attendance-transfer"
          :label="t('CRM_ATTENDANCE.TRANSFER')"
          icon="i-lucide-arrow-right-left"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          :disabled="disabled"
          @click="transfer"
        />
      </div>
    </div>
  </li>
</template>
