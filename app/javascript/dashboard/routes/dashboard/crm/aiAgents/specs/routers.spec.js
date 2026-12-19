import {
  buildRouter,
  emptyIntent,
  emptyRouter,
  formFromRouter,
  withAgent,
} from '../routers';

const agents = [
  { id: 3, name: 'Luna', routing_description: 'Vendas' },
  { id: 4, name: 'Nina', routing_description: 'Boletos' },
];

describe('routers', () => {
  it('starts with 60% of confidence, 8 messages and no provider', () => {
    expect(buildRouter(emptyRouter())).toEqual({
      name: '',
      provider: null,
      model: null,
      min_confidence: 60,
      context_messages: 8,
      fallback_agent_id: null,
      switch_message: '',
      intents: [],
    });
  });

  it('saves back what it opened, keeping a zero', () => {
    const saved = {
      name: 'Entrada',
      provider: 'openai',
      model: 'gpt-6-luna',
      min_confidence: 0,
      context_messages: 0,
      fallback_agent_id: 3,
      switch_message: 'Um momento.',
      intents: [
        {
          id: 9,
          agent_id: 4,
          name: 'Financeiro',
          description: 'Boletos',
          examples: ['meu boleto', 'segunda via'],
          stage_id: 7,
        },
      ],
    };
    const form = formFromRouter({ ...saved, id: 1, enabled: true });
    expect(buildRouter(form)).toEqual(saved);

    form.intents[0].examples = ' meu boleto \n\n  pix ';
    expect(buildRouter(form).intents[0].examples).toEqual([
      'meu boleto',
      'pix',
    ]);

    form.intents[0].stage_id = '';
    expect(buildRouter(form).intents[0].stage_id).toBeNull();
  });

  it('fills a subject with its agent, without touching what was written', () => {
    const filled = withAgent(emptyIntent(), 3, agents);
    expect(filled).toMatchObject({
      agent_id: 3,
      name: 'Luna',
      description: 'Vendas',
    });
    expect(withAgent(filled, 4, agents)).toMatchObject({
      agent_id: 4,
      name: 'Nina',
      description: 'Boletos',
    });
    expect(
      withAgent({ ...filled, name: 'Comercial' }, 4, agents)
    ).toMatchObject({ name: 'Comercial', description: 'Boletos' });
  });
});
