<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Draggable from 'vuedraggable';
import Button from 'dashboard/components-next/button/Button.vue';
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

const hasMore = computed(() => props.column.tasks.length < props.column.total);

const avgTime = computed(() => {
  const seconds = props.stageMetrics?.avg_time_in_stage;
  return seconds === null || seconds === undefined ? '' : duration(seconds);
});

const conversionRate = computed(() => {
  const rate = props.stageMetrics?.conversion_rate;
  return rate === null || rate === undefined ? null : Math.round(rate);
});

// vuedraggable already moved the card in the arrays; the board saves it.
const onChange = event => {
  const change = event.added || event.moved;
  if (!change) return;
  emit('move', {
    task: change.element,
    toStageId: props.stage.id,
    newIndex: change.newIndex,
  });
};
</script>

<template>
  <section
    class="flex flex-col flex-shrink-0 w-72 max-h-full rounded-xl bg-n-alpha-1"
    :aria-label="stage.name"
    :data-stage-id="stage.id"
  >
    <header class="flex flex-col gap-1 px-3 pt-3 pb-2">
      <div class="flex items-center min-w-0 gap-2">
        <span
          class="flex-shrink-0 rounded-full size-2.5"
          :style="{ backgroundColor: stage.color }"
        />
        <h2 class="text-sm font-medium truncate text-n-slate-12 mb-0">
          {{ stage.name }}
        </h2>
        <span
          class="text-xs tabular-nums text-n-slate-11"
          :title="
            t(
              'CRM_FUNNELS.BOARD.TASKS_IN_STAGE',
              { count: column.total },
              column.total
            )
          "
        >
          {{ column.total }}
        </span>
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
          :title="
            t('CRM_FUNNELS.BOARD.ADD_TASK_TO_STAGE', { stage: stage.name })
          "
          @click="emit('add', stage)"
        />
      </div>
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
    </header>
    <div class="relative flex flex-col flex-1 min-h-0 overflow-y-auto">
      <Draggable
        :list="column.tasks"
        item-key="id"
        group="crm-funnel-tasks"
        ghost-class="opacity-40"
        :disabled="!canEdit"
        :animation="150"
        :delay="250"
        delay-on-touch-only
        :touch-start-threshold="5"
        filter="[data-no-drag]"
        :prevent-on-filter="false"
        class="flex flex-col flex-grow flex-shrink-0 gap-2 px-2 pb-2 min-h-24"
        @change="onChange"
      >
        <template #item="{ element }">
          <TaskCard
            :task="element"
            :stages="canEdit ? stages : []"
            @open="task => emit('open', task)"
            @move-to="payload => emit('moveTo', payload)"
          />
        </template>
      </Draggable>
      <p
        v-if="!column.tasks.length"
        class="absolute p-3 text-xs text-center border border-dashed rounded-lg pointer-events-none inset-x-2 top-0 border-n-weak text-n-slate-10 mb-0"
      >
        {{
          isFiltered
            ? t('CRM_FUNNELS.BOARD.EMPTY_FILTERED')
            : t('CRM_FUNNELS.BOARD.EMPTY_COLUMN')
        }}
      </p>
      <div v-if="hasMore" class="px-2 pb-2">
        <Button
          :label="t('CRM_FUNNELS.BOARD.LOAD_MORE')"
          size="xs"
          color="slate"
          variant="faded"
          type="button"
          class="w-full justify-center"
          :is-loading="isLoadingMore"
          :disabled="isLoadingMore"
          @click="emit('loadMore', stage)"
        />
      </div>
      <!-- On phones the menu button floats over the bottom of the screen; this
      space lets the last card scroll above it. -->
      <div class="flex-shrink-0 h-16 md:hidden" aria-hidden="true" />
    </div>
  </section>
</template>
