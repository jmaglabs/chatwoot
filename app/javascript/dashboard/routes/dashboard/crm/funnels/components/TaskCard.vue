<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import TaskDueChip from './TaskDueChip.vue';
import { PRIORITY_ICONS } from '../helpers/constants';
import { useFunnelFormat } from '../composables/useFunnelFormat';

const props = defineProps({
  task: { type: Object, required: true },
  // Stages of the funnel, for "Move to stage…" on phones.
  stages: { type: Array, default: () => [] },
});

const emit = defineEmits(['open', 'moveTo']);

// On phones the next columns are off screen, so dragging there is hard. The
// card offers the other stages as buttons instead.
const isMoveMenuOpen = ref(false);

const otherStages = computed(() =>
  props.stages.filter(stage => stage.id !== props.task.stage_id)
);

const moveTo = stage => {
  isMoveMenuOpen.value = false;
  emit('moveTo', { task: props.task, stageId: stage.id });
};

const { t } = useI18n();
const { timeAgo, priorityLabel } = useFunnelFormat();
const getInbox = useMapGetter('inboxes/getInbox');

const inbox = computed(() => {
  const inboxId = props.task.conversation?.inbox_id;
  if (!inboxId) return null;
  const record = getInbox.value(inboxId);
  return record?.id ? record : null;
});

const contactText = computed(() => {
  if (props.task.contact?.name) return props.task.contact.name;
  if (props.task.conversation) {
    return t('CRM_FUNNELS.CARD.CONVERSATION', {
      id: props.task.conversation.display_id,
    });
  }
  return '';
});

const assigneeName = computed(
  () => props.task.assignee?.available_name || props.task.assignee?.name || ''
);
</script>

<template>
  <div
    class="relative rounded-lg bg-n-solid-2 outline outline-1 -outline-offset-1 outline-n-weak hover:outline-n-slate-6"
    :data-task-id="task.id"
  >
    <div
      role="button"
      tabindex="0"
      class="flex flex-col gap-2 p-3 rounded-lg cursor-pointer select-none focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-9"
      :aria-label="t('CRM_FUNNELS.CARD.OPEN', { title: task.title })"
      data-test="task-open"
      @click="emit('open', task)"
      @keydown.enter.prevent="emit('open', task)"
      @keydown.space.prevent="emit('open', task)"
    >
      <p
        class="text-sm font-medium text-n-slate-12 line-clamp-2 break-words mb-0"
        :class="{ 'pe-8 md:pe-0': otherStages.length }"
      >
        {{ task.title }}
      </p>
      <div
        v-if="contactText"
        class="flex items-center min-w-0 gap-1.5 text-xs text-n-slate-11"
      >
        <ChannelIcon
          v-if="inbox"
          :inbox="inbox"
          class="size-3.5 flex-shrink-0"
        />
        <span class="truncate">{{ contactText }}</span>
      </div>
      <div
        v-if="task.priority || task.due_at"
        class="flex flex-wrap items-center gap-1.5"
      >
        <span
          v-if="task.priority"
          class="inline-flex items-center gap-1 px-1.5 py-0.5 rounded-md text-xs font-medium bg-n-alpha-2 text-n-slate-11"
          :title="
            t('CRM_FUNNELS.CARD.PRIORITY', {
              priority: priorityLabel(task.priority),
            })
          "
        >
          <Icon :icon="PRIORITY_ICONS[task.priority]" class="size-3" />
          {{ priorityLabel(task.priority) }}
        </span>
        <TaskDueChip
          v-if="task.due_at"
          :due-at="task.due_at"
          :closed="!!task.closed_at"
        />
      </div>
      <div class="flex items-center justify-between gap-2">
        <span
          class="inline-flex items-center gap-1 text-xs text-n-slate-10"
          :title="t('CRM_FUNNELS.CARD.IN_STAGE_TITLE')"
        >
          <Icon icon="i-lucide-clock" class="size-3" />
          {{ timeAgo(task.stage_entered_at) }}
        </span>
        <span
          v-if="task.assignee"
          class="inline-flex"
          :title="t('CRM_FUNNELS.CARD.ASSIGNEE', { name: assigneeName })"
        >
          <Avatar
            :src="task.assignee.thumbnail || ''"
            :name="assigneeName"
            :size="20"
            rounded-full
          />
        </span>
      </div>
    </div>
    <button
      v-if="otherStages.length"
      type="button"
      class="absolute top-1.5 end-1.5 flex items-center justify-center rounded-md size-8 text-n-slate-11 hover:bg-n-alpha-2 md:hidden focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-9"
      :class="{ 'bg-n-alpha-2': isMoveMenuOpen }"
      :aria-label="t('CRM_FUNNELS.CARD.MOVE_MENU')"
      :title="t('CRM_FUNNELS.CARD.MOVE_MENU')"
      :aria-expanded="isMoveMenuOpen ? 'true' : 'false'"
      data-no-drag
      data-test="task-move-toggle"
      @click="isMoveMenuOpen = !isMoveMenuOpen"
    >
      <Icon icon="i-lucide-ellipsis-vertical" class="size-4" />
    </button>
    <div
      v-if="isMoveMenuOpen && otherStages.length"
      role="group"
      class="flex flex-col gap-1 px-2 pb-2 md:hidden"
      :aria-label="t('CRM_FUNNELS.CARD.MOVE_MENU')"
      data-no-drag
      data-test="task-move-menu"
    >
      <p class="px-1 pt-1 text-xs font-medium text-n-slate-11 mb-0">
        {{ t('CRM_FUNNELS.CARD.MOVE_MENU') }}
      </p>
      <button
        v-for="stage in otherStages"
        :key="stage.id"
        type="button"
        class="flex items-center gap-2 px-2 py-2 text-sm rounded-md text-start text-n-slate-12 bg-n-alpha-1 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-9"
        :data-stage-id="stage.id"
        @click="moveTo(stage)"
      >
        <span
          class="flex-shrink-0 rounded-full size-2.5"
          :style="{ backgroundColor: stage.color }"
        />
        <span class="min-w-0 break-words">{{ stage.name }}</span>
      </button>
    </div>
  </div>
</template>
