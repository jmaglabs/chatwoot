<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useDebounceFn } from '@vueuse/core';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { CRM_EDIT_PERMISSIONS } from 'dashboard/constants/permissions';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import FilterMenu from '../components/FilterMenu.vue';
import FunnelColumn from '../components/FunnelColumn.vue';
import FunnelFilters from '../components/FunnelFilters.vue';
import FunnelMetricsStrip from '../components/FunnelMetricsStrip.vue';
import { useFunnelBoard } from '../composables/useFunnelBoard';
import { hasActiveFilters } from '../helpers/boardState';
import {
  DEFAULT_METRIC_PERIOD,
  METRICS_REFRESH_DELAY_MS,
  ROUTES,
} from '../helpers/constants';
import {
  assignableAgents,
  setLastFunnelId,
  sortByName,
} from '../helpers/funnels';

const { t } = useI18n();
const router = useRouter();
const store = useStore();
const { accountId, route, accountScopedRoute } = useAccount();
const currentRole = useMapGetter('getCurrentRole');
const currentUserId = useMapGetter('getCurrentUserID');
const allAgents = useMapGetter('agents/getAgents');

const { can } = usePolicy();

const isAdmin = computed(() => currentRole.value === 'administrator');
const canEdit = computed(() => can(CRM_EDIT_PERMISSIONS));
const funnelId = computed(() => Number(route.params.funnelId));
const filters = ref({ q: '', assigneeId: null, priority: null, mine: false });
const period = ref(DEFAULT_METRIC_PERIOD);
const metrics = ref(null);
const metricsError = ref(false);
const metricsRequest = useAbortableRequest();
const funnels = ref([]);

const loadMetrics = async () => {
  try {
    const response = await metricsRequest.run(signal =>
      CrmFunnelsAPI.getMetrics(funnelId.value, period.value, signal)
    );
    if (!response) return;
    metrics.value = response.data;
    metricsError.value = false;
  } catch (error) {
    metricsError.value = true;
  }
};

// Numbers are recalculated once, a little after the last change on the board.
const refreshMetricsLater = useDebounceFn(
  loadMetrics,
  METRICS_REFRESH_DELAY_MS
);

const {
  funnel,
  stages,
  columns,
  isLoading,
  hasError,
  loadingMore,
  load,
  reloadTasks,
  loadMore,
  moveTask,
  moveTaskToStage,
} = useFunnelBoard({
  funnelId,
  filters,
  currentUserId,
  onChange: refreshMetricsLater,
});

const agents = computed(() =>
  sortByName(assignableAgents(allAgents.value, funnel.value))
);

const isFiltered = computed(() => hasActiveFilters(filters.value));

const stageMetrics = computed(() =>
  Object.fromEntries((metrics.value?.stages || []).map(item => [item.id, item]))
);

const funnelItems = computed(() => [
  ...funnels.value.map(item => ({
    label: item.name,
    value: item.id,
    action: 'open',
    isSelected: item.id === funnelId.value,
  })),
  {
    label: t('CRM_FUNNELS.BOARD.FUNNEL_LIST'),
    value: 'list',
    action: 'list',
    icon: 'i-lucide-list',
  },
  ...(isAdmin.value
    ? [
        {
          label: t('CRM_FUNNELS.BOARD.MANAGE_FUNNELS'),
          value: 'manage',
          action: 'manage',
          icon: 'i-lucide-settings-2',
        },
      ]
    : []),
]);

const switcherLabel = computed(
  () => funnel.value?.name || t('CRM_FUNNELS.BOARD.SWITCH_FUNNEL')
);

const onFunnelSelect = item => {
  if (item.action === 'manage') {
    router.push(accountScopedRoute(ROUTES.MANAGE));
  } else if (item.action === 'list') {
    router.push(accountScopedRoute(ROUTES.INDEX));
  } else if (item.value !== funnelId.value) {
    router.push(accountScopedRoute(ROUTES.BOARD, { funnelId: item.value }));
  }
};

const openTask = task => {
  router.push(
    accountScopedRoute(ROUTES.TASK, {
      funnelId: funnelId.value,
      taskId: task.id,
    })
  );
};

