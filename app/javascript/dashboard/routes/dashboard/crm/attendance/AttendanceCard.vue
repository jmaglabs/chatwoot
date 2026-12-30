<script setup>
import { computed, nextTick, ref, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import { onClickOutside } from '@vueuse/core';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';
import Button from 'dashboard/components-next/button/Button.vue';
import { CASE_ROUTE } from '../supportCaseRoutes';
import AttendanceWho from './AttendanceWho.vue';
import AiAnalysisSummary from './AiAnalysisSummary.vue';

// One conversation of Atendimento, with the AI alerts on it merged in: the
// handoff that keeps the AI quiet ("Passou para a equipe", or "Com a equipe" when
// a person took it and the AI passed nothing on) and the cases the AI opened that
// are not resolved yet. A conversation shows up once, never once per alert.
//
// Closed, the card has three lines: who, what they need, and where and since
// when. Why the AI passed it on, its summary, the last message, the owner of the
// contact and the cases are under "Ver detalhes".
// A conversation a person has also shows "quem atende" (AttendanceWho): the
// person, team and inbox, since when and where it stands; the last message of
// each side goes under "Ver detalhes".
//
// Actions, from the most to the least used:
// - "Devolver para a IA": comes first (request of 29/12/2026). Without a doubt of
//   the AI (needs_guidance false, decided by the server) the handoff goes back
//   at once, with "Devolver com orientação" in the "…" menu; with a doubt, or
//   for a case, the person writes what the AI should know.
//   Neither shows once a person opened a conversation that no longer goes back
//   to pending (can_give_back false, decided by the server).
// - "Assumir": takes the open handoff (and the conversation), else the open
//   case, else the conversation itself. While the AI can go on, the page asks
//   for a confirmation first, so it goes with what could be given back.
// - "Transferir": goes into the "…" menu when the line already has two actions,
// - "Lembrar" (with the "Espera" filter on): schedules a reminder.
//
// The last AI analysis of what is left to do (ai_analysis) shows on the card in
// Pendências and under "Ver detalhes" in the other tabs. Pendências only has
// resolved and snoozed conversations: the card says which, and "Marcar como
// feito" takes it out of the list.
const props = defineProps({
  item: { type: Object, required: true },
  tab: { type: String, required: true },
  // The list is of customers waiting too long: the card says for how long.
  late: { type: Boolean, default: false },
  canTransfer: { type: Boolean, default: false },
  // An administrator takes it from a colleague.
  canTakeOver: { type: Boolean, default: false },
  // False for who does not answer for it: only the responsible person and
  // administrators give a conversation back to the AI.
  mayGiveBack: { type: Boolean, default: true },
  isBusy: { type: Boolean, default: false },
  isGivingBack: { type: Boolean, default: false },
  isSettling: { type: Boolean, default: false },
  disabled: { type: Boolean, default: false },
});

const emit = defineEmits([
  'take',
  'giveBack',
  'guide',
  'transfer',
  'remind',
  'settle',
]);

const { t, locale } = useI18n();
const { can } = usePolicy();
const { accountScopedRoute } = useAccount();
const isMenuOpen = ref(false);
const areDetailsOpen = ref(false);
const menuArea = useTemplateRef('menuArea');
const menu = useTemplateRef('menu');

// Nobody of the team has these: the customer waits for one.
const isWaiting = computed(() => ['queue', 'guidance'].includes(props.tab));
const handoff = computed(() => props.item.handoff || null);
const cases = computed(() => props.item.cases || []);
const analysis = computed(() => props.item.ai_analysis || null);
const analysisOnCard = computed(
  () => Boolean(analysis.value) && props.tab === 'pending'
);
const analysisInDetails = computed(
  () => Boolean(analysis.value) && !analysisOnCard.value
);
const closedLabel = computed(() => {
  if (!analysisOnCard.value) return '';
  return props.item.status === 'snoozed'
    ? t('CRM_ATTENDANCE.CARD.SNOOZED')
    : t('CRM_ATTENDANCE.CARD.RESOLVED');
});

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
  isWaiting.value && props.item.waiting_since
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
// sends for a paused conversation (only where it waits for a person).
const pauseReason = computed(
  () =>
    handoff.value?.reason ||
    (isWaiting.value ? props.item.ai_paused_reason : null)
);
// A person took the conversation: the AI passed nothing on.
const isManual = computed(() => pauseReason.value === 'manual');
// The AI asked for help and nobody took it yet: the card stands out, with the
// short reason (none when it is just that the AI could not help).
const asksHelp = computed(
  () => handoff.value?.status === 'open' && !isManual.value
);
const helpLabel = computed(() => {
  const reason = handoff.value?.reason;
  if (!reason || reason === 'requested_by_ai') {
    return t('CRM_ATTENDANCE.CARD.AI_ASKED_HELP');
  }
  return t('CRM_ATTENDANCE.CARD.AI_ASKED_HELP_REASON', {
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    reason: t(`CRM_AI_AGENTS.REASONS.${reason.toUpperCase()}`),
  });
});
const passedReason = computed(() => {
  if (!pauseReason.value) return '';
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  const reason = t(`CRM_AI_AGENTS.REASONS.${pauseReason.value.toUpperCase()}`);
  return isManual.value ? reason : t('CRM_ATTENDANCE.AI_PASSED', { reason });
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
// Cases nobody took yet (or that ask for attention again) stand out too.
const openCaseCount = computed(
  () => cases.value.filter(item => item.status === 'open').length
);

// Someone of the team has it: the "quem atende" block says who, where and since
// when, so the place line drops them. Nobody assigned but a person took it
// through an AI alert (taken_by_*): that person, since they took it.
const isAssigned = computed(() =>
  Boolean(props.item.assignee_id && props.item.assignee_name)
);
const isTaken = computed(() =>
  Boolean(
    !isAssigned.value && props.item.taken_by_id && props.item.taken_by_name
  )
);
const hasWho = computed(() => isAssigned.value || isTaken.value);

// What the AI could not answer, in the handoff or in a case, only matters while
// no person has the conversation (request of 29/12/2026). After that it shows
// where the person writes to the AI. An open handoff is one nobody took, even
// with somebody assigned.
const showsQuestions = computed(() =>
  handoff.value
    ? handoff.value.status === 'open' && handoff.value.can_give_back !== false
    : !hasWho.value
);

// The one text of the closed card: what the AI could not answer, else the title
// of the case, else the customer's last message.
const mainText = computed(() => {
  if (showsQuestions.value && handoff.value?.pending_question) {
    return { kind: 'question', text: handoff.value.pending_question };
  }
  const asked = showsQuestions.value && cases.value.find(caseQuestion);
  if (asked) {
    return { kind: 'question', text: caseQuestion(asked), caseId: asked.id };
  }
  if (cases.value.length) {
    return { kind: 'case', text: cases.value[0].title };
  }
  return props.item.preview
    ? { kind: 'preview', text: props.item.preview }
    : null;
});

const whoItem = computed(() =>
  isTaken.value
    ? {
        ...props.item,
        assignee_name: props.item.taken_by_name,
        assignee_avatar_url: props.item.taken_by_avatar_url,
        assigned_at: props.item.taken_at,
        assigned_by_name: props.item.taken_by_name,
      }
    : props.item
);
const agentMessage = computed(() =>
  hasWho.value ? props.item.last_agent_message || null : null
);
const customerMessage = computed(() =>
  hasWho.value ? props.item.last_customer_message || null : null
);
// The last message of the person and of the customer, for "Ver detalhes".
const describeMessage = (kind, title, message) => ({
  kind,
  title: [title, message.sender_name, formatDate(message.created_at)]
    .filter(Boolean)
    .join(' · '),
  content: message.content || t('CRM_ATTENDANCE.WHO.NO_TEXT'),
});
const lastMessages = computed(() => {
  const list = [];
  if (agentMessage.value) {
    list.push(
      describeMessage(
        'agent',
        t('CRM_ATTENDANCE.WHO.LAST_AGENT'),
        agentMessage.value
      )
    );
  }
  if (customerMessage.value) {
    list.push(
      describeMessage(
        'customer',
        t('CRM_ATTENDANCE.CARD.LAST_MESSAGE'),
        customerMessage.value
      )
    );
  }
  return list;
});

const person = computed(
  () =>
    props.item.assignee_name ||
    props.item.taken_by_name ||
    handoff.value?.acknowledged_by_name ||
    ''
);
// Nobody assigned is what one expects of the Fila and of what the AI asks, so
// only the other tabs say it.
const personLine = computed(() => {
  if (person.value) {
    return t('CRM_ATTENDANCE.LATE.ASSIGNEE', { name: person.value });
  }
  return !isWaiting.value && (props.late || handoff.value)
    ? t('CRM_RADAR.UNASSIGNED')
    : '';
});

const placeLine = computed(() =>
  [
    hasWho.value ? '' : props.item.inbox_name,
    hasWho.value ? '' : props.item.team_name,
    props.late ? '' : timeLine.value,
    hasWho.value ? '' : personLine.value,
  ]
    .filter(Boolean)
    .join(' · ')
);

const ownerLine = computed(() => {
  if (!props.item.contact_owner_name) return '';
  return props.item.contact_owned_by_me
    ? t('CRM_ATTENDANCE.YOUR_CONTACT')
    : t('CRM_ATTENDANCE.OWNER', { name: props.item.contact_owner_name });
});

// The customer's last message with its time replaces the plain preview.
const hiddenPreview = computed(() =>
  mainText.value?.kind === 'preview' || customerMessage.value
    ? ''
    : props.item.preview || ''
);

const hasDetails = computed(() =>
  Boolean(
    handoff.value ||
      cases.value.length ||
      passedReason.value ||
      hiddenPreview.value ||
      agentMessage.value ||
      customerMessage.value ||
      ownerLine.value ||
      analysisInDetails.value
  )
);

// What "Assumir" takes, or null when there is nothing to take.
const takeTarget = computed(() => {
  if (handoff.value?.status === 'open') {
    return { kind: 'handoff', alert: handoff.value };
  }
  if (openCase.value) return { kind: 'case', alert: openCase.value };
  if (props.canTakeOver) return { kind: 'conversation' };
  if (
    !['mine', 'shared'].includes(props.tab) &&
    props.item.assignee_id === null
  ) {
    return { kind: 'conversation' };
  }
  return null;
});

// What "Devolver para a IA" answers with a text: the handoff, else a case that can. The
// first passes the conversation on; the second answers the customer.
const guideTarget = computed(() => {
  if (handoff.value) {
    return can('conversation_assign') &&
      props.mayGiveBack &&
      handoff.value.can_give_back !== false
      ? { kind: 'handoff', alert: handoff.value }
      : null;
  }
  if (!can('conversation_reply')) return null;
  const guidable = cases.value.find(canGuideCase);
  return guidable ? { kind: 'case', alert: guidable } : null;
});

// What "Devolver para a IA" gives back without a text. Only an explicit "no" from the
// server counts, and a case always needs an answer.
const directTarget = computed(() =>
  handoff.value?.needs_guidance === false ? guideTarget.value : null
);
// The line has one "Devolver para a IA", and beside "Marcar como feito" no room
// for it on a 320px phone.
const guideInMenu = computed(() =>
  Boolean(directTarget.value || (guideTarget.value && analysisOnCard.value))
);

const actionCount = computed(
  () =>
    [
      props.late,
      analysisOnCard.value,
      takeTarget.value,
      directTarget.value,
      guideTarget.value,
    ].filter(Boolean).length
);
// Transferir has a button of its own while it fits; with two actions on the
// line it goes into the "…" menu.
const transferInMenu = computed(
  () => props.canTransfer && actionCount.value >= 2
);
const hasMenu = computed(() => transferInMenu.value || guideInMenu.value);
const closeMenu = () => {
  isMenuOpen.value = false;
};
const toggleMenu = async () => {
  isMenuOpen.value = !isMenuOpen.value;
  if (!isMenuOpen.value) return;
  await nextTick();
  menu.value?.querySelector('button')?.focus();
};
const leaveMenu = () => {
  if (!isMenuOpen.value) return;
  closeMenu();
  menuArea.value?.querySelector('button')?.focus();
};
onClickOutside(menuArea, closeMenu);

const transfer = () => {
  closeMenu();
  emit('transfer', props.item);
};
const guide = () => {
  closeMenu();
  emit('guide', props.item, guideTarget.value);
};
</script>

<template>
  <li
    data-testid="attendance-row"
    :data-alert="handoff || cases.length ? 'true' : 'false'"
    :data-help="asksHelp || openCaseCount ? 'true' : 'false'"
    class="flex flex-col gap-2 px-4 py-3 sm:flex-row sm:items-start sm:gap-4"
  >
    <div class="flex flex-col flex-1 w-full min-w-0 gap-1">
      <div class="flex flex-wrap items-center min-w-0 gap-x-2 gap-y-1">
        <router-link
          :to="conversationRoute"
          data-testid="attendance-conversation"
          class="min-w-0 max-w-full text-sm font-medium break-words text-n-slate-12 hover:underline"
        >
          {{ item.contact_name || t('CRM_ATTENDANCE.NO_CONTACT') }}
          <span class="text-xs font-normal text-n-slate-11">
            #{{ item.id }}
          </span>
        </router-link>
        <span
          v-if="asksHelp"
          data-testid="attendance-type-handoff"
          data-help="true"
          class="inline-flex items-center max-w-full min-w-0 gap-1 px-1.5 py-0.5 text-xs font-medium rounded-md bg-n-amber-3 text-n-amber-11"
        >
          <span
            aria-hidden="true"
            class="i-lucide-life-buoy size-3.5 shrink-0"
          />
          <span class="min-w-0 break-words">{{ helpLabel }}</span>
        </span>
        <span
          v-else-if="handoff && (!isManual || person)"
          data-testid="attendance-type-handoff"
          class="px-1.5 py-0.5 text-xs rounded-md bg-n-slate-3 text-n-slate-11"
        >
          {{
            isManual
              ? t('CRM_ATTENDANCE.CARD.WITH_TEAM')
              : t('CRM_ALERTS.TYPES.HANDOFF')
          }}
        </span>
        <span
          v-if="openCaseCount"
          data-testid="attendance-type-case"
          data-help="true"
          class="inline-flex items-center max-w-full min-w-0 gap-1 px-1.5 py-0.5 text-xs font-medium rounded-md bg-n-amber-3 text-n-amber-11"
        >
          <span
            aria-hidden="true"
            class="i-lucide-clipboard-list size-3.5 shrink-0"
          />
          <span class="min-w-0 break-words">
            {{ t('CRM_ATTENDANCE.CARD.AI_OPENED_CASES', openCaseCount) }}
          </span>
        </span>
        <span
          v-else-if="cases.length"
          data-testid="attendance-type-case"
          class="px-1.5 py-0.5 text-xs rounded-md bg-n-slate-3 text-n-slate-11"
        >
          {{ t('CRM_ATTENDANCE.CARD.CASES', cases.length) }}
        </span>
        <span
          v-if="item.contact_ai_blocked"
          data-testid="attendance-ai-blocked"
          class="px-1.5 py-0.5 text-xs rounded-md bg-n-slate-3 text-n-slate-11"
        >
          {{ t('CRM_ATTENDANCE.CARD.AI_BLOCKED') }}
        </span>
        <span
          v-if="closedLabel"
          data-testid="attendance-closed"
          class="px-1.5 py-0.5 text-xs rounded-md bg-n-slate-3 text-n-slate-11"
        >
          {{ closedLabel }}
        </span>
      </div>
      <p
        v-if="mainText"
        data-testid="attendance-main"
        :data-kind="mainText.kind"
        class="mb-0 text-sm break-words text-n-slate-12"
      >
        {{ mainText.text }}
      </p>
      <AiAnalysisSummary
        v-if="analysisOnCard"
        :analysis="analysis"
        class="p-2 rounded-lg bg-n-alpha-1"
      />
      <AttendanceWho
        v-if="hasWho"
        :item="whoItem"
        :show-status="!late && !analysisOnCard"
        :format-date="formatDate"
      />
      <div
        class="flex flex-wrap items-center min-w-0 text-xs gap-x-2 text-n-slate-11"
      >
        <span class="min-w-0 break-words" data-testid="attendance-place">
          <template v-if="late">
            <span
              data-testid="attendance-late-wait"
              class="font-medium text-n-amber-11"
              :title="formatDate(item.waiting_since)"
            >
              {{ waitedFor }}
            </span>
            {{
              t('CRM_ATTENDANCE.LATE.SINCE', {
                date: formatDate(item.waiting_since),
              })
            }}
            ·
          </template>
          {{ placeLine }}
        </span>
        <button
          v-if="hasDetails"
          type="button"
          data-testid="attendance-details-toggle"
          class="inline-flex items-center p-0 text-xs rounded gap-0.5 min-h-8 sm:min-h-6 shrink-0 text-n-slate-11 hover:text-n-slate-12 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
          :aria-expanded="areDetailsOpen ? 'true' : 'false'"
          :aria-controls="`attendance-details-${item.id}`"
          @click="areDetailsOpen = !areDetailsOpen"
        >
          {{ t('CRM_ATTENDANCE.CARD.DETAILS') }}
          <span
            aria-hidden="true"
            class="transition-transform i-lucide-chevron-down size-3.5 motion-reduce:transition-none"
            :class="{ 'rotate-180': areDetailsOpen }"
          />
        </button>
      </div>
      <div
        v-if="hasDetails && areDetailsOpen"
        :id="`attendance-details-${item.id}`"
        data-testid="attendance-details"
        class="flex flex-col min-w-0 gap-3 pt-3 mt-1 text-sm border-t border-n-weak text-n-slate-12"
      >
        <AiAnalysisSummary v-if="analysisInDetails" :analysis="analysis" />
        <p
          v-if="passedReason || handoff"
          data-testid="attendance-handoff"
          class="flex flex-col min-w-0 gap-0.5 mb-0"
        >
          <span
            v-if="passedReason"
            data-testid="attendance-ai-passed"
            class="break-words"
          >
            {{ passedReason }}
            <template v-if="handoff?.agent_name && !isManual">
              · {{ handoff.agent_name }}
            </template>
          </span>
          <span
            v-if="handoff"
            data-testid="attendance-handoff-status"
            class="text-xs break-words text-n-slate-11"
          >
            {{ handoffStatus }}
          </span>
        </p>
        <p v-if="hiddenPreview" class="flex flex-col min-w-0 gap-0.5 mb-0">
          <span class="text-xs text-n-slate-11">
            {{ t('CRM_ATTENDANCE.CARD.LAST_MESSAGE') }}
          </span>
          <span data-testid="attendance-preview" class="break-words">
            {{ hiddenPreview }}
          </span>
        </p>
        <p
          v-for="message in lastMessages"
          :key="message.kind"
          :data-testid="`attendance-last-${message.kind}`"
          class="flex flex-col min-w-0 gap-0.5 mb-0"
        >
          <span class="text-xs break-words text-n-slate-11">
            {{ message.title }}
          </span>
          <span class="break-words">{{ message.content }}</span>
        </p>
        <p v-if="handoff?.summary" class="flex flex-col min-w-0 gap-0.5 mb-0">
          <span class="text-xs text-n-slate-11">
            {{ t('CRM_ATTENDANCE.CARD.SUMMARY') }}
          </span>
          <span
            data-testid="attendance-handoff-summary"
            class="break-words whitespace-pre-line"
            >{{ handoff.summary }}</span
          >
        </p>
        <div v-if="cases.length" class="flex flex-col min-w-0 gap-2">
          <span class="text-xs text-n-slate-11">
            {{ t('CRM_ATTENDANCE.CARD.CASES_TITLE', cases.length) }}
          </span>
          <div
            v-for="supportCase in cases"
            :key="supportCase.id"
            data-testid="attendance-case"
            class="flex flex-col items-start min-w-0 gap-0.5"
          >
            <router-link
              :to="caseRoute(supportCase)"
              data-testid="attendance-case-title"
              class="max-w-full break-words text-n-blue-11 hover:underline"
            >
              {{ supportCase.title }}
            </router-link>
            <span
              v-if="
                showsQuestions &&
                caseQuestion(supportCase) &&
                supportCase.id !== mainText?.caseId
              "
              data-testid="attendance-question"
              class="max-w-full break-words"
            >
              {{ caseQuestion(supportCase) }}
            </span>
            <span
              data-testid="attendance-case-status"
              class="max-w-full text-xs break-words text-n-slate-11"
            >
              {{ caseStatus(supportCase) }}
            </span>
          </div>
        </div>
        <span
          v-if="ownerLine"
          data-testid="attendance-owner"
          class="text-xs break-words text-n-slate-11"
        >
          {{ ownerLine }}
        </span>
      </div>
    </div>
    <div
      v-if="actionCount || canTransfer"
      data-testid="attendance-actions"
      class="relative flex flex-wrap items-center max-w-full gap-1 sm:static sm:shrink-0"
      :class="{ 'sm:flex-nowrap': !analysisOnCard }"
    >
      <Button
        v-if="directTarget"
        data-testid="attendance-give-back"
        :label="t('CRM_AI_AGENTS.GIVE_BACK.OPEN')"
        size="sm"
        type="button"
        class="shrink-0"
        :is-loading="isGivingBack"
        :disabled="disabled"
        @click="emit('giveBack', item, directTarget)"
      />
      <Button
        v-if="guideTarget && !guideInMenu"
        data-testid="attendance-guide"
        :data-kind="guideTarget.kind"
        :label="t('CRM_AI_AGENTS.GIVE_BACK.OPEN')"
        size="sm"
        type="button"
        class="shrink-0"
        :disabled="disabled"
        @click="guide"
      />
      <Button
        v-if="takeTarget"
        data-testid="attendance-take"
        :data-kind="takeTarget.kind"
        :label="t('CRM_ATTENDANCE.TAKE')"
        :variant="guideTarget ? 'faded' : 'solid'"
        :color="guideTarget ? 'slate' : 'blue'"
        size="sm"
        type="button"
        class="shrink-0"
        :is-loading="isBusy"
        :disabled="disabled"
        @click="emit('take', item, takeTarget, guideTarget)"
      />
      <Button
        v-if="late"
        data-testid="attendance-remind"
        :label="t('CRM_REMINDERS.RADAR_ACTION')"
        icon="i-lucide-alarm-clock"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        class="shrink-0"
        :disabled="disabled"
        @click="emit('remind', item)"
      />
      <Button
        v-if="analysisOnCard"
        data-testid="attendance-settle"
        :label="t('CRM_ATTENDANCE.SETTLE')"
        icon="i-lucide-check"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        class="shrink-0"
        :is-loading="isSettling"
        :disabled="disabled"
        @click="emit('settle', item)"
      />
      <Button
        v-if="canTransfer && !transferInMenu"
        data-testid="attendance-transfer"
        :label="t('CRM_ATTENDANCE.TRANSFER')"
        :variant="actionCount ? 'ghost' : 'faded'"
        color="slate"
        size="sm"
        type="button"
        class="shrink-0"
        :disabled="disabled"
        @click="transfer"
      />
      <div
        v-if="hasMenu"
        ref="menuArea"
        class="shrink-0 sm:relative"
        @keydown.esc.stop="leaveMenu"
      >
        <Button
          data-testid="attendance-more"
          icon="i-lucide-ellipsis"
          variant="ghost"
          color="slate"
          size="sm"
          type="button"
          :aria-label="t('CRM_ATTENDANCE.MORE')"
          :title="t('CRM_ATTENDANCE.MORE')"
          :aria-expanded="isMenuOpen ? 'true' : 'false'"
          :disabled="disabled"
          @click="toggleMenu"
        />
        <!-- Over the list, so opening it never moves the cards. On a phone it opens
             from the start of the line, where it always fits. -->
        <div
          v-if="isMenuOpen"
          ref="menu"
          role="group"
          data-testid="attendance-menu"
          :aria-label="t('CRM_ATTENDANCE.MORE')"
          class="absolute z-20 flex flex-col items-start p-1 mt-1 rounded-xl shadow-lg start-0 top-full sm:start-auto sm:end-0 bg-n-solid-2 outline outline-1 outline-n-container"
        >
          <Button
            v-if="guideInMenu"
            data-testid="attendance-guide"
            :data-kind="guideTarget.kind"
            :label="t('CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT')"
            icon="i-lucide-message-square-text"
            variant="ghost"
            color="slate"
            size="sm"
            type="button"
            :disabled="disabled"
            @click="guide"
          />
          <Button
            v-if="transferInMenu"
            data-testid="attendance-transfer"
            :label="t('CRM_ATTENDANCE.TRANSFER')"
            icon="i-lucide-arrow-right-left"
            variant="ghost"
            color="slate"
            size="sm"
            type="button"
            :disabled="disabled"
            @click="transfer"
          />
        </div>
      </div>
    </div>
  </li>
</template>
