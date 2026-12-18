<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import TaskDueChip from './TaskDueChip.vue';
import { useFunnelFormat } from '../composables/useFunnelFormat';
import { agentName } from '../helpers/funnels';
import { HISTORY_TYPES, historyRows } from '../helpers/history';
import { secondsSince } from '../helpers/time';
import { formatCents } from '../../../settings/crmAi/helpers';

// Read-only view of a task with its stage history.
const props = defineProps({
  task: { type: Object, required: true },
  stages: { type: Array, default: () => [] },
});

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();
const { duration, dateTime, priorityLabel } = useFunnelFormat();

const stage = computed(
  () => props.stages.find(item => item.id === props.task.stage_id) || null
);

// Valor (R$) of the card, counted by CRM > Metas when it is won.
const value = computed(() =>
  props.task.value_cents === null || props.task.value_cents === undefined
    ? ''
    : formatCents(props.task.value_cents, locale.value)
);

const timeInStage = computed(() =>
  duration(secondsSince(props.task.stage_entered_at))
);

const assigneeName = computed(() => agentName(props.task.assignee));
const createdByName = computed(() => agentName(props.task.created_by));

const conversationRoute = computed(() => {
  const displayId = props.task.conversation?.display_id;
  if (!displayId) return null;
  return accountScopedRoute('inbox_conversation', {
    conversation_id: displayId,
  });
});

const history = computed(() => historyRows(props.task));

const historyText = row => {
  if (row.type === HISTORY_TYPES.CREATED) {
    return t('CRM_FUNNELS.TASK.DETAILS.HISTORY_CREATED', {
      stage: row.to.name,
    });
  }
  if (row.type === HISTORY_TYPES.ENTERED) {
    return t('CRM_FUNNELS.TASK.DETAILS.HISTORY_ENTERED', {
      stage: row.to.name,
    });
  }
  return t('CRM_FUNNELS.TASK.DETAILS.HISTORY_MOVED', {
    from: row.from.name,
    to: row.to.name,
  });
};

const historyAuthor = row =>
  row.userName
    ? t('CRM_FUNNELS.TASK.DETAILS.HISTORY_BY', { name: row.userName })
    : t('CRM_FUNNELS.TASK.DETAILS.HISTORY_AUTOMATION');
</script>

