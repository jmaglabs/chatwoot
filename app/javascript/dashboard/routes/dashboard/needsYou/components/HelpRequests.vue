<script setup>
// The conversations in which the AI asked for a person and nobody attended
// yet. "Attend" opens the one conversation in Atendimento, where taking and
// transferring follow the rules of that screen.
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAttendanceAPI from 'dashboard/api/crmAttendance';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import { ATTENDANCE_ROUTE } from '../../crm/attendance/attendance.routes';

const emit = defineEmits(['count', 'failed']);

const SHOWN = 5;

const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const rows = ref([]);
const hasError = ref(false);

onMounted(async () => {
  try {
    const { data } = await CrmAttendanceAPI.list({ tab: 'guidance' });
    rows.value = data.payload.slice(0, SHOWN);
    emit('count', data.meta.counts.guidance || 0, false);
  } catch {
    hasError.value = true;
    emit('failed');
  }
});

const reasonOf = row => {
  const reason = row.handoff?.reason;
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return reason ? t(`CRM_AI_AGENTS.REASONS.${reason.toUpperCase()}`) : '';
};
// What the AI asks, from the handoff and from its cases.
const asksOf = row =>
  [
    row.handoff?.pending_question || row.handoff?.summary,
    ...(row.cases || []).map(
      item => item.pending_question || item.title || item.details
    ),
  ].filter(Boolean);
const waitingSince = row => Math.floor(Date.parse(row.waiting_since) / 1000);
const linkOf = row =>
  accountScopedRoute(
    ATTENDANCE_ROUTE,
    {},
    { tab: 'guidance', conversation_id: row.id }
  );
</script>

<template>
  <p v-if="hasError" role="alert" class="m-0 text-sm text-n-ruby-11">
    {{ t('NEEDS_YOU.LOAD_ERROR') }}
  </p>
  <ul v-else class="flex flex-col gap-2 p-0 m-0 list-none">
    <li
      v-for="row in rows"
      :key="row.id"
      class="flex flex-col min-w-0 gap-1.5 p-3 rounded-lg outline outline-1 outline-n-weak bg-n-solid-1"
      data-testid="needs-you-help-row"
    >
      <div class="flex flex-wrap items-center text-xs gap-x-2 gap-y-1">
        <span class="min-w-0 text-sm font-medium break-words text-n-slate-12">
          {{ row.contact_name }}
        </span>
        <span class="min-w-0 break-words text-n-slate-11">
          {{ row.inbox_name }}
        </span>
        <span v-if="reasonOf(row)" class="text-n-amber-11">
          {{ reasonOf(row) }}
        </span>
        <LastActivity
          v-if="row.waiting_since"
          :time="waitingSince(row)"
          class="text-n-slate-11 ms-auto"
        />
      </div>
      <p
        v-for="(ask, index) in asksOf(row)"
        :key="index"
        class="m-0 text-sm break-words whitespace-pre-line text-n-slate-12"
      >
        {{ ask }}
      </p>
      <p v-if="row.assignee_name" class="m-0 text-xs text-n-slate-11">
        {{ t('NEEDS_YOU.HELP.WITH', { name: row.assignee_name }) }}
      </p>
      <RouterLink
        :to="linkOf(row)"
        class="self-start text-sm font-medium text-n-blue-11 hover:underline"
        data-testid="needs-you-attend"
      >
        {{ t('NEEDS_YOU.HELP.ATTEND') }}
      </RouterLink>
    </li>
  </ul>
</template>
