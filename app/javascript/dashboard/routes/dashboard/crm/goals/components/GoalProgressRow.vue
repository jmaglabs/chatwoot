<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { METRICS, barWidth, formatCents, progressLevel } from '../helpers';

// One person (or the whole team) in CRM > Metas: wins and value won this
// month, each against its goal when there is one. Administrators edit,
// delete or set the goal right here.
const props = defineProps({
  title: { type: String, required: true },
  hint: { type: String, default: '' },
  // { won_count, won_value_cents, goals: { won_count, won_value } }
  row: { type: Object, required: true },
  canManage: { type: Boolean, default: false },
  highlighted: { type: Boolean, default: false },
  // Goal id waiting for the delete confirmation.
  confirmingId: { type: Number, default: null },
  isDeleting: { type: Boolean, default: false },
});

const emit = defineEmits(['create', 'edit', 'delete', 'confirmDelete']);

const { t, locale } = useI18n();

const SEPARATOR = ' · ';

const LABELS = {
  won_count: () => t('CRM_GOALS.METRICS.WON_COUNT'),
  won_value: () => t('CRM_GOALS.METRICS.WON_VALUE'),
};

const format = (metric, number) =>
  metric === 'won_value'
    ? formatCents(number, locale.value)
    : new Intl.NumberFormat(String(locale.value).replace('_', '-')).format(
        number || 0
      );

const lines = computed(() =>
  METRICS.map(metric => {
    const goal = props.row.goals?.[metric] || null;
    const actual =
      metric === 'won_value' ? props.row.won_value_cents : props.row.won_count;
    return {
      metric,
      goal,
      label: LABELS[metric](),
      actual: format(metric, actual),
      target: goal ? format(metric, goal.target) : '',
      level: progressLevel(goal?.percent),
    };
  })
);
</script>

<template>
  <li
    data-testid="crm-goal-row"
    class="flex flex-col gap-3 px-4 py-3"
    :class="highlighted ? 'bg-n-alpha-1' : ''"
  >
    <div class="flex flex-col min-w-0">
      <span
        data-testid="crm-goal-row-title"
        class="text-sm font-medium break-words text-n-slate-12"
      >
        {{ title }}
      </span>
      <span v-if="hint" class="text-xs break-words text-n-slate-11">
        {{ hint }}
      </span>
    </div>

    <div class="grid gap-3 md:grid-cols-2">
      <div
        v-for="line in lines"
        :key="line.metric"
        :data-testid="`crm-goal-${line.metric}`"
        class="flex flex-col min-w-0 gap-1.5"
      >
        <div class="flex flex-wrap items-baseline justify-between gap-x-3">
          <span class="text-xs text-n-slate-11">{{ line.label }}</span>
          <span
            v-if="line.goal"
            data-testid="crm-goal-percent"
            class="text-xs font-medium tabular-nums"
            :class="
              line.level === 'done' ? 'text-n-teal-11' : 'text-n-slate-12'
            "
          >
            {{ t('CRM_GOALS.PERCENT', { percent: line.goal.percent }) }}
          </span>
        </div>
        <span
          data-testid="crm-goal-amount"
          class="text-sm break-words tabular-nums text-n-slate-12"
        >
          <template v-if="line.goal">
            {{
              t('CRM_GOALS.OF_TARGET', {
                actual: line.actual,
                target: line.target,
              })
            }}
          </template>
          <template v-else>
            {{ line.actual }}
            <span class="text-xs text-n-slate-11">
              {{ `${SEPARATOR}${t('CRM_GOALS.NO_GOAL')}` }}
            </span>
          </template>
        </span>
        <div
          v-if="line.goal"
          class="w-full h-1.5 overflow-hidden rounded-full bg-n-alpha-2"
          role="progressbar"
          :aria-label="line.label"
          aria-valuemin="0"
          aria-valuemax="100"
          :aria-valuenow="Math.min(line.goal.percent, 100)"
        >
          <div
            class="h-full rounded-full"
            :class="line.level === 'done' ? 'bg-n-teal-9' : 'bg-n-brand'"
            :style="{ width: `${barWidth(line.goal.percent)}%` }"
          />
        </div>
        <div v-if="canManage" class="flex flex-wrap items-center gap-2">
          <template v-if="line.goal && confirmingId === line.goal.id">
            <span class="text-xs text-n-slate-11">
              {{ t('CRM_GOALS.DELETE_CONFIRM') }}
            </span>
            <Button
              data-testid="crm-goal-confirm-delete"
              :label="t('CRM_GOALS.DELETE_GOAL')"
              color="ruby"
              size="xs"
              class="max-sm:min-h-11"
              type="button"
              :is-loading="isDeleting"
              @click="emit('confirmDelete', line.goal)"
            />
            <Button
              :label="t('CRM_GOALS.FORM.CANCEL')"
              color="slate"
              variant="ghost"
              size="xs"
              class="max-sm:min-h-11"
              type="button"
              @click="emit('delete', null)"
            />
          </template>
          <template v-else-if="line.goal">
            <Button
              data-testid="crm-goal-edit"
              :label="t('CRM_GOALS.EDIT_GOAL')"
              color="slate"
              variant="ghost"
              size="xs"
              class="max-sm:min-h-11"
              type="button"
              @click="emit('edit', { ...line.goal, metric: line.metric })"
            />
            <Button
              data-testid="crm-goal-delete"
              :label="t('CRM_GOALS.DELETE_GOAL')"
              color="ruby"
              variant="ghost"
              size="xs"
              class="max-sm:min-h-11"
              type="button"
              @click="emit('delete', line.goal)"
            />
          </template>
          <Button
            v-else
            data-testid="crm-goal-set"
            :label="t('CRM_GOALS.SET_GOAL')"
            color="slate"
            variant="ghost"
            size="xs"
            class="max-sm:min-h-11"
            type="button"
            @click="emit('create', line.metric)"
          />
        </div>
      </div>
    </div>
  </li>
</template>