<template>
  <div class="flex flex-col gap-6">
    <dl class="grid gap-x-6 gap-y-4 m-0 sm:grid-cols-2">
      <div class="flex flex-col gap-1">
        <dt class="text-xs font-medium text-n-slate-11">
          {{ t('CRM_FUNNELS.TASK.DETAILS.STAGE') }}
        </dt>
        <dd class="flex flex-col gap-0.5 m-0 text-sm text-n-slate-12">
          <span class="inline-flex items-center gap-2">
            <span
              v-if="stage"
              class="flex-shrink-0 rounded-full size-2.5"
              :style="{ backgroundColor: stage.color }"
            />
            {{ stage?.name || t('CRM_FUNNELS.NOT_SET') }}
          </span>
          <span class="text-xs text-n-slate-11">
            {{ t('CRM_FUNNELS.TASK.DETAILS.IN_STAGE', { time: timeInStage }) }}
          </span>
        </dd>
      </div>
      <div class="flex flex-col gap-1">
        <dt class="text-xs font-medium text-n-slate-11">
          {{ t('CRM_FUNNELS.TASK.DETAILS.PRIORITY') }}
        </dt>
        <dd class="m-0 text-sm text-n-slate-12">
          {{ priorityLabel(task.priority) || t('CRM_FUNNELS.NO_PRIORITY') }}
        </dd>
      </div>
      <div class="flex flex-col gap-1">
        <dt class="text-xs font-medium text-n-slate-11">
          {{ t('CRM_FUNNELS.TASK.DETAILS.DUE') }}
        </dt>
        <dd class="m-0 text-sm text-n-slate-12">
          <TaskDueChip
            v-if="task.due_at"
            :due-at="task.due_at"
            :closed="!!task.closed_at"
          />
          <template v-else>{{ t('CRM_FUNNELS.NOT_SET') }}</template>
        </dd>
      </div>
      <div class="flex flex-col gap-1">
        <dt class="text-xs font-medium text-n-slate-11">
          {{ t('CRM_FUNNELS.TASK.DETAILS.ASSIGNEE') }}
        </dt>
        <dd class="flex items-center gap-2 m-0 text-sm text-n-slate-12">
          <template v-if="task.assignee">
            <Avatar
              :name="assigneeName"
              :src="task.assignee.thumbnail || ''"
              :size="20"
              rounded-full
            />
            {{ assigneeName }}
          </template>
          <template v-else>{{ t('CRM_FUNNELS.UNASSIGNED') }}</template>
        </dd>
      </div>
      <div class="flex flex-col gap-1">
        <dt class="text-xs font-medium text-n-slate-11">
          {{ t('CRM_FUNNELS.TASK.DETAILS.VALUE') }}
        </dt>
        <dd
          data-testid="crm-task-value"
          class="m-0 text-sm tabular-nums text-n-slate-12"
        >
          {{ value || t('CRM_FUNNELS.NOT_SET') }}
        </dd>
      </div>
      <div class="flex flex-col gap-1">
        <dt class="text-xs font-medium text-n-slate-11">
          {{ t('CRM_FUNNELS.TASK.DETAILS.CONTACT') }}
        </dt>
        <dd class="m-0 text-sm text-n-slate-12">
          {{ task.contact?.name || t('CRM_FUNNELS.NOT_SET') }}
        </dd>
      </div>
      <div class="flex flex-col gap-1">
        <dt class="text-xs font-medium text-n-slate-11">
          {{ t('CRM_FUNNELS.TASK.DETAILS.CONVERSATION') }}
        </dt>
        <dd class="m-0 text-sm">
          <RouterLink
            v-if="conversationRoute"
            :to="conversationRoute"
            class="inline-flex items-center gap-1 text-n-blue-11 hover:underline"
          >
            <Icon icon="i-lucide-message-circle" class="size-4" />
            {{
              t('CRM_FUNNELS.TASK.DETAILS.OPEN_CONVERSATION', {
                id: task.conversation.display_id,
              })
            }}
          </RouterLink>
          <span v-else class="text-n-slate-12">
            {{ t('CRM_FUNNELS.NOT_SET') }}
          </span>
        </dd>
      </div>
    </dl>

    <section class="flex flex-col gap-2">
      <h2 class="text-sm font-medium text-n-slate-12 mb-0">
        {{ t('CRM_FUNNELS.TASK.DETAILS.DESCRIPTION') }}
      </h2>
      <p
        class="text-sm whitespace-pre-wrap break-words mb-0"
        :class="task.description ? 'text-n-slate-12' : 'text-n-slate-11'"
      >
        {{ task.description || t('CRM_FUNNELS.TASK.DETAILS.NO_DESCRIPTION') }}
      </p>
    </section>

    <p class="text-xs text-n-slate-11 mb-0">
      {{
        createdByName
          ? t('CRM_FUNNELS.TASK.DETAILS.CREATED', {
              date: dateTime(task.created_at),
              name: createdByName,
            })
          : t('CRM_FUNNELS.TASK.DETAILS.CREATED_NO_AUTHOR', {
              date: dateTime(task.created_at),
            })
      }}
    </p>

    <section class="flex flex-col gap-3">
      <h2 class="text-sm font-medium text-n-slate-12 mb-0">
        {{ t('CRM_FUNNELS.TASK.DETAILS.HISTORY_TITLE') }}
      </h2>
      <p v-if="!history.length" class="text-sm text-n-slate-11 mb-0">
        {{ t('CRM_FUNNELS.TASK.DETAILS.HISTORY_EMPTY') }}
      </p>
      <ol v-else class="flex flex-col gap-3 m-0 list-none">
        <li
          v-for="row in history"
          :key="row.id"
          class="flex items-start gap-3 text-sm"
        >
          <span
            class="flex-shrink-0 mt-1.5 rounded-full size-2"
            :style="{ backgroundColor: row.to.color }"
          />
          <div class="flex flex-col min-w-0">
            <span class="text-n-slate-12">{{ historyText(row) }}</span>
            <span
              class="flex flex-wrap items-center gap-1.5 text-xs text-n-slate-11"
            >
              <span>{{ historyAuthor(row) }}</span>
              <span
                class="flex-shrink-0 rounded-full size-0.5 bg-n-slate-9"
                aria-hidden="true"
              />
              <time :datetime="row.changedAt">
                {{ dateTime(row.changedAt) }}
              </time>
            </span>
          </div>
        </li>
      </ol>
    </section>
  </div>
</template>