const newTask = stage => {
  router.push(
    accountScopedRoute(
      ROUTES.TASK_NEW,
      { funnelId: funnelId.value },
      stage ? { stage_id: stage.id } : {}
    )
  );
};

const loadFunnels = async () => {
  try {
    const { data } = await CrmFunnelsAPI.get();
    funnels.value = data.payload || [];
  } catch (error) {
    // The switcher keeps showing the current funnel only.
  }
};

watch(
  funnelId,
  value => {
    if (!value) return;
    metrics.value = null;
    metricsError.value = false;
    load();
    loadMetrics();
  },
  { immediate: true }
);

watch(funnel, value => {
  if (value?.id === funnelId.value) setLastFunnelId(accountId.value, value.id);
});

watch(filters, () => reloadTasks());
watch(period, () => loadMetrics());

onMounted(() => {
  loadFunnels();
  store.dispatch('agents/get');
});
</script>

<template>
  <main
    class="flex flex-col flex-1 h-full min-w-0 gap-3 px-5 pt-4 pb-3 overflow-hidden bg-n-surface-1"
  >
    <header class="flex flex-wrap items-center flex-shrink-0 gap-2">
      <FilterMenu
        :label="switcherLabel"
        icon="i-lucide-square-kanban"
        :items="funnelItems"
        :show-search="funnelItems.length > 8"
        :title="t('CRM_FUNNELS.BOARD.SWITCH_FUNNEL')"
        active
        @select="onFunnelSelect"
      />
      <p
        v-if="funnel?.description"
        class="min-w-0 text-sm truncate text-n-slate-11 mb-0 max-w-md"
        :title="funnel.description"
      >
        {{ funnel.description }}
      </p>
      <div class="flex items-center gap-2 ms-auto">
        <Button
          v-if="canEdit"
          :label="t('CRM_FUNNELS.BOARD.NEW_TASK')"
          icon="i-lucide-plus"
          size="sm"
          type="button"
          :disabled="!funnel"
          @click="newTask()"
        />
        <Button
          v-if="isAdmin"
          icon="i-lucide-settings"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          :aria-label="t('CRM_FUNNELS.BOARD.SETTINGS')"
          :title="t('CRM_FUNNELS.BOARD.SETTINGS')"
          @click="
            router.push(accountScopedRoute(ROUTES.SETTINGS, { funnelId }))
          "
        />
      </div>
    </header>

    <div
      v-if="isLoading && !funnel"
      class="flex items-center justify-center flex-1"
    >
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center justify-center flex-1 gap-3 text-center"
    >
      <p role="alert" class="text-sm text-n-ruby-11 mb-0">
        {{ t('CRM_FUNNELS.BOARD.LOAD_ERROR') }}
      </p>
      <div class="flex items-center gap-2">
        <Button
          :label="t('CRM_FUNNELS.RETRY')"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          @click="load"
        />
        <Button
          :label="t('CRM_FUNNELS.BOARD.ALL_FUNNELS')"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          @click="router.push(accountScopedRoute(ROUTES.INDEX))"
        />
      </div>
    </div>
    <template v-else-if="funnel">
      <FunnelMetricsStrip
        v-model:period="period"
        class="flex-shrink-0"
        :metrics="metrics"
        :stages="stages"
        :has-error="metricsError"
      />
      <FunnelFilters v-model="filters" class="flex-shrink-0" :agents="agents" />
      <div
        class="flex items-start flex-1 min-h-0 gap-3 pb-2 overflow-x-auto"
        :aria-busy="isLoading ? 'true' : 'false'"
      >
        <FunnelColumn
          v-for="stage in stages"
          :key="stage.id"
          class="h-full"
          :stage="stage"
          :column="columns[stage.id] || { tasks: [], total: 0, page: 1 }"
          :stage-metrics="stageMetrics[stage.id] || null"
          :is-loading-more="!!loadingMore[stage.id]"
          :is-filtered="isFiltered"
          :stages="stages"
          :can-edit="canEdit"
          @move="moveTask"
          @move-to="({ task, stageId }) => moveTaskToStage(task, stageId)"
          @open="openTask"
          @add="newTask"
          @load-more="item => loadMore(item.id)"
        />
      </div>
    </template>
  </main>
</template>
