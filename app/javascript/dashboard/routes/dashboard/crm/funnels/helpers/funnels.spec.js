import {
  agentName,
  assignableAgents,
  forgetLastFunnelId,
  getLastFunnelId,
  pickFunnel,
  setLastFunnelId,
  sortByName,
} from './funnels';

const ANA = { id: 7, name: 'Ana Lima', role: 'agent' };
const BRUNO = { id: 8, name: 'bruno', available_name: 'Bruno', role: 'agent' };
const CARLA = { id: 9, name: 'Carla', role: 'administrator' };

describe('last funnel used', () => {
  beforeEach(() => {
    window.localStorage.clear();
  });

  it('is remembered for each account', () => {
    expect(getLastFunnelId(1)).toBeNull();

    setLastFunnelId(1, 5);
    setLastFunnelId(2, '8');

    expect(getLastFunnelId(1)).toBe(5);
    expect(getLastFunnelId(2)).toBe(8);
  });

  it('is forgotten only when that funnel is deleted', () => {
    setLastFunnelId(1, 5);

    forgetLastFunnelId(1, 6);
    expect(getLastFunnelId(1)).toBe(5);

    forgetLastFunnelId(1, 5);
    expect(getLastFunnelId(1)).toBeNull();
  });

  it('ignores broken values', () => {
    window.localStorage.setItem('crmLastFunnel', 'not json');
    expect(getLastFunnelId(1)).toBeNull();
  });
});

describe('pickFunnel', () => {
  const funnels = [{ id: 3 }, { id: 4 }];

  it('opens the last funnel used when it is still visible', () => {
    expect(pickFunnel(funnels, 4)).toEqual({ id: 4 });
  });

  it('opens the first funnel otherwise', () => {
    expect(pickFunnel(funnels, 99)).toEqual({ id: 3 });
    expect(pickFunnel(funnels, null)).toEqual({ id: 3 });
  });

  it('returns nothing when there is no funnel', () => {
    expect(pickFunnel([], 4)).toBeNull();
  });
});

describe('assignableAgents', () => {
  const agents = [ANA, BRUNO, CARLA];

  it('offers everyone when the funnel has no agents', () => {
    expect(assignableAgents(agents, { member_ids: [] })).toEqual(agents);
  });

  it('offers the funnel agents and the administrators', () => {
    expect(assignableAgents(agents, { member_ids: [8] })).toEqual([
      BRUNO,
      CARLA,
    ]);
  });
});

describe('agent names', () => {
  it('prefers the display name', () => {
    expect(agentName(BRUNO)).toBe('Bruno');
    expect(agentName(ANA)).toBe('Ana Lima');
    expect(agentName(null)).toBe('');
  });

  it('sorts by name without changing the list', () => {
    const list = [CARLA, BRUNO, ANA];

    expect(sortByName(list).map(agent => agent.id)).toEqual([7, 8, 9]);
    expect(list.map(agent => agent.id)).toEqual([9, 8, 7]);
  });
});
