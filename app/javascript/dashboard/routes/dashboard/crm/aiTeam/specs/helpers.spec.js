import {
  AGENT_GROUPS,
  AGENT_KINDS,
  addLearningRun,
  agentNameKey,
  auditorSetupRoute,
  curatorSetupRoute,
  curatorTabOf,
  decisionLabel,
  decisionOf,
  imagesAsLinks,
  isKnownAction,
  isLearning,
  itemDetails,
  learningRunsOf,
  leadDetails,
  leadNote,
  listsOf,
  markDecision,
  keyOf,
  mergeMessages,
  movedSetupOf,
  sortThreads,
  upsertThread,
  whoKey,
} from '../helpers';

describe('Equipe de IA helpers', () => {
  it('turns every image into a link, also inside a link or a table', () => {
    const box = document.createElement('div');
    box.innerHTML = imagesAsLinks(
      '<p><a href="https://site.example"><img src="https://evil.example/a.png" alt="selo"></a></p>' +
        '<table><tbody><tr><td><img src="//evil.example/b.png"></td></tr></tbody></table>' +
        '<p><strong>fica</strong></p>'
    );

    expect(box.querySelector('img')).toBe(null);
    expect(
      [...box.querySelectorAll('a')].map(a => a.getAttribute('href'))
    ).toEqual(['https://site.example', '//evil.example/b.png']);
    expect(box.querySelector('a').textContent).toBe('selo');
    expect(box.querySelector('td a').textContent).toBe('//evil.example/b.png');
    expect(box.querySelector('strong').textContent).toBe('fica');
  });

  it('names the agents and the @IA assistant, and nothing else', () => {
    expect(agentNameKey('analyst')).toBe('CRM_AI_TEAM.AGENTS.ANALYST.NAME');
    expect(agentNameKey('assistant')).toBe('CRM_AI_TEAM.AGENTS.ASSISTANT.NAME');
    expect(agentNameKey('hacker')).toBe('');
    expect(agentNameKey('auditor')).toBe('CRM_AI_TEAM.AGENTS.AUDITOR.NAME');
    // The Treinador answers as the Curador, Auditor e Treinador.
    expect(agentNameKey('trainer')).toBe('CRM_AI_TEAM.AGENTS.CURATOR.NAME');
    expect(auditorSetupRoute()).toEqual({
      name: 'activity_log_ratings',
      query: { configurar: 'auditor' },
    });
    expect(keyOf('done', ['done'])).toBe('DONE');
    expect(keyOf('other', ['done'])).toBe('');
  });

  it('knows where each thing of the old Curador card is set now', () => {
    expect(curatorSetupRoute()).toEqual({
      name: 'crm_ai_knowledge',
      query: { configurar: 'curator', parte: undefined },
    });
    expect(curatorTabOf({ parte: 'analisar' })).toBe('analyze');
    expect(curatorTabOf({ parte: 'avaliar' })).toBe('general');
    expect(movedSetupOf({})).toBeNull();
    expect(movedSetupOf({ configurar: 'qualifier' })).toBeNull();
    expect(movedSetupOf({ configurar: 'auditor' })).toEqual(
      auditorSetupRoute()
    );
    expect(movedSetupOf({ configurar: 'curator', aba: 'avaliar' })).toEqual(
      auditorSetupRoute()
    );
    expect(movedSetupOf({ configurar: 'curator', aba: 'aprender' })).toEqual(
      curatorSetupRoute('aprender')
    );
    expect(movedSetupOf({ configurar: 'curator', aba: 'x' })).toEqual(
      curatorSetupRoute()
    );
  });

  it('puts every agent with a card in one area', () => {
    expect(AGENT_GROUPS.flatMap(group => group.kinds).sort()).toEqual([
      'analyst',
      'builder',
      'coordinator',
      'organizer',
      'prospector',
      'qualifier',
      'supervisor',
    ]);
  });

  it('says who may ask an agent, administrators only when unknown', () => {
    expect(whoKey('report_manage')).toBe(
      'CRM_AI_TEAM.SETTINGS.WHO_OPTIONS.REPORT_MANAGE'
    );
    expect(whoKey('contact_view,contact_edit')).toBe(
      'CRM_AI_TEAM.SETTINGS.WHO_OPTIONS.CONTACT_VIEW_EDIT'
    );
    expect(whoKey('ai_agent_manage')).toBe(
      'CRM_AI_TEAM.SETTINGS.WHO_OPTIONS.AI_AGENT_MANAGE'
    );
    expect(whoKey('anything')).toBe(
      'CRM_AI_TEAM.SETTINGS.WHO_OPTIONS.ADMINISTRATOR'
    );
  });

  it('keeps the newest chat on top, without its messages', () => {
    const threads = [
      { id: 1, last_message_at: 10, created_at: 1 },
      { id: 2, last_message_at: null, created_at: 20 },
    ];
    expect(sortThreads(threads).map(t => t.id)).toEqual([2, 1]);
    const updated = upsertThread(threads, {
      id: 1,
      last_message_at: 30,
      created_at: 1,
      messages: [{ id: 9 }],
    });
    expect(updated.map(t => t.id)).toEqual([1, 2]);
    expect(updated[0].messages).toBeUndefined();
  });

  it('adds only the new messages', () => {
    expect(
      mergeMessages([{ id: 1 }], [{ id: 1 }, { id: 2 }]).map(m => m.id)
    ).toEqual([1, 2]);
  });

  it('runs only the buttons it knows', () => {
    expect(isKnownAction({ type: 'link', route: 'home' })).toBe(true);
    expect(isKnownAction({ type: 'schedule', prompt: 'Resumo' })).toBe(true);
    expect(isKnownAction({ type: 'link' })).toBe(false);
    expect(isKnownAction({ type: 'send_whatsapp' })).toBe(false);
    expect(isKnownAction(null)).toBe(false);
    expect(isKnownAction({ type: 'list', items: [] })).toBe(true);
    expect(isKnownAction({ type: 'list' })).toBe(false);
    expect(isKnownAction({ type: 'changes', items: [] })).toBe(true);
    expect(isKnownAction({ type: 'changes' })).toBe(false);
    expect(isKnownAction({ type: 'approve', activity_id: 4 })).toBe(true);
    expect(isKnownAction({ type: 'approve' })).toBe(false);
    expect(isKnownAction({ type: 'reject', activity_id: 4 })).toBe(true);
    expect(isKnownAction({ type: 'ask', prompt: 'Primeiro contato' })).toBe(
      true
    );
    expect(isKnownAction({ type: 'ask' })).toBe(false);
  });

  it('reads and marks the decision of a proposal', () => {
    const actions = [
      { type: 'approve', activity_id: 4 },
      { type: 'list', items: [] },
      { type: 'reject', activity_id: 4 },
    ];
    expect(decisionOf(actions)).toBe('');
    const marked = markDecision(actions, 4, 'approved');
    expect(decisionOf(marked)).toBe('approved');
    expect(marked[1]).toEqual({ type: 'list', items: [] });
    expect(decisionOf(markDecision(actions, 9, 'rejected'))).toBe('');
  });

  it('writes the details of a company found without empty parts', () => {
    expect(
      leadDetails({
        name: '[TESTE] Clínica',
        phone: '+5521966777001',
        address: 'Rua A, 1',
      })
    ).toBe('+5521966777001 · Rua A, 1');
    expect(leadDetails({})).toBe('');
  });

  it('shows the note of a qualified lead and the text of a decision', () => {
    expect(leadNote({ note: 'Nota 81/100 · Quente' })).toBe(
      'Nota 81/100 · Quente'
    );
    expect(leadNote({ name: '[TESTE] Clínica' })).toBe('');
    const actions = [
      { type: 'approve', done_label: 'Enviado', activity_id: 4 },
      { type: 'reject', activity_id: 4 },
    ];
    expect(decisionLabel(actions, 'approved')).toBe('Enviado');
    expect(decisionLabel(actions, 'rejected')).toBe('');
    expect(decisionLabel(null, 'approved')).toBe('');
  });

  it('prefers the own detail of an item of a list', () => {
    expect(itemDetails({ name: '#12', detail: 'Site · há 3 h' })).toBe(
      'Site · há 3 h'
    );
    expect(itemDetails({ name: '[TESTE] A', phone: '+5521966777001' })).toBe(
      '+5521966777001'
    );
    expect(itemDetails(null)).toBe('');
  });

  it('finds every list of an answer with its place among the buttons', () => {
    const actions = [
      { type: 'list', label: 'A', items: [] },
      { type: 'link', label: 'B', route: 'x' },
      { type: 'list', label: 'C', items: [{ name: 'c' }] },
      { type: 'list', label: 'D' },
    ];
    expect(listsOf(actions).map(({ label, index }) => [label, index])).toEqual([
      ['A', 0],
      ['C', 2],
    ]);
    expect(listsOf(null)).toEqual([]);
  });

  it('follows the readings of the Curador de conhecimento', () => {
    expect(AGENT_KINDS).toContain('curator');
    expect(agentNameKey('curator')).toBe('CRM_AI_TEAM.AGENTS.CURATOR.NAME');
    const actions = [
      { type: 'link', route: 'crm_ai_knowledge' },
      { type: 'learning_run', run_id: 4, state: 'running' },
      { type: 'learning_run' },
    ];
    expect(learningRunsOf(actions)).toEqual([actions[1]]);
    // A reading is shown on its own, never as a button.
    expect(isKnownAction(actions[1])).toBe(false);
    expect(isLearning([{ actions }])).toBe(true);
    expect(isLearning([{ actions: [{ ...actions[1], state: 'done' }] }])).toBe(
      false
    );
    expect(addLearningRun([], 7)).toEqual([
      { type: 'learning_run', run_id: 7, state: 'running' },
    ]);
    expect(addLearningRun(actions, 4)).toBe(actions);
    expect(addLearningRun(actions, null)).toBe(actions);
  });
});
