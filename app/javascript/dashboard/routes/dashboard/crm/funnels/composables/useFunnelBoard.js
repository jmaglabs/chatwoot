import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useEmitter } from 'dashboard/composables/emitter';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import {
  appendPage,
  applyTask,
  buildColumns,
  filterParams,
  isStale,
  locateTask,
  matchesFilters,
  removeTask,
  restoreTask,
  serverIndexFor,
  settleMove,
  shiftTotals,
} from '../helpers/boardState';

const DELETED = Symbol('deleted');

export const apiErrorMessage = (error, fallback) =>
  error?.response?.data?.message || fallback;

// State of one funnel board: the funnel, its columns of cards, drag and drop
// with optimistic updates and the realtime events of other users.
export const useFunnelBoard = ({
  funnelId,
  filters,
  currentUserId,
  onChange = () => {},
}) => {
  const { t } = useI18n();
  const funnel = ref(null);
  const columns = ref({});
  const isLoading = ref(false);
  const hasError = ref(false);
  const loadingMore = ref({});
  const tasksRequest = useAbortableRequest();

  // Cards being saved after a drag. Events about them wait until the save
  // finishes; the user's own events are already covered by the response.
  const pendingTaskIds = new Set();
  const deferredEvents = new Map();
  let loadCount = 0;

  const stages = computed(() => funnel.value?.stages || []);

  const fetchTasks = () =>
    tasksRequest.run(signal =>
      CrmFunnelsAPI.getTasks(
        funnelId.value,
        filterParams(filters.value),
        signal
      )
    );

  const applyTasksResponse = response => {
    const { payload = [], meta = {} } = response.data;
    columns.value = buildColumns(stages.value, payload, meta.stage_counts);
  };

  const load = async () => {
    loadCount += 1;
    const current = loadCount;
    isLoading.value = true;
    hasError.value = false;
    try {
      const [funnelResponse, tasksResponse] = await Promise.all([
        CrmFunnelsAPI.show(funnelId.value),
        fetchTasks(),
      ]);
      if (current !== loadCount) return;
      funnel.value = funnelResponse.data;
      if (tasksResponse) applyTasksResponse(tasksResponse);
    } catch (error) {
      if (current !== loadCount) return;
      funnel.value = null;
      columns.value = {};
      hasError.value = true;
    } finally {
      if (current === loadCount) isLoading.value = false;
    }
  };

  const reloadTasks = async () => {
    if (!funnel.value) {
      // Filters changed while the board was still loading: start over so the
      // cards match the new filters.
      if (isLoading.value) await load();
      return;
    }
    try {
      const response = await fetchTasks();
      if (response) applyTasksResponse(response);
    } catch (error) {
      useAlert(t('CRM_FUNNELS.BOARD.LOAD_ERROR'));
    }
  };

  const loadMore = async stageId => {
    const column = columns.value[stageId];
    if (!column || loadingMore.value[stageId]) return;

    loadingMore.value = { ...loadingMore.value, [stageId]: true };
    try {
      const { data } = await CrmFunnelsAPI.getTasks(funnelId.value, {
        ...filterParams(filters.value),
        stage_id: stageId,
        page: column.page + 1,
      });
      appendPage(column, data.payload || []);
      column.page += 1;
      const total = data.meta?.stage_counts?.[stageId];
      if (total !== undefined) column.total = Number(total);
    } catch (error) {
      useAlert(t('CRM_FUNNELS.BOARD.LOAD_MORE_ERROR'));
    } finally {
      loadingMore.value = { ...loadingMore.value, [stageId]: false };
    }
  };

  const applyRemoteTask = task => {
    if (isStale(columns.value, task)) return;
    applyTask(columns.value, task, {
      visible: matchesFilters(task, filters.value, currentUserId.value),
    });
    onChange();
  };

  const flushDeferred = taskId => {
    const deferred = deferredEvents.get(taskId);
    deferredEvents.delete(taskId);
    if (deferred === DELETED) {
      removeTask(columns.value, taskId);
      onChange();
    } else if (deferred) {
      applyRemoteTask(deferred);
    }
  };

  // Called after vuedraggable moved the card in the local arrays.
  const moveTask = async ({ task, toStageId, newIndex }) => {
    const target = columns.value[toStageId];
    if (!target) return;

    const fromStageId = task.stage_id;
    const oldPosition = task.position;
    const position = serverIndexFor(
      target.tasks,
      newIndex,
      task,
      fromStageId === toStageId
    );
    shiftTotals(columns.value, fromStageId, toStageId);
    pendingTaskIds.add(task.id);

    try {
      const { data } = await CrmFunnelsAPI.moveTask(funnelId.value, task.id, {
        stageId: toStageId,
        position,
      });
      settleMove(columns.value, data, fromStageId, oldPosition);
      onChange();
    } catch (error) {
      shiftTotals(columns.value, toStageId, fromStageId);
      if (error?.response?.status === 404) {
        removeTask(columns.value, task.id);
      } else {
        task.position = oldPosition;
        restoreTask(columns.value, task, fromStageId);
      }
      useAlert(t('CRM_FUNNELS.BOARD.MOVE_ERROR'));
    } finally {
      pendingTaskIds.delete(task.id);
      flushDeferred(task.id);
    }
  };

  // "Move to stage…" without dragging: the card goes to the top of the other
  // column, then it is saved like a drag.
  const moveTaskToStage = (task, toStageId) => {
    const found = locateTask(columns.value, task.id);
    const target = columns.value[toStageId];
    if (!found || !target || found.stageId === toStageId) return null;

    found.column.tasks.splice(found.index, 1);
    target.tasks.unshift(found.task);
    return moveTask({ task: found.task, toStageId, newIndex: 0 });
  };

  const isOtherFunnel = eventFunnelId =>
    !funnel.value || Number(eventFunnelId) !== Number(funnelId.value);

  const onTaskChanged = ({
    funnel_id: eventFunnelId,
    task,
    performer,
  } = {}) => {
    if (!task || isOtherFunnel(eventFunnelId)) return;
    if (pendingTaskIds.has(task.id)) {
      if (performer?.id !== currentUserId.value) {
        deferredEvents.set(task.id, task);
      }
      return;
    }
    applyRemoteTask(task);
  };

  const onTaskDeleted = ({ funnel_id: eventFunnelId, task } = {}) => {
    if (!task || isOtherFunnel(eventFunnelId)) return;
    if (pendingTaskIds.has(task.id)) {
      deferredEvents.set(task.id, DELETED);
      return;
    }
    removeTask(columns.value, task.id);
    onChange();
  };

  useEmitter(BUS_EVENTS.CRM_TASK_CREATED, onTaskChanged);
  useEmitter(BUS_EVENTS.CRM_TASK_UPDATED, onTaskChanged);
  useEmitter(BUS_EVENTS.CRM_TASK_DELETED, onTaskDeleted);
  useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, () => {
    reloadTasks();
    onChange();
  });

  return {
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
    onTaskChanged,
    onTaskDeleted,
  };
};
