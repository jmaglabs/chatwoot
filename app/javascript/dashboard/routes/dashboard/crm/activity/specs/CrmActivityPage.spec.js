import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmActivityAPI from 'dashboard/api/crmActivity';
import CrmActivityPage from '../CrmActivityPage.vue';

withFullI18n('pt_BR');

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmActivity', () => ({ default: { list: vi.fn() } }));
vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<main><h1>{{ title }}</h1><slot name="tabs" /><slot /></main>',
  },
}));
vi.mock('dashboard/components-next/tabbar/TabBar.vue', () => ({
  default: {
    props: ['tabs', 'initialActiveTab'],
    emits: ['tabChanged'],
    template:
      '<nav><button v-for="tab in tabs" :key="tab.key" :data-testid="\'tab-\' + tab.key" @click="$emit(\'tabChanged\', tab)">{{ tab.label }}</button></nav>',
  },
}));

const event = (kind, group, data = {}, extra = {}) => ({
  id: `${kind}-${Math.random()}`,
  kind,
  group,
  at: '2026-12-17T10:00:00Z',
  actor_id: null,
  actor_name: null,
  data,
  ...extra,
});

const answer = (payload, meta = {}) => ({
  data: {
    payload,
    meta: { page: 1, has_more: false, max_page: 20, ...meta },
  },
});

const mountPage = () =>
  mount(CrmActivityPage, {
    global: {
      stubs: { RouterLink: RouterLinkStub, Spinner: true },
      mocks: {},
    },
  });

const rows = wrapper => wrapper.findAll('[data-testid="crm-activity-row"]');

