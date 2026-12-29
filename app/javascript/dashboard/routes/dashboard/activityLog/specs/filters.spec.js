import {
  changedQuery,
  hasFilters,
  periodOf,
  ratingsParams,
  ratingsQuery,
  timelineParams,
} from '../filters';

describe('filters of Registro de atividades', () => {
  beforeEach(() => vi.useFakeTimers({ now: new Date(2026, 11, 29, 10) }));
  afterEach(() => vi.useRealTimers());

  it('shows the last 30 days of everything by default', () => {
    expect(timelineParams({})).toEqual({
      since: '2026-11-30',
      until: '2026-12-29',
    });
    expect(hasFilters({})).toBe(false);
    expect(hasFilters({ tipo: 'ligacoes' })).toBe(false);
    expect(hasFilters({ quem: 'ia' })).toBe(true);
  });

  it.each([
    ['hoje', '2026-12-29'],
    ['7', '2026-12-23'],
    ['90', '2026-10-01'],
    ['outra', '2026-11-30'],
  ])('starts the period %s on %s', (periodo, since) => {
    expect(periodOf({ periodo })).toMatchObject({ since, until: '2026-12-29' });
  });

  it('takes chosen dates and refuses a wrong or too long period', () => {
    const chosen = (de, ate) => periodOf({ periodo: 'datas', de, ate });
    expect(chosen('2026-12-01', '2026-12-02')).toMatchObject({
      since: '2026-12-01',
      until: '2026-12-02',
      invalid: false,
    });
    expect(chosen('2026-12-02', '2026-12-01').invalid).toBe(true);
    expect(chosen('2025-12-01', '2026-12-02').invalid).toBe(true);
    expect(chosen('x', 'y')).toMatchObject({
      since: '2026-12-23',
      until: '2026-12-29',
    });
  });

  it.each([
    ['pessoas', 'people'],
    ['ia', 'ai'],
    ['automacoes', 'automation'],
    ['pessoa-4', 'user-4'],
    ['agente-9', 'agent-9'],
    ['pessoa-x', undefined],
  ])('asks the API who did it: %s', (quem, who) => {
    expect(timelineParams({ quem }).who).toBe(who);
  });

  it('searches and picks the kind of change in the settings only', () => {
    const query = { busca: 'ana', evento: 'Inbox' };
    expect(timelineParams({ ...query, tipo: 'configuracoes' })).toMatchObject({
      type: 'settings',
      q: 'ana',
      records: ['Inbox'],
    });
    expect(timelineParams({ ...query, tipo: 'vendas' })).not.toHaveProperty(
      'q'
    );
  });

  it('says who attended in the words of the ratings', () => {
    const params = quem => ratingsParams({ quem });
    expect(params('pessoa-4')).toMatchObject({
      handled_by: 'human',
      handler_id: '4',
    });
    expect(params('agente-9')).toMatchObject({
      handled_by: 'ai',
      handler_id: '9',
    });
    expect(params('pessoas').handled_by).toBe('human');
    expect(params('ia').handled_by).toBe('ai');
    expect(params('automacoes')).not.toHaveProperty('handled_by');
    expect(
      ratingsParams({ canal: 'ligacoes', nota: 'baixa', pagina: '3' })
    ).toMatchObject({ channel: 'call', score: 'low', page: 3 });
  });

  it.each([
    [undefined, 'rated'],
    ['com', 'rated'],
    ['outra', 'rated'],
    ['sem', 'unrated'],
    ['todas', undefined],
  ])('takes the score %s as %s', (nota, score) => {
    expect(ratingsParams({ nota }).score).toBe(score);
  });

  it('drops what no longer applies when a filter changes', () => {
    const query = { tipo: 'avaliacoes', canal: 'ligacoes', pagina: '3' };
    expect(changedQuery(query, { tipo: 'vendas' })).toEqual({ tipo: 'vendas' });
    expect(changedQuery(query, { nota: 'sem' })).toEqual({
      tipo: 'avaliacoes',
      canal: 'ligacoes',
      nota: 'sem',
    });
    expect(changedQuery(query, { pagina: 4 }).pagina).toBe(4);
    expect(
      changedQuery({ quem: 'automacoes' }, { tipo: 'avaliacoes' })
    ).toEqual({ tipo: 'avaliacoes' });
    expect(changedQuery(query, { nota: 'com' })).not.toHaveProperty('nota');
    expect(changedQuery(ratingsQuery('2026-12-28'), { periodo: '7' })).toEqual({
      periodo: '7',
    });
  });
});
