import { defineComponent, ref } from 'vue';
import { mount } from '@vue/test-utils';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import { useAlert } from 'dashboard/composables';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { useFunnelBoard } from './useFunnelBoard';

vi.mock('dashboard/api/crmFunnels', () => ({
  default: { show: vi.fn(), getTasks: vi.fn(), moveTask: vi.fn() },
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const CURRENT_USER_ID = 7;
const OTHER_USER = { id: 8, name: 'Bruna' };

const card = (id, stageId, position, extra = {}) => ({
  id,
  funnel_id: 3,
  stage_id: stageId,
  position,
  title: `Card ${id}`,
  assignee: null,
  priority: null,
  contact: null,
  updated_at: '2026-12-15T10:00:00Z',
  ...extra,
});

const ids = column => column.tasks.map(task => task.id);
const positions = column => column.tasks.map(task => task.position);

let wrapper;

const mountBoard = async ({ filters = {} } = {}) => {
  CrmFunnelsAPI.show.mockResolvedValue({
    data: { id: 3, stages: [{ id: 1 }, { id: 2 }] },
  });
  CrmFunnelsAPI.getTasks.mockResolvedValue({
    data: {
      payload: [card(11, 1, 0), card(12, 1, 1), card(21, 2, 0)],
      meta: { stage_counts: { 1: 2, 2: 1 } },
    },
  });

  let board;
  const onChange = vi.fn();
  const Host = defineComponent({
    setup() {
      board = useFunnelBoard({
        funnelId: ref(3),
        filters: ref(filters),
        currentUserId: ref(CURRENT_USER_ID),
        onChange,
      });
      return () => null;
    },
  });
  wrapper = mount(Host);
  await board.load();
  return { board, columns: board.columns.value, onChange };
};

// What vuedraggable does before it reports the change.
const drag = (columns, fromStageId, fromIndex, toStageId, toIndex) => {
  const [task] = columns[fromStageId].tasks.splice(fromIndex, 1);
  columns[toStageId].tasks.splice(toIndex, 0, task);
  return task;
};

describe('useFunnelBoard', () => {
  afterEach(() => {
    wrapper?.unmount();
  });

  it('loads the funnel with one column per stage', async () => {
    const { board, columns } = await mountBoard({ filters: { q: ' ana ' } });

    expect(board.funnel.value.id).toBe(3);
    expect(ids(columns[1])).toEqual([11, 12]);
    expect(ids(columns[2])).toEqual([21]);
    expect(CrmFunnelsAPI.getTasks).toHaveBeenCalledWith(
      3,
      { q: 'ana' },
      expect.any(Object)
    );
  });

  it('saves a drag between columns and keeps the server order', async () => {
    const { board, columns, onChange } = await mountBoard();
    const task = drag(columns, 1, 0, 2, 0);
    CrmFunnelsAPI.moveTask.mockResolvedValue({
      data: card(11, 2, 0, { updated_at: '2026-12-15T10:05:00Z' }),
    });

    await board.moveTask({ task, toStageId: 2, newIndex: 0 });

    expect(CrmFunnelsAPI.moveTask).toHaveBeenCalledWith(3, 11, {
      stageId: 2,
      position: 0,
    });
    expect(ids(columns[1])).toEqual([12]);
    expect(positions(columns[1])).toEqual([0]);
    expect(ids(columns[2])).toEqual([11, 21]);
    expect(positions(columns[2])).toEqual([0, 1]);
    expect(columns[1].total).toBe(1);
    expect(columns[2].total).toBe(2);
    expect(onChange).toHaveBeenCalled();
    expect(useAlert).not.toHaveBeenCalled();
  });

  it('moves a card to the top of another stage without a drag', async () => {
    const { board, columns } = await mountBoard();
    CrmFunnelsAPI.moveTask.mockResolvedValue({
      data: card(12, 2, 0, { updated_at: '2026-12-15T10:05:00Z' }),
    });

    await board.moveTaskToStage(columns[1].tasks[1], 2);

    expect(CrmFunnelsAPI.moveTask).toHaveBeenCalledWith(3, 12, {
      stageId: 2,
      position: 0,
    });
    expect(ids(columns[1])).toEqual([11]);
    expect(ids(columns[2])).toEqual([12, 21]);
    expect(positions(columns[2])).toEqual([0, 1]);
    expect(columns[1].total).toBe(1);
    expect(columns[2].total).toBe(2);
  });

  it('does nothing when the card is already in that stage', async () => {
    const { board, columns } = await mountBoard();

    expect(board.moveTaskToStage(columns[1].tasks[0], 1)).toBeNull();
    expect(CrmFunnelsAPI.moveTask).not.toHaveBeenCalled();
    expect(ids(columns[1])).toEqual([11, 12]);
  });

  it('puts the card back and warns when the move fails', async () => {
    const { board, columns } = await mountBoard();
    const task = drag(columns, 1, 1, 2, 1);
    CrmFunnelsAPI.moveTask.mockRejectedValue({ response: { status: 422 } });

    await board.moveTask({ task, toStageId: 2, newIndex: 1 });

    expect(ids(columns[1])).toEqual([11, 12]);
    expect(positions(columns[1])).toEqual([0, 1]);
    expect(ids(columns[2])).toEqual([21]);
    expect(columns[1].total).toBe(2);
    expect(columns[2].total).toBe(1);
    expect(useAlert).toHaveBeenCalledWith('CRM_FUNNELS.BOARD.MOVE_ERROR');
  });

  it('skips the echo of its own move and applies other changes after it', async () => {
    const { board, columns } = await mountBoard();
    let finishMove;
    CrmFunnelsAPI.moveTask.mockReturnValue(
      new Promise(resolve => {
        finishMove = resolve;
      })
    );
    const task = drag(columns, 1, 0, 2, 1);
    const moving = board.moveTask({ task, toStageId: 2, newIndex: 1 });

    emitter.emit(BUS_EVENTS.CRM_TASK_UPDATED, {
      funnel_id: 3,
      task: card(11, 2, 1, { updated_at: '2026-12-15T10:05:00Z' }),
      performer: { id: CURRENT_USER_ID },
    });
    emitter.emit(BUS_EVENTS.CRM_TASK_UPDATED, {
      funnel_id: 3,
      task: card(11, 2, 1, {
        title: 'Renamed',
        updated_at: '2026-12-15T10:06:00Z',
      }),
      performer: OTHER_USER,
    });

    expect(ids(columns[2])).toEqual([21, 11]);
    expect(columns[2].tasks[1].title).toBe('Card 11');

    finishMove({
      data: card(11, 2, 1, { updated_at: '2026-12-15T10:05:00Z' }),
    });
    await moving;

    expect(ids(columns[1])).toEqual([12]);
    expect(ids(columns[2])).toEqual([21, 11]);
    expect(columns[2].tasks[1].title).toBe('Renamed');
    expect(columns[2].total).toBe(2);
  });

  it('applies events of other users and ignores other funnels', async () => {
    const { columns } = await mountBoard();

    emitter.emit(BUS_EVENTS.CRM_TASK_CREATED, {
      funnel_id: 4,
      task: card(40, 1, 0),
    });
    emitter.emit(BUS_EVENTS.CRM_TASK_CREATED, {
      funnel_id: 3,
      task: card(13, 1, 0),
      performer: OTHER_USER,
    });
    emitter.emit(BUS_EVENTS.CRM_TASK_DELETED, {
      funnel_id: 3,
      task: { id: 21, funnel_id: 3, stage_id: 2 },
    });

    expect(ids(columns[1])).toEqual([13, 11, 12]);
    expect(positions(columns[1])).toEqual([0, 1, 2]);
    expect(ids(columns[2])).toEqual([]);
    expect(columns[1].total).toBe(3);
    expect(columns[2].total).toBe(0);
  });

  it('ignores events older than the card on the board', async () => {
    const { columns } = await mountBoard();

    emitter.emit(BUS_EVENTS.CRM_TASK_UPDATED, {
      funnel_id: 3,
      task: card(11, 2, 0, { updated_at: '2026-12-15T09:00:00Z' }),
      performer: OTHER_USER,
    });

    expect(ids(columns[1])).toEqual([11, 12]);
  });

  it('keeps new cards that do not match the filters out of the board', async () => {
    const { columns } = await mountBoard({ filters: { mine: true } });

    emitter.emit(BUS_EVENTS.CRM_TASK_CREATED, {
      funnel_id: 3,
      task: card(13, 1, 0, { assignee: { id: OTHER_USER.id } }),
      performer: OTHER_USER,
    });
    emitter.emit(BUS_EVENTS.CRM_TASK_CREATED, {
      funnel_id: 3,
      task: card(14, 1, 0, { assignee: { id: CURRENT_USER_ID } }),
      performer: OTHER_USER,
    });

    expect(ids(columns[1])).toEqual([14, 11, 12]);
    expect(columns[1].total).toBe(3);
  });
});
