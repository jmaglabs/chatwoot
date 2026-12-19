import { flushPromises, mount } from '@vue/test-utils';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import AiAgentTest from '../components/AiAgentTest.vue';

vi.mock('dashboard/api/crmAiAgents', () => ({ default: { test: vi.fn() } }));

const config = { name: 'Luna', instructions: 'Oi' };

const answer = (overrides = {}) => ({
  data: {
    payload: {
      agent_id: 3,
      agent_name: 'Luna',
      reply: 'Olá! Como posso ajudar?',
      handoff: null,
      transfer: null,
      actions: [],
      error: null,
      model: 'gpt-6-luna',
      input_tokens: 120,
      output_tokens: 12,
      cost_cents: 0.02,
      latency_ms: 840,
      ...overrides,
    },
  },
});

const mountTest = (props = {}) =>
  mount(AiAgentTest, { props: { agentId: 3, config, ...props } });

const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const entries = wrapper =>
  wrapper.findAll('[data-testid="ai-agent-test-entry"]');

const say = async (wrapper, text) => {
  await find(wrapper, 'ai-agent-test-text').setValue(text);
  await wrapper.get('form').trigger('submit');
  await flushPromises();
};

describe('AI agent test', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAgentsAPI.test.mockResolvedValue(answer());
  });

  it('warns about the credits before anything is asked', () => {
    const wrapper = mountTest();

    expect(wrapper.text()).toContain('CRM_AI_AGENTS.TEST.NOTICE');
    expect(find(wrapper, 'ai-agent-test-draft').exists()).toBe(false);
    expect(CrmAiAgentsAPI.test).not.toHaveBeenCalled();
  });

  it('says it uses the form when that is not published', () => {
    const wrapper = mountTest({ isPublished: false });
    expect(find(wrapper, 'ai-agent-test-draft').exists()).toBe(true);
  });

  it('sends the conversation so far with what is on the form', async () => {
    const wrapper = mountTest();
    await say(wrapper, ' Oi ');
    expect(CrmAiAgentsAPI.test).toHaveBeenCalledWith(3, {
      messages: [{ role: 'user', content: 'Oi' }],
      config,
      answering_id: null,
      transfers: 0,
    });
    expect(entries(wrapper)).toHaveLength(2);
    expect(wrapper.text()).toContain('Olá! Como posso ajudar?');
    expect(find(wrapper, 'ai-agent-test-usage').exists()).toBe(true);
    expect(find(wrapper, 'ai-agent-test-cost').exists()).toBe(true);

    await say(wrapper, 'Quero comprar');
    expect(CrmAiAgentsAPI.test.mock.lastCall[1].messages).toEqual([
      { role: 'user', content: 'Oi' },
      { role: 'assistant', content: 'Olá! Como posso ajudar?' },
      { role: 'user', content: 'Quero comprar' },
    ]);
  });

  it('says which reply limit was used: of the inbox or the default', async () => {
    CrmAiAgentsAPI.test.mockResolvedValueOnce(
      answer({ reply_limit: { value: 15, inbox_name: 'Site' } })
    );
    const wrapper = mountTest();
    expect(find(wrapper, 'ai-agent-test-limit').exists()).toBe(false);
    await say(wrapper, 'Oi');
    expect(find(wrapper, 'ai-agent-test-limit').text()).toBe(
      'CRM_AI_AGENTS.TEST.LIMIT_INBOX'
    );

    CrmAiAgentsAPI.test.mockResolvedValueOnce(
      answer({ reply_limit: { value: 20, inbox_name: null } })
    );
    await say(wrapper, 'E agora?');
    expect(find(wrapper, 'ai-agent-test-limit').text()).toBe(
      'CRM_AI_AGENTS.TEST.LIMIT_DEFAULT'
    );
  });

  it('asks once while the answer is on its way', async () => {
    let finish;
    CrmAiAgentsAPI.test.mockReturnValue(
      new Promise(resolve => {
        finish = resolve;
      })
    );
    const wrapper = mountTest();
    await say(wrapper, 'Oi');
    await say(wrapper, 'Oi de novo');
    expect(CrmAiAgentsAPI.test).toHaveBeenCalledTimes(1);

    finish(answer());
    await flushPromises();
    expect(entries(wrapper)).toHaveLength(2);
  });

  it('goes on with the agent that received the conversation', async () => {
    CrmAiAgentsAPI.test
      .mockResolvedValueOnce(
        answer({
          reply: null,
          transfer: { agent_id: 4, agent_name: 'Sol', summary: 'Boleto' },
        })
      )
      .mockResolvedValueOnce(
        answer({ agent_id: 4, agent_name: 'Sol', reply: 'Aqui é a Sol.' })
      );
    const wrapper = mountTest();
    await say(wrapper, 'Preciso do boleto');

    expect(CrmAiAgentsAPI.test).toHaveBeenCalledTimes(2);
    expect(CrmAiAgentsAPI.test.mock.lastCall[1]).toMatchObject({
      messages: [{ role: 'user', content: 'Preciso do boleto' }],
      answering_id: 4,
      transfers: 1,
    });
    expect(find(wrapper, 'ai-agent-test-transfer').text()).toContain('Boleto');

    await say(wrapper, 'Obrigado');
    expect(CrmAiAgentsAPI.test.mock.lastCall[1].answering_id).toBe(4);
  });

  it('shows the actions it would do and ends at the hand-off', async () => {
    CrmAiAgentsAPI.test.mockResolvedValue(
      answer({
        reply: null,
        handoff: {
          reason: 'customer_asked',
          summary: 'Quer falar com alguém',
          message: 'Um momento.',
        },
        actions: [
          { action: 'move_card', detail: 'Proposta', valid: true },
          { action: 'open_case', detail: null, valid: false },
        ],
      })
    );
    const wrapper = mountTest();
    await say(wrapper, 'Quero uma pessoa');

    const actions = wrapper.findAll('[data-testid="ai-agent-test-action"]');
    expect(actions.map(item => item.text())).toEqual([
      'CRM_AI_AGENTS.TEST.ACTION',
      'CRM_AI_AGENTS.TEST.ACTION_INVALID',
    ]);
    expect(find(wrapper, 'ai-agent-test-handoff').exists()).toBe(true);
    expect(find(wrapper, 'ai-agent-test-over').exists()).toBe(true);
    expect(
      find(wrapper, 'ai-agent-test-text').attributes('disabled')
    ).toBeDefined();

    await find(wrapper, 'ai-agent-test-restart').trigger('click');
    expect(entries(wrapper)).toHaveLength(0);
    expect(find(wrapper, 'ai-agent-test-over').exists()).toBe(false);
  });

  it('gives the message back when the test fails', async () => {
    CrmAiAgentsAPI.test.mockRejectedValue({
      response: { data: { message: 'Muitos testes seguidos.' } },
    });
    const wrapper = mountTest();
    await say(wrapper, 'Oi');

    expect(find(wrapper, 'ai-agent-test-error').text()).toBe(
      'Muitos testes seguidos.'
    );
    expect(entries(wrapper)).toHaveLength(0);
    expect(find(wrapper, 'ai-agent-test-text').element.value).toBe('Oi');
  });

  it('says why the AI gave no answer', async () => {
    CrmAiAgentsAPI.test.mockResolvedValue(
      answer({ reply: null, error: 'empty_reply' })
    );
    const wrapper = mountTest();
    await say(wrapper, 'Oi');
    expect(find(wrapper, 'ai-agent-test-result-error').text()).toBe(
      'CRM_AI_AGENTS.TEST.ERROR_EMPTY'
    );
  });
});
