import { HISTORY_TYPES, historyRows } from './history';

const stage = (id, name) => ({
  id,
  name,
  color: '#3B82F6',
  kind: 'open',
  position: id,
});

const NEW_LEAD = stage(1, 'Novo lead');
const PROPOSAL = stage(2, 'Proposta enviada');

const change = (id, from, to, changedAt, user = null) => ({
  id,
  from_stage: from,
  to_stage: to,
  user,
  changed_at: changedAt,
});

describe('historyRows', () => {
  it('returns an empty list when there is no history', () => {
    expect(historyRows(null)).toEqual([]);
    expect(historyRows({ stage_changes: [] })).toEqual([]);
  });

  it('lists the newest change first and marks the creation', () => {
    const rows = historyRows({
      created_at: '2026-12-10T10:00:00Z',
      stage_changes: [
        change(1, null, NEW_LEAD, '2026-12-10T10:00:01Z', {
          id: 7,
          name: 'Ana',
        }),
        change(2, NEW_LEAD, PROPOSAL, '2026-12-11T09:00:00Z'),
      ],
    });

    expect(rows.map(row => row.id)).toEqual([2, 1]);
    expect(rows[0]).toEqual({
      id: 2,
      type: HISTORY_TYPES.MOVED,
      from: NEW_LEAD,
      to: PROPOSAL,
      userName: '',
      changedAt: '2026-12-11T09:00:00Z',
    });
    expect(rows[1]).toMatchObject({
      type: HISTORY_TYPES.CREATED,
      to: NEW_LEAD,
      userName: 'Ana',
    });
  });

  it('shows a later change from a deleted stage as an entry', () => {
    const rows = historyRows({
      created_at: '2026-12-10T10:00:00Z',
      stage_changes: [
        change(1, null, NEW_LEAD, '2026-12-10T10:00:00Z'),
        change(2, null, PROPOSAL, '2026-12-12T15:30:00Z', {
          id: 8,
          name: 'Bruno',
        }),
      ],
    });

    expect(rows.map(row => row.type)).toEqual([
      HISTORY_TYPES.ENTERED,
      HISTORY_TYPES.CREATED,
    ]);
    expect(rows[0].userName).toBe('Bruno');
  });

  it('leaves out changes whose stage no longer exists', () => {
    const rows = historyRows({
      created_at: '2026-12-10T10:00:00Z',
      stage_changes: [
        change(1, null, NEW_LEAD, '2026-12-10T10:00:00Z'),
        change(2, NEW_LEAD, null, '2026-12-11T10:00:00Z'),
      ],
    });

    expect(rows.map(row => row.id)).toEqual([1]);
  });
});
