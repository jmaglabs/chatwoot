import { mount } from '@vue/test-utils';
import SetupProposal from '../SetupProposal.vue';

const PROPOSAL = {
  facts: ['Atende das 9h às 18h.', 'Fica no centro.'],
  articles: [{ title: 'Entrega', content: 'Entregamos em toda a cidade.' }],
  agent: {
    name: 'Atendimento',
    instructions: 'Responda com educação.',
    handoff_message: '',
  },
};

const mountProposal = (proposal = PROPOSAL, props = {}) =>
  mount(SetupProposal, { props: { proposal, ...props } });

const find = (wrapper, testId) => wrapper.find(`[data-testid="${testId}"]`);
const findAll = (wrapper, testId) =>
  wrapper.findAll(`[data-testid="${testId}"]`);

describe('Proposta do assistente', () => {
  it('shows every fact, article and the agent for review', () => {
    const wrapper = mountProposal();

    expect(findAll(wrapper, 'setup-proposal-fact')).toHaveLength(2);
    expect(findAll(wrapper, 'setup-proposal-article')).toHaveLength(1);
    expect(
      find(wrapper, 'setup-proposal-agent-name').find('input').element.value
    ).toBe('Atendimento');
    expect(wrapper.text()).toContain('CRM_SETUP.PROPOSAL.AGENT_OFF');
  });

  it('sends what the administrator edited, without empty items', async () => {
    const wrapper = mountProposal();
    await find(wrapper, 'setup-proposal-fact').find('button').trigger('click');
    await find(wrapper, 'setup-proposal-add-fact').trigger('click');
    await find(wrapper, 'setup-proposal-agent-name')
      .find('input')
      .setValue('  Loja  ');

    await find(wrapper, 'setup-proposal-create').trigger('click');

    expect(wrapper.emitted('create')[0][0]).toEqual({
      facts: ['Fica no centro.'],
      articles: [{ title: 'Entrega', content: 'Entregamos em toda a cidade.' }],
      agent: {
        name: 'Loja',
        instructions: 'Responda com educação.',
        handoff_message: '',
      },
    });
  });

  it('does not create without a name or with a half-written article', async () => {
    const wrapper = mountProposal({ ...PROPOSAL, agent: { name: '' } });
    expect(
      find(wrapper, 'setup-proposal-create').attributes('disabled')
    ).toBeDefined();

    await find(wrapper, 'setup-proposal-agent-name')
      .find('input')
      .setValue('Loja');
    await find(wrapper, 'setup-proposal-add-article').trigger('click');
    const added = findAll(wrapper, 'setup-proposal-article').at(-1);
    await added.find('input').setValue('Só o título');

    expect(
      find(wrapper, 'setup-proposal-create').attributes('disabled')
    ).toBeDefined();
    await find(wrapper, 'setup-proposal-create').trigger('click');
    expect(wrapper.emitted('create')).toBeUndefined();
  });

  it('limits how many facts and articles can be added', () => {
    const wrapper = mountProposal({
      facts: Array.from({ length: 10 }, (_, index) => `Fato ${index}`),
      articles: Array.from({ length: 5 }, (_, index) => ({
        title: `Artigo ${index}`,
        content: 'Texto',
      })),
      agent: { name: 'Loja' },
    });

    expect(find(wrapper, 'setup-proposal-add-fact').exists()).toBe(false);
    expect(find(wrapper, 'setup-proposal-add-article').exists()).toBe(false);
  });

  it('goes back to the conversation', async () => {
    const wrapper = mountProposal();

    await find(wrapper, 'setup-proposal-back').trigger('click');

    expect(wrapper.emitted('back')).toHaveLength(1);
  });
});
