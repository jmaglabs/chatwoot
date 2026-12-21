<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import BoardColumn from 'dashboard/components-next/board/BoardColumn.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import TaskCard from './TaskCard.vue';
import { useFunnelFormat } from '../composables/useFunnelFormat';

const props = defineProps({
  stage: { type: Object, required: true },
  column: { type: Object, required: true },
  stageMetrics: { type: Object, default: null },
  isLoadingMore: { type: Boolean, default: false },
  isFiltered: { type: Boolean, default: false },
  // All stages of the funnel, for "Move to stage…" on the cards.
  stages: { type: Array, default: () => [] },
  // Without it the cards only open: nothing to add, drag or move.
  canEdit: { type: Boolean, default: true },
});

const emit = defineEmits(['move', 'moveTo', 'open', 'add', 'loadMore']);

const { t } = useI18n();
const { duration, meaningLabel } = useFunnelFormat();

const meaningText = computed(() => meaningLabel(props.stage.meaning));

const avgTime = computed(() => {
  const seconds = props.stageMetrics?.avg_time_in_stage;
  return seconds === null || seconds === undefined ? '' : duration(seconds);
});

const conversionRate = computed(() => {
  const rate = props.stageMetrics?.conversion_rate;
  return rate === null || rate === undefined ? null : Math.round(rate);
});

// vuedraggable already moved the card in the arrays; the board saves it.
const onMove = ({ element, newIndex }) =>
  emit('move', { task: element, toStageId: props.stage.id, newIndex });
</script>

<template>
  <BoardColumn
    :title="stage.name"
    :items="column.tasks"
    :total="column.total"
    :total-label="
      t(
        'CRM_FUNNELS.BOARD.TASKS_IN_STAGE',
        { count: column.total },
        column.total
      )
    "
    :empty-text="
      isFiltered
        ? t('CRM_FUNNELS.BOARD.EMPTY_FILTERED')
        : t('CRM_FUNNELS.BOARD.EMPTY_COLUMN')
    "
    :load-more-label="t('CRM_FUNNELS.BOARD.LOAD_MORE')"
    :is-loading-more="isLoadingMore"
    group="crm-funnel-tasks"
    :can-move="canEdit"
    :data-stage-id="stage.id"
    @move="onMove"
    @load-more="emit('loadMore', stage)"
  >
    <template #marker>
      <span
        class="flex-shrink-0 rounded-full size-2.5"
        :style="{ backgroundColor: stage.color }"
      />
    </template>
    <template #badges>
      <span
        v-if="stage.kind === 'won'"
        class="px-1.5 py-0.5 text-xs font-medium rounded-md bg-n-teal-3 text-n-teal-11"
      >
        {{ t('CRM_FUNNELS.BOARD.WON_BADGE') }}
      </span>
      <span
        v-else-if="stage.kind === 'lost'"
        class="px-1.5 py-0.5 text-xs font-medium rounded-md bg-n-alpha-2 text-n-slate-11"
      >
        {{ t('CRM_FUNNELS.BOARD.LOST_BADGE') }}
      </span>
      <Button
        v-if="canEdit"
        icon="i-lucide-plus"
        size="xs"
        color="slate"
        variant="ghost"
        type="button"
        class="ms-auto flex-shrink-0"
        :aria-label="
          t('CRM_FUNNELS.BOARD.ADD_TASK_TO_STAGE', { stage: stage.name })
        "
        :title="t('CRM_FUNNELS.BOARD.ADD_TASK_TO_STAGE', { stage: stage.name })"
        @click="emit('add', stage)"
      />
    </template>
    <template #meta>
      <div
        v-if="meaningText || avgTime || conversionRate !== null"
        class="flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-n-slate-11"
      >
        <span
          v-if="meaningText"
          class="px-1.5 py-0.5 rounded-md bg-n-alpha-2 text-n-slate-11"
          data-test="stage-meaning"
          :title="
            stage.ai_description ||
            t('CRM_FUNNELS.BOARD.MEANING_TITLE', { meaning: meaningText })
          "
        >
          {{ meaningText }}
        </span>
        <span
          v-if="avgTime"
          class="inline-flex items-center gap-1"
          :title="t('CRM_FUNNELS.BOARD.AVG_TIME_TITLE')"
        >
          <Icon icon="i-lucide-timer" class="size-3" />
          {{ t('CRM_FUNNELS.BOARD.AVG_TIME', { time: avgTime }) }}
        </span>
        <span
          v-if="conversionRate !== null"
          class="inline-flex items-center gap-1"
          :title="t('CRM_FUNNELS.BOARD.CONVERSION_TITLE')"
        >
          <Icon icon="i-lucide-arrow-right" class="size-3" />
          {{ t('CRM_FUNNELS.BOARD.CONVERSION', { rate: conversionRate }) }}
        </span>
      </div>
    </template>
    <template #item="{ element }">
      <TaskCard
        :task="element"
        :stages="canEdit ? stages : []"
        @open="task => emit('open', task)"
        @move-to="payload => emit('moveTo', payload)"
      />
    </template>
  </BoardColumn>
</template>
