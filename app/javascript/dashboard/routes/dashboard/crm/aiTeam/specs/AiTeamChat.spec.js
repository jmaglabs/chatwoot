import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import {
  AiTeamActivitiesAPI,
  AiTeamAgentsAPI,
  AiTeamSchedulesAPI,
  AiTeamThreadsAPI,
} from 'dashboard/api/crmAiTeam';
import AiTeamChat from '../components/AiTeamChat.vue';

withFullI18n('pt_BR');

const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params = {}, query = undefined) => ({
      name,
      params: { accountId: 2, ...params },
      ...(query ? { query } : {}),
    }),
  }),
}));
vi.mock('dashboard/api/crmAiVoiceTalk', () => ({
  default: {
    getStatus: vi.fn().mockResolvedValue({ data: { voices: [] } }),
    transcribe: vi.fn(),
    speak: vi.fn(),
  },
}));
vi.mock('dashboard/api/crmAiTeam', () => ({
  AiTeamAgentsAPI: { get: vi.fn() },
  AiTeamThreadsAPI: { show: vi.fn(), create: vi.fn(), ask: vi.fn() },
  AiTeamSchedulesAPI: { create: vi.fn() },
  AiTeamActivitiesAPI: { approve: vi.fn(), reject: vi.fn() },
}));

const analyst = (extra = {}) => ({
  kind: 'analyst',
  available: true,
  enabled: true,
  allowed: true,
  ...extra,
});

const answer = {
  id: 11,
  messages: [
    { id: 1, role: 'user', content: 'Como foi a semana?' },
    {
      id: 2,
      role: 'assistant',
      agent_kind: 'analyst',
      status: 'blocked',
      content: '**Resumo**: 12 conversas',
      actions: [
        { type: 'link', label: 'Abrir relatórios', route: 'reports' },
        {
          type: 'schedule',
          label: 'Agendar todo dia às 8h',
          agent_kind: 'analyst',
          prompt: 'Como foi a semana?',
          hour: 8,
        },
        { type: 'unknown', label: 'Nada' },
      ],
    },
  ],
};

