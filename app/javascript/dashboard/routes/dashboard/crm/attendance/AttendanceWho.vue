<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';

// "Quem atende" on a card of Atendimento, for a conversation a person has:
// - who (photo and name), the people who also answer it, the team and
//   the inbox;
// - since when it is with that person, and who gave it to them (the activity
//   note of the assignment; nothing when there is none);
// - where it stands: waiting for the person (and for how long), waiting for
//   the customer, or late (24 h or more waiting, the Atrasadas default).
//   Atrasadas already says how long the customer waits, so it hides this.
const props = defineProps({
  item: { type: Object, required: true },
  showStatus: { type: Boolean, default: true },
  formatDate: { type: Function, required: true },
});

const { t } = useI18n();

const LATE_HOURS = 24;
const MINUTE = 60000;

const alsoLine = computed(() => {
  const names = (props.item.co_assignees || [])
    .map(person => person.name)
    .filter(Boolean);
  if (!names.length) return '';
  return t('CRM_ATTENDANCE.WHO.ALSO', { names: names.join(', ') });
});

const place = computed(() =>
  [props.item.team_name, props.item.inbox_name].filter(Boolean).join(' · ')
);

const sinceLine = computed(() => {
  const { assigned_at: at, assigned_by_name: by } = props.item;
  if (!at) return '';
  const date = props.formatDate(at);
  if (!by) return t('CRM_ATTENDANCE.WHO.SINCE', { date });
  return by === props.item.assignee_name
    ? t('CRM_ATTENDANCE.WHO.TOOK', { date })
    : t('CRM_ATTENDANCE.WHO.SINCE_BY', { date, name: by });
});

const waited = minutes => {
  if (minutes < 60) return t('CRM_ATTENDANCE.WHO.MINUTES', { n: minutes });
  const hours = Math.floor(minutes / 60);
  if (hours < 48) return t('CRM_ATTENDANCE.WHO.HOURS', { n: hours });
  const days = Math.floor(hours / 24);
  return t('CRM_ATTENDANCE.WHO.DAYS', { n: days }, days);
};

const status = computed(() => {
  if (!props.item.waiting_since) {
    return { kind: 'customer', label: t('CRM_ATTENDANCE.WHO.STATUS.CUSTOMER') };
  }
  const minutes = Math.max(
    Math.floor(
      (Date.now() - new Date(props.item.waiting_since).getTime()) / MINUTE
    ),
    0
  );
  const time = waited(minutes);
  return minutes >= LATE_HOURS * 60
    ? { kind: 'late', label: t('CRM_ATTENDANCE.WHO.STATUS.LATE', { time }) }
    : { kind: 'agent', label: t('CRM_ATTENDANCE.WHO.STATUS.AGENT', { time }) };
});

const STATUS_CLASSES = {
  customer: 'bg-n-slate-3 text-n-slate-11',
  agent: 'bg-n-amber-3 text-n-amber-11',
  late: 'bg-n-ruby-3 text-n-ruby-11',
};
</script>

<template>
  <div
    data-testid="attendance-who"
    class="flex flex-wrap items-center min-w-0 text-xs gap-x-2 gap-y-1 text-n-slate-11"
  >
    <span class="inline-flex items-center max-w-full min-w-0 gap-1.5">
      <Avatar
        :src="item.assignee_avatar_url || ''"
        :name="item.assignee_name || ''"
        :size="20"
        rounded-full
        class="shrink-0"
      />
      <span
        data-testid="attendance-who-name"
        class="min-w-0 font-medium break-words text-n-slate-12"
      >
        {{ item.assignee_name }}
      </span>
    </span>
    <span
      v-if="alsoLine"
      data-testid="attendance-who-also"
      class="min-w-0 break-words"
    >
      {{ alsoLine }}
    </span>
    <span
      v-if="place"
      data-testid="attendance-who-place"
      class="min-w-0 break-words"
    >
      {{ place }}
    </span>
    <span
      v-if="sinceLine"
      data-testid="attendance-who-since"
      class="min-w-0 break-words"
    >
      {{ sinceLine }}
    </span>
    <span
      v-if="showStatus"
      data-testid="attendance-who-status"
      :data-kind="status.kind"
      class="px-1.5 py-0.5 rounded-md break-words max-w-full"
      :class="STATUS_CLASSES[status.kind]"
      :title="item.waiting_since ? formatDate(item.waiting_since) : undefined"
    >
      {{ status.label }}
    </span>
  </div>
</template>