describe('CrmActivityPage', () => {
  beforeEach(() => {
    CrmActivityAPI.list.mockReset();
  });

  it('lists every kind of activity with a link to where it happened', async () => {
    CrmActivityAPI.list.mockResolvedValue(
      answer([
        event(
          'task_moved',
          'tasks',
          {
            task_id: 7,
            task_title: 'Proposta ACME',
            funnel_id: 3,
            funnel_name: 'Vendas',
            from_stage: 'Novo',
            to_stage: 'Em andamento',
          },
          { actor_name: 'Ana' }
        ),
        event('ai_handoff', 'ai', {
          conversation_id: 42,
          reason: 'customer_asked',
          agent_name: 'Assistente',
          contact_name: 'Bia',
        }),
        event('lead_marked', 'leads', {
          contact_id: 9,
          contact_name: 'Bia',
          origin: 'rule',
          origin_name: 'Anúncios',
        }),
        event('followup_ended', 'followups', {
          conversation_id: 42,
          flow_name: 'Reengajar',
          reason: 'customer_replied',
          status: 'cancelled',
        }),
      ])
    );
    const wrapper = mountPage();
    await flushPromises();

    expect(CrmActivityAPI.list).toHaveBeenCalledWith({ group: '', page: 1 });
    const list = rows(wrapper);
    expect(list).toHaveLength(4);
    expect(list[0].text()).toContain('Card movido: Proposta ACME');
    expect(list[0].text()).toContain('Vendas · Novo → Em andamento');
    expect(list[0].text()).toContain('por Ana');
    expect(list[1].text()).toContain(
      'A IA passou a conversa #42 para uma pessoa'
    );
    expect(list[1].text()).toContain('Cliente pediu uma pessoa');
    expect(list[2].text()).toContain('Bia virou lead');
    expect(list[2].text()).toContain('Regra "Anúncios"');
    expect(list[3].text()).toContain('O cliente respondeu');

    const links = wrapper.findAllComponents(RouterLinkStub);
    expect(links.map(link => link.props('to'))).toEqual([
      { name: 'crm_funnel_task', params: { funnelId: 3, taskId: 7 } },
      { name: 'inbox_conversation', params: { conversation_id: 42 } },
      { name: 'contacts_edit', params: { contactId: 9 } },
      { name: 'inbox_conversation', params: { conversation_id: 42 } },
    ]);
  });

  it('marks only a failed follow-up in red', async () => {
    CrmActivityAPI.list.mockResolvedValue(
      answer([
        event('followup_ended', 'followups', {
          conversation_id: 1,
          flow_name: 'X',
          reason: 'step_removed',
          status: 'failed',
        }),
        event('task_lost', 'tasks', { task_id: 1, task_title: 'Y' }),
      ])
    );
    const wrapper = mountPage();
    await flushPromises();

    const [failed, lost] = rows(wrapper);
    expect(failed.text()).toContain('Falhou');
    expect(failed.find('.text-n-ruby-11').exists()).toBe(true);
    expect(lost.find('.text-n-ruby-11').exists()).toBe(false);
  });

  it('filters by group through the tabs', async () => {
    CrmActivityAPI.list.mockResolvedValue(answer([]));
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-testid="tab-leads"]').trigger('click');
    await flushPromises();

    expect(CrmActivityAPI.list).toHaveBeenLastCalledWith({
      group: 'leads',
      page: 1,
    });
    expect(wrapper.find('[data-testid="crm-activity-empty"]').exists()).toBe(
      true
    );
  });

  it('loads older activity without repeating rows', async () => {
    const first = event('lead_marked', 'leads', { contact_id: 1 });
    const second = event('lead_marked', 'leads', { contact_id: 2 });
    CrmActivityAPI.list
      .mockResolvedValueOnce(answer([first], { has_more: true }))
      .mockResolvedValueOnce(answer([first, second], { page: 2 }));
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-testid="crm-activity-more"]').trigger('click');
    await flushPromises();

    expect(CrmActivityAPI.list).toHaveBeenLastCalledWith({
      group: '',
      page: 2,
    });
    expect(rows(wrapper)).toHaveLength(2);
    expect(wrapper.find('[data-testid="crm-activity-more"]').exists()).toBe(
      false
    );
  });

  it('says when only the latest activities are shown', async () => {
    CrmActivityAPI.list.mockResolvedValue(
      answer([event('lead_marked', 'leads', { contact_id: 1 })], {
        max_page: 1,
      })
    );
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-testid="crm-activity-limit"]').exists()).toBe(
      true
    );
  });

  it('shows the error with a retry', async () => {
    CrmActivityAPI.list
      .mockRejectedValueOnce(new Error('boom'))
      .mockResolvedValueOnce(answer([]));
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'Não foi possível carregar as atividades.'
    );
    await wrapper.find('button[type="button"]').trigger('click');
    await flushPromises();

    expect(CrmActivityAPI.list).toHaveBeenCalledTimes(2);
  });

  it('shows "Falhou" also when a failed follow-up has no other detail', async () => {
    CrmActivityAPI.list.mockResolvedValue(
      answer([
        event('followup_ended', 'followups', {
          conversation_id: 1,
          flow_name: 'X',
          reason: null,
          status: 'failed',
        }),
      ])
    );
    const wrapper = mountPage();
    await flushPromises();

    const details = wrapper.find('[data-testid="crm-activity-details"]');
    expect(details.text()).toBe('Falhou');
    expect(details.find('.text-n-ruby-11').exists()).toBe(true);
  });

  it('names a deleted rule or lead source instead of an empty name', async () => {
    CrmActivityAPI.list.mockResolvedValue(
      answer([
        event('lead_marked', 'leads', { contact_id: 1, origin: 'rule' }),
        event('lead_marked', 'leads', { contact_id: 2, origin: 'lead_source' }),
      ])
    );
    const wrapper = mountPage();
    await flushPromises();

    const [rule, source] = rows(wrapper);
    expect(rule.text()).toContain('Regra excluída');
    expect(rule.text()).not.toContain('""');
    expect(source.text()).toContain('Fonte de captação excluída');
  });

  it('says what changed in the lead, why and by which card', async () => {
    CrmActivityAPI.list.mockResolvedValue(
      answer([
        event('lead_status_changed', 'leads', {
          contact_id: 9,
          contact_name: 'Bia',
          from: 'qualified',
          to: 'lost',
          reason: 'price',
          task_title: 'Proposta ACME',
        }),
        event('lead_temperature_changed', 'leads', {
          contact_id: 9,
          contact_name: 'Bia',
          from: null,
          to: 'hot',
        }),
      ])
    );
    const wrapper = mountPage();
    await flushPromises();

    const [status, temperature] = rows(wrapper);
    expect(status.text()).toContain('Bia mudou de situação');
    expect(status.text()).toContain(
      'Qualificado → Perdido · Preço · pelo card Proposta ACME'
    );
    expect(temperature.text()).toContain('Sem definir → Quente');
  });

  it('says when the system changed the temperature, and why', async () => {
    CrmActivityAPI.list.mockResolvedValue(
      answer([
        event('lead_temperature_changed', 'leads', {
          contact_id: 9,
          contact_name: 'Bia',
          from: 'hot',
          to: 'warm',
          reason: 'auto_cooling',
        }),
        event('lead_temperature_changed', 'leads', {
          contact_id: 9,
          contact_name: 'Bia',
          from: 'cold',
          to: 'hot',
          reason: 'auto_message',
        }),
      ])
    );
    const wrapper = mountPage();
    await flushPromises();

    const [cooled, heated] = rows(wrapper);
    expect(cooled.text()).toContain(
      'Quente → Morno · Automática: sem novidade do contato'
    );
    expect(heated.text()).toContain(
      'Frio → Quente · Automática: o contato mandou mensagem'
    );
  });

  it('ignores the answer of a tab that is no longer selected', async () => {
    let answerOld;
    CrmActivityAPI.list
      .mockImplementationOnce(
        () =>
          new Promise(resolve => {
            answerOld = resolve;
          })
      )
      .mockResolvedValueOnce(
        answer([event('lead_marked', 'leads', { contact_id: 2 })])
      );
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('[data-testid="tab-leads"]').trigger('click');
    await flushPromises();
    answerOld(
      answer([
        event('task_lost', 'tasks', { task_id: 1, task_title: 'Antigo' }),
        event('task_lost', 'tasks', { task_id: 2, task_title: 'Antigo 2' }),
      ])
    );
    await flushPromises();

    expect(rows(wrapper)).toHaveLength(1);
    expect(wrapper.text()).not.toContain('Antigo');
    expect(wrapper.find('[data-testid="crm-activity-row"]').exists()).toBe(
      true
    );
  });
});