const mountChat = async (props = {}, agents = [analyst()]) => {
  AiTeamAgentsAPI.get.mockResolvedValue({
    data: { payload: agents, ai_ready: false },
  });
  const wrapper = mount(AiTeamChat, {
    props,
    global: {
      directives: {
        dompurifyHtml: (el, binding) => {
          el.innerHTML = binding.value;
        },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

describe('AiTeamChat', () => {
  beforeEach(() => vi.clearAllMocks());

  it('starts a chat with the first question and shows the answer and its buttons', async () => {
    AiTeamThreadsAPI.create.mockResolvedValue({ data: answer });
    const wrapper = await mountChat();
    expect(wrapper.find('[data-testid="ai-team-welcome"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="ai-team-not-ready"]').exists()).toBe(
      true
    );

    await wrapper.find('textarea').setValue('Como foi a semana?');
    await wrapper.find('[data-testid="ai-team-send"]').trigger('click');
    await flushPromises();

    expect(AiTeamThreadsAPI.create).toHaveBeenCalledWith({
      content: 'Como foi a semana?',
      agent_kind: undefined,
    });
    expect(wrapper.emitted('thread')[0][0].id).toBe(11);
    const reply = wrapper.find('[data-testid="ai-team-message-assistant"]');
    expect(reply.text()).toContain('Analista');
    expect(reply.text()).toContain('Resposta sem análise da IA');
    expect(reply.html()).toContain('<strong>Resumo</strong>');
    // Only the buttons the screen knows.
    expect(
      wrapper.findAll('[data-testid^="ai-team-action-"]').map(b => b.text())
    ).toEqual(['Abrir relatórios', 'Agendar todo dia às 8h']);
  });

  it('never loads an image written in an answer', async () => {
    AiTeamThreadsAPI.show.mockResolvedValue({
      data: {
        id: 11,
        messages: [
          {
            id: 2,
            role: 'assistant',
            agent_kind: 'coordinator',
            status: 'ok',
            content: 'Veja ![](https://evil.example/x.png)',
            actions: [],
          },
        ],
      },
    });
    const wrapper = await mountChat({ threadId: 11 });

    const reply = wrapper.find('[data-testid="ai-team-message-assistant"]');
    expect(reply.find('img').exists()).toBe(false);
    expect(reply.find('a').attributes('href')).toBe(
      'https://evil.example/x.png'
    );
  });

  it('opens the link and schedules from the buttons', async () => {
    AiTeamThreadsAPI.show.mockResolvedValue({ data: answer });
    AiTeamSchedulesAPI.create.mockResolvedValue({
      data: { id: 5, hour: 8 },
    });
    const wrapper = await mountChat({ threadId: 11 });
    expect(AiTeamThreadsAPI.show).toHaveBeenCalledWith(11);

    await wrapper.find('[data-testid="ai-team-action-link"]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'reports',
      params: { accountId: 2 },
    });

    await wrapper
      .find('[data-testid="ai-team-action-schedule"]')
      .trigger('click');
    await flushPromises();
    expect(AiTeamSchedulesAPI.create).toHaveBeenCalledWith({
      agent_kind: 'analyst',
      prompt: 'Como foi a semana?',
      hour: 8,
      thread_id: 11,
    });
    expect(wrapper.emitted('scheduled')[0][0].id).toBe(5);
  });

  it('asks on an open chat and keeps the question when it fails', async () => {
    AiTeamThreadsAPI.show.mockResolvedValue({ data: { id: 11, messages: [] } });
    AiTeamThreadsAPI.ask.mockRejectedValue(new Error('boom'));
    const wrapper = await mountChat({ threadId: 11 });
    await wrapper.find('textarea').setValue('Leads de ontem');
    await wrapper.find('textarea').trigger('keydown', { key: 'Enter' });
    await flushPromises();
    expect(AiTeamThreadsAPI.ask).toHaveBeenCalledWith(11, {
      content: 'Leads de ontem',
      agent_kind: undefined,
    });
    expect(wrapper.find('textarea').element.value).toBe('Leads de ontem');
    expect(
      wrapper.findAll('[data-testid="ai-team-message-user"]')
    ).toHaveLength(0);
  });

  it('tells who has no agent that their role does not allow it', async () => {
    const wrapper = await mountChat({}, [analyst({ allowed: false })]);
    expect(wrapper.find('[data-testid="ai-team-no-agents"]').exists()).toBe(
      true
    );
    expect(wrapper.find('textarea').attributes('disabled')).toBeDefined();
  });

  it('shows one example for each agent the person may ask', async () => {
    const wrapper = await mountChat({}, [
      analyst(),
      analyst({ kind: 'supervisor' }),
      analyst({ kind: 'trainer', allowed: false }),
      analyst({ kind: 'organizer' }),
    ]);
    const texts = wrapper
      .findAll('[data-testid="ai-team-welcome"] button')
      .map(button => button.text());
    expect(texts).toContain('Quem está esperando na fila agora?');
    expect(texts).toContain('Tem contatos duplicados ou cartões parados?');
    expect(texts).not.toContain('O que os clientes mais perguntam?');
  });

  it('offers the questions of the Treinador with the Curador, Auditor e Treinador', async () => {
    const wrapper = await mountChat({}, [
      analyst(),
      analyst({ kind: 'curator' }),
      analyst({ kind: 'trainer', chat: false, own_switch: false }),
    ]);
    const texts = wrapper
      .findAll('[data-testid="ai-team-welcome"] button')
      .map(button => button.text());
    expect(texts).toContain('O que os clientes mais perguntam?');
    expect(
      texts.filter(text => text === 'O que os clientes mais perguntam?')
    ).toHaveLength(1);
  });

  it('never offers the Auditor, who does not answer in the chat', async () => {
    const wrapper = await mountChat({}, [
      analyst({ kind: 'auditor', chat: false }),
    ]);
    expect(wrapper.find('[data-testid="ai-team-no-agents"]').exists()).toBe(
      true
    );
  });

  describe('with an answer of the Organizador', () => {
    // Fictional records only.
    const tidy = () => ({
      id: 13,
      messages: [
        {
          id: 4,
          role: 'assistant',
          agent_kind: 'organizer',
          status: 'ok',
          content: 'O que arrumar no CRM',
          actions: [
            {
              type: 'list',
              label: 'Ver contatos repetidos',
              items: [
                {
                  name: '[TESTE] Ana · [TESTE] Ana Souza',
                  detail: '2 contatos · +5521966777001',
                  route: 'contacts_edit',
                  params: { contactId: 7 },
                },
              ],
            },
            {
              type: 'list',
              label: 'Ver cartões parados',
              items: [{ name: '[TESTE] Proposta', detail: 'Vendas › Novo' }],
            },
            {
              type: 'link',
              label: 'Abrir a Fila',
              route: 'crm_attendance',
              query: { tab: 'queue' },
            },
          ],
        },
      ],
    });

    it('opens each list on its own and the screen of an item', async () => {
      AiTeamThreadsAPI.show.mockResolvedValue({ data: tidy() });
      const wrapper = await mountChat({ threadId: 13 }, [
        analyst({ kind: 'organizer' }),
      ]);
      const lists = wrapper.findAll('[data-testid="ai-team-action-list"]');
      expect(lists).toHaveLength(2);

      await lists[1].trigger('click');
      let shown = wrapper.findAll('[data-testid="ai-team-lead-list"]');
      expect(shown).toHaveLength(1);
      expect(shown[0].text()).toContain('[TESTE] Proposta');
      expect(shown[0].text()).toContain('Vendas › Novo');
      // Without a screen the item is only text.
      expect(shown[0].find('[data-testid="ai-team-list-item"]').exists()).toBe(
        false
      );
      expect(lists[1].attributes('aria-expanded')).toBe('true');
      expect(lists[0].attributes('aria-expanded')).toBe('false');

      await lists[0].trigger('click');
      shown = wrapper.findAll('[data-testid="ai-team-lead-list"]');
      expect(shown).toHaveLength(2);
      await shown[0].find('[data-testid="ai-team-list-item"]').trigger('click');
      expect(push).toHaveBeenCalledWith({
        name: 'contacts_edit',
        params: { accountId: 2, contactId: 7 },
      });
    });

    it('opens a link with its query', async () => {
      AiTeamThreadsAPI.show.mockResolvedValue({ data: tidy() });
      const wrapper = await mountChat({ threadId: 13 }, [
        analyst({ kind: 'organizer' }),
      ]);
      await wrapper
        .find('[data-testid="ai-team-action-link"]')
        .trigger('click');
      expect(push).toHaveBeenCalledWith({
        name: 'crm_attendance',
        params: { accountId: 2 },
        query: { tab: 'queue' },
      });
    });
  });

  describe('with a proposal of the Prospector', () => {
    // Fictional companies only.
    const proposal = () => ({
      id: 12,
      messages: [
        {
          id: 3,
          role: 'assistant',
          agent_kind: 'prospector',
          status: 'ok',
          content: 'Achei 2 empresas',
          actions: [
            { type: 'approve', label: 'Criar os 2 leads', activity_id: 40 },
            {
              type: 'list',
              label: 'Ver lista',
              items: [
                {
                  name: '[TESTE] Clínica 1',
                  phone: '+5521966777001',
                  website: 'https://clinica1.example',
                },
                { name: '[TESTE] Clínica 2' },
              ],
            },
            { type: 'reject', label: 'Recusar', activity_id: 40 },
          ],
        },
      ],
    });
    const prospector = analyst({ kind: 'prospector' });

    it('opens the list and creates the leads only when the person approves', async () => {
      AiTeamThreadsAPI.show.mockResolvedValue({ data: proposal() });
      AiTeamActivitiesAPI.approve.mockResolvedValue({
        data: { id: 40, status: 'approved', result: { created: 2 } },
      });
      const wrapper = await mountChat({ threadId: 12 }, [prospector]);
      expect(wrapper.find('[data-testid="ai-team-lead-list"]').exists()).toBe(
        false
      );

      await wrapper
        .find('[data-testid="ai-team-action-list"]')
        .trigger('click');
      const leads = wrapper.find('[data-testid="ai-team-lead-list"]');
      expect(leads.text()).toContain('[TESTE] Clínica 1');
      expect(leads.text()).toContain(
        '+5521966777001 · https://clinica1.example'
      );
      expect(AiTeamActivitiesAPI.approve).not.toHaveBeenCalled();

      await wrapper
        .find('[data-testid="ai-team-action-approve"]')
        .trigger('click');
      await flushPromises();
      expect(AiTeamActivitiesAPI.approve).toHaveBeenCalledWith(40);
      expect(alert).toHaveBeenCalledWith('2 leads criados em Leads.');
      expect(
        wrapper.find('[data-testid="ai-team-decision-approved"]').exists()
      ).toBe(true);
      expect(
        wrapper.findAll('[data-testid^="ai-team-action-"]').map(b => b.text())
      ).toEqual(['Ver lista']);
    });

    it('rejects without creating and shows a decision already taken', async () => {
      AiTeamThreadsAPI.show.mockResolvedValue({ data: proposal() });
      AiTeamActivitiesAPI.reject.mockResolvedValue({
        data: { id: 40, status: 'rejected' },
      });
      const wrapper = await mountChat({ threadId: 12 }, [prospector]);

      await wrapper
        .find('[data-testid="ai-team-action-reject"]')
        .trigger('click');
      await flushPromises();
      expect(AiTeamActivitiesAPI.reject).toHaveBeenCalledWith(40);
      expect(AiTeamActivitiesAPI.approve).not.toHaveBeenCalled();
      expect(
        wrapper.find('[data-testid="ai-team-decision-rejected"]').exists()
      ).toBe(true);
    });

    it('shows the API error when the proposal was already decided', async () => {
      AiTeamThreadsAPI.show.mockResolvedValue({ data: proposal() });
      AiTeamActivitiesAPI.approve.mockRejectedValue({
        response: { data: { message: 'Esta proposta já foi decidida.' } },
      });
      const wrapper = await mountChat({ threadId: 12 }, [prospector]);

      await wrapper
        .find('[data-testid="ai-team-action-approve"]')
        .trigger('click');
      await flushPromises();
      expect(alert).toHaveBeenCalledWith('Esta proposta já foi decidida.');
      expect(
        wrapper.findAll('[data-testid="ai-team-action-approve"]')
      ).toHaveLength(1);
    });
  });

  describe('with the Qualificador', () => {
    // Fictional leads only.
    const qualified = () => ({
      id: 13,
      messages: [
        {
          id: 4,
          role: 'assistant',
          agent_kind: 'qualifier',
          status: 'ok',
          content: 'Pronto para o primeiro contato',
          actions: [
            {
              type: 'approve',
              label: 'Enviar primeiro_contato para 1 lead',
              done_label: 'Primeiro contato aprovado',
              activity_id: 41,
            },
            {
              type: 'list',
              label: 'Ver leads',
              items: [
                {
                  name: '[TESTE] Clínica 1',
                  phone: '+5521966777001',
                  note: 'Nota 81/100 · Quente',
                },
              ],
            },
            { type: 'reject', label: 'Recusar', activity_id: 41 },
            {
              type: 'ask',
              label: 'Preparar primeiro contato',
              prompt: 'Prepare o primeiro contato com os leads quentes',
              agent_kind: 'qualifier',
            },
          ],
        },
      ],
    });
    const qualifier = analyst({ kind: 'qualifier' });

    it('suggests a request for it when it can be asked', async () => {
      const wrapper = await mountChat({}, [analyst(), qualifier]);

      expect(wrapper.text()).toContain('Qualifique os leads da última busca');
    });

    it('shows the note, says what was done and keeps the text of the decision', async () => {
      AiTeamThreadsAPI.show.mockResolvedValue({ data: qualified() });
      AiTeamActivitiesAPI.approve.mockResolvedValue({
        data: {
          id: 41,
          status: 'approved',
          result: { queued: 1, notice: '1 primeiro contato na fila.' },
        },
      });
      const wrapper = await mountChat({ threadId: 13 }, [qualifier]);

      await wrapper
        .find('[data-testid="ai-team-action-list"]')
        .trigger('click');
      expect(wrapper.find('[data-testid="ai-team-lead-note"]').text()).toBe(
        'Nota 81/100 · Quente'
      );

      await wrapper
        .find('[data-testid="ai-team-action-approve"]')
        .trigger('click');
      await flushPromises();
      expect(alert).toHaveBeenCalledWith('1 primeiro contato na fila.');
      expect(
        wrapper.find('[data-testid="ai-team-decision-approved"]').text()
      ).toContain('Primeiro contato aprovado');
    });

    it('asks the Qualificador from its button', async () => {
      AiTeamThreadsAPI.show.mockResolvedValue({ data: qualified() });
      AiTeamThreadsAPI.ask.mockResolvedValue({ data: qualified() });
      const wrapper = await mountChat({ threadId: 13 }, [qualifier]);

      await wrapper.find('[data-testid="ai-team-action-ask"]').trigger('click');
      await flushPromises();
      expect(AiTeamThreadsAPI.ask).toHaveBeenCalledWith(13, {
        content: 'Prepare o primeiro contato com os leads quentes',
        agent_kind: 'qualifier',
      });
    });
  });

  describe('with the Criador de agentes', () => {
    const builder = analyst({ kind: 'builder' });
    const proposal = () => ({
      id: 14,
      messages: [
        {
          id: 5,
          role: 'assistant',
          agent_kind: 'builder',
          status: 'ok',
          content: 'Proposta de ajuste do agente [TESTE] Vendas',
          actions: [
            { type: 'approve', label: 'Salvar como rascunho', activity_id: 60 },
            {
              type: 'changes',
              label: 'Ver mudanças',
              items: [
                {
                  field: 'tone',
                  label: 'Tom',
                  before: 'Amigável',
                  after: 'Formal',
                },
                {
                  field: 'instructions',
                  label: 'Instruções',
                  before: 'Linha A\nLinha B',
                  after: 'Linha A\nLinha C',
                  lines: [
                    { op: 'same', text: 'Linha A' },
                    { op: 'removed', text: 'Linha B' },
                    { op: 'added', text: 'Linha C' },
                  ],
                },
              ],
            },
            { type: 'reject', label: 'Recusar', activity_id: 60 },
          ],
        },
      ],
    });

    it('shows the example of the Criador', async () => {
      const wrapper = await mountChat({}, [analyst(), builder]);
      expect(wrapper.text()).toContain(
        'Crie um agente de atendimento para tirar dúvidas sobre horários e eventos'
      );
    });

    it('opens the changes before and after and links the agent once approved', async () => {
      AiTeamThreadsAPI.show.mockResolvedValue({ data: proposal() });
      AiTeamActivitiesAPI.approve.mockResolvedValue({
        data: {
          id: 60,
          status: 'approved',
          result: {
            notice: 'Rascunho salvo.',
            link: {
              type: 'link',
              label: 'Abrir o agente',
              route: 'crm_ai_agents_edit',
              params: { agentId: 7 },
            },
          },
        },
      });
      const wrapper = await mountChat({ threadId: 14 }, [builder]);
      expect(wrapper.find('[data-testid="ai-team-changes"]').exists()).toBe(
        false
      );

      const toggle = wrapper.find('[data-testid="ai-team-action-changes"]');
      await toggle.trigger('click');
      expect(toggle.attributes('aria-expanded')).toBe('true');
      const changes = wrapper.find('[data-testid="ai-team-changes"]');
      const [tone] = changes.findAll('[data-testid="ai-team-change"]');
      expect(tone.findAll('dd').map(dd => dd.text())).toEqual([
        'Antes:Amigável',
        'Depois:Formal',
      ]);
      expect(
        changes.find('[data-testid="ai-team-line-removed"]').text()
      ).toContain('Linha B');
      expect(
        changes.find('[data-testid="ai-team-line-added"]').text()
      ).toContain('Linha C');

      await wrapper
        .find('[data-testid="ai-team-action-approve"]')
        .trigger('click');
      await flushPromises();
      expect(alert).toHaveBeenCalledWith('Rascunho salvo.');
      await wrapper
        .find('[data-testid="ai-team-action-link"]')
        .trigger('click');
      expect(push).toHaveBeenCalledWith({
        name: 'crm_ai_agents_edit',
        params: { accountId: 2, agentId: 7 },
      });
    });
  });

  describe('the Curador de conhecimento', () => {
    const curator = () => ({
      kind: 'curator',
      available: true,
      enabled: true,
      allowed: true,
    });
    const thread = state => ({
      id: 30,
      messages: [
        { id: 1, role: 'user', content: 'Analise as conversas desta semana' },
        {
          id: 2,
          role: 'assistant',
          agent_kind: 'curator',
          content: 'Vou ler 12 conversas.',
          actions: [
            {
              type: 'learning_run',
              run_id: 9,
              state,
              read: 3,
              requested: 12,
              label: 'Lendo',
            },
          ],
        },
      ],
    });

    afterEach(() => vi.useRealTimers());

    it('shows how far the reading got and reads the chat again until it ends', async () => {
      vi.useFakeTimers();
      AiTeamThreadsAPI.show
        .mockResolvedValueOnce({ data: thread('running') })
        .mockResolvedValueOnce({
          data: {
            ...thread('done'),
            messages: [
              ...thread('done').messages,
              {
                id: 3,
                role: 'assistant',
                agent_kind: 'curator',
                content: 'Li 12 conversas e criei 4 sugestões.',
              },
            ],
          },
        });
      const wrapper = await mountChat({ threadId: 30 }, [curator()]);

      const progress = wrapper.get('[data-testid="ai-team-learning-running"]');
      expect(progress.text()).toBe('Lendo as conversas: 3 de 12');
      // Not a button: the reading is not something to click.
      expect(
        wrapper.find('[data-testid="ai-team-action-learning_run"]').exists()
      ).toBe(false);

      await vi.advanceTimersByTimeAsync(10000);
      await flushPromises();
      expect(AiTeamThreadsAPI.show).toHaveBeenCalledTimes(2);
      expect(wrapper.get('[data-testid="ai-team-learning-done"]').text()).toBe(
        'Leitura concluída'
      );
      expect(wrapper.text()).toContain('criei 4 sugestões');

      // Nothing runs any more: no other round.
      await vi.advanceTimersByTimeAsync(30000);
      expect(AiTeamThreadsAPI.show).toHaveBeenCalledTimes(2);
    });

    it('shows the reading an approval starts', async () => {
      AiTeamThreadsAPI.show.mockResolvedValue({
        data: {
          id: 31,
          messages: [
            {
              id: 5,
              role: 'assistant',
              agent_kind: 'curator',
              content: 'Ler 300 conversas custa cerca de US$ 1,20.',
              actions: [
                { type: 'approve', label: 'Ler as 300', activity_id: 70 },
                { type: 'reject', label: 'Agora não', activity_id: 70 },
              ],
            },
          ],
        },
      });
      AiTeamActivitiesAPI.approve.mockResolvedValue({
        data: {
          id: 70,
          status: 'approved',
          result: { queued: 300, run_id: 12, notice: 'Leitura começou' },
        },
      });
      const wrapper = await mountChat({ threadId: 31 }, [curator()]);
      await wrapper
        .find('[data-testid="ai-team-action-approve"]')
        .trigger('click');
      await flushPromises();

      expect(alert).toHaveBeenCalledWith('Leitura começou');
      expect(
        wrapper.get('[data-testid="ai-team-learning-running"]').text()
      ).toBe('Lendo as conversas: 0 de 0');
      wrapper.unmount();
    });

    it('shows the example of the Curador', async () => {
      const wrapper = await mountChat({}, [curator()]);
      expect(wrapper.text()).toContain('Analise as conversas desta semana');
    });
  });

  it('offers the voice chat only with the general agent, on the full screen', async () => {
    const coordinator = analyst({ kind: 'coordinator' });
    const toggle = '[data-testid="ai-voice-toggle"]';

    expect((await mountChat()).find(toggle).exists()).toBe(false);
    expect(
      (await mountChat({ compact: true }, [coordinator])).find(toggle).exists()
    ).toBe(false);

    const wrapper = await mountChat({}, [coordinator]);
    expect(wrapper.find('[data-testid="ai-voice-talk"]').exists()).toBe(false);
    await wrapper.get(toggle).trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-testid="ai-voice-talk"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="ai-team-input"]').exists()).toBe(false);
    wrapper.unmount();
  });

  it('opens already in the voice chat when the link asks', async () => {
    const wrapper = await mountChat({ initialVoice: true }, [
      analyst({ kind: 'coordinator' }),
    ]);

    expect(wrapper.find('[data-testid="ai-voice-talk"]').exists()).toBe(true);
    wrapper.unmount();
  });
});
