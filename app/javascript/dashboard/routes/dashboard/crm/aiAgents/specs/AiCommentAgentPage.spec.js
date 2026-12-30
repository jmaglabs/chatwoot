import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmCommentAgentAPI from 'dashboard/api/crmCommentAgent';
import AiCommentAgentPage from '../pages/AiCommentAgentPage.vue';

withFullI18n('pt_BR');

const mocks = vi.hoisted(() => ({ alert: vi.fn() }));
vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountScopedRoute: name => ({ name }) }),
}));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => true) }) };
});
vi.mock('dashboard/api/crmCommentAgent', () => ({
  default: { show: vi.fn(), save: vi.fn(), test: vi.fn() },
}));

const agent = (extra = {}) => ({
  enabled: false,
  instructions: '',
  team_topics: ['complaint', 'price'],
  knowledge_scope: 'all',
  knowledge_item_ids: [],
  knowledge_file_ids: [],
  model: 'modelo-teste',
  problem: null,
  ...extra,
});
const answer = payload => ({ data: { payload } });

let wrapper;
const mountPage = async (payload = agent()) => {
  CrmCommentAgentAPI.show.mockResolvedValue(answer(payload));
  wrapper = mount(AiCommentAgentPage, {
    global: {
      stubs: {
        RouterLink: RouterLinkStub,
        CrmPageLayout: { template: '<main><slot /></main>' },
        AiAgentKnowledge: true,
        Spinner: true,
      },
    },
  });
  await flushPromises();
  return wrapper;
};
const byTest = name => wrapper.find(`[data-testid="${name}"]`);
const save = async () => {
  await wrapper.find('form').trigger('submit');
  await flushPromises();
};

describe('AI comment agent page', () => {
  beforeEach(() => vi.clearAllMocks());

  it('saves the switch by itself', async () => {
    await mountPage();
    expect(byTest('comment-agent-state').text()).toContain('Desligado');
    CrmCommentAgentAPI.save.mockResolvedValue(answer(agent({ enabled: true })));
    await byTest('comment-agent-enabled').trigger('click');
    await flushPromises();
    expect(CrmCommentAgentAPI.save).toHaveBeenCalledWith({ enabled: true });
    expect(byTest('comment-agent-state').text()).toContain('Ligado');
    expect(mocks.alert).toHaveBeenCalled();
  });

  it('saves the instructions and what stays for the team', async () => {
    await mountPage();
    expect(byTest('comment-agent-save').attributes('disabled')).toBeDefined();
    await byTest('comment-agent-instructions').setValue('Seja alegre.');
    await byTest('comment-agent-topic-price').find('input').setValue(false);
    CrmCommentAgentAPI.save.mockResolvedValue(
      answer(
        agent({ instructions: 'Seja alegre.', team_topics: ['complaint'] })
      )
    );
    await save();
    expect(CrmCommentAgentAPI.save).toHaveBeenCalledWith({
      instructions: 'Seja alegre.',
      team_topics: ['complaint'],
      knowledge_scope: 'all',
      knowledge_item_ids: [],
      knowledge_file_ids: [],
    });
    expect(byTest('comment-agent-save').attributes('disabled')).toBeDefined();
  });

  it('shows why a save was refused and keeps what was typed', async () => {
    await mountPage();
    await byTest('comment-agent-instructions').setValue('Oi');
    CrmCommentAgentAPI.save.mockRejectedValue({
      response: { data: { message: 'Instruções muito longas' } },
    });
    await save();
    expect(byTest('comment-agent-error').text()).toBe(
      'Instruções muito longas'
    );
    expect(byTest('comment-agent-instructions').element.value).toBe('Oi');
  });

  it('calls the AI only when the person asks for a test', async () => {
    await mountPage();
    expect(byTest('comment-agent-test').attributes('disabled')).toBeDefined();
    await byTest('comment-agent-test-text').setValue('Vocês entregam?');
    expect(CrmCommentAgentAPI.test).not.toHaveBeenCalled();
    CrmCommentAgentAPI.test.mockResolvedValue(
      answer({ reply: 'Entregamos, sim!', note: null })
    );
    await byTest('comment-agent-test').trigger('click');
    await flushPromises();
    expect(CrmCommentAgentAPI.test).toHaveBeenCalledWith(
      expect.objectContaining({ text: 'Vocês entregam?' })
    );
    expect(byTest('comment-agent-test-result').text()).toContain(
      'Entregamos, sim!'
    );

    CrmCommentAgentAPI.test.mockResolvedValue(
      answer({ problem: 'payment_required' })
    );
    await byTest('comment-agent-test').trigger('click');
    await flushPromises();
    expect(byTest('comment-agent-test-result').text().length).toBeGreaterThan(
      20
    );
  });

  it('warns about what keeps the AI from answering', async () => {
    await mountPage(agent({ problem: 'unauthorized', model: null }));
    expect(byTest('comment-agent-problem').exists()).toBe(true);
    expect(wrapper.text()).toContain('ainda não tem modelo');
  });
});
