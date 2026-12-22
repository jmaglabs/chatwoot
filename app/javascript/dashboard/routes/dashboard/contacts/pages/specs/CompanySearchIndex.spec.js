import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CompanySearchIndex from '../CompanySearchIndex.vue';
import CompanySearchAPI from 'dashboard/api/crmCompanySearch';

const { alert, push, permissions } = vi.hoisted(() => ({
  alert: vi.fn(),
  push: vi.fn(),
  permissions: { edit: true, admin: true },
}));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: 2 } }),
  useRouter: () => ({ push }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: name => ({ name, params: { accountId: 2 } }),
  }),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({
    can: permission => permission === 'contact_edit' && permissions.edit,
    checkPermissions: () => permissions.admin,
  }),
}));
vi.mock('dashboard/api/crmCompanySearch', () => ({
  default: { usage: vi.fn(), search: vi.fn(), createLeads: vi.fn() },
}));

withFullI18n('pt_BR');

const USAGE = { key_present: true, searches_this_month: 3, monthly_limit: 100 };

// Fictitious companies only.
const place = (id, overrides = {}) => ({
  name: `[TESTE] Clínica ${id}`,
  phone: `+55219000000${id}`,
  phone_display: `(21) 90000-000${id}`,
  website: `https://www.clinica-teste-${id}.example/`,
  address: `Rua Fictícia, ${id} - Niterói`,
  category: 'Dentista',
  rating: 4.5,
  reviews: 12,
  status: 'new',
  ...overrides,
});

const answer = (places, extra = {}) => ({
  data: {
    query: 'clínicas em Niterói',
    page: 1,
    places,
    has_more: false,
    usage: { ...USAGE, searches_this_month: 4 },
    ...extra,
  },
});

const mountPage = async () => {
  const wrapper = mount(CompanySearchIndex, {
    global: { stubs: { LeadsViewToggle: true } },
  });
  await flushPromises();
  return wrapper;
};

const searchFor = async (wrapper, value = 'clínicas em Niterói') => {
  await wrapper.get('input[type="search"]').setValue(value);
  await wrapper.get('form').trigger('submit');
  await flushPromises();
};

const rows = wrapper => wrapper.findAll('[data-testid="company-search-row"]');

describe('CompanySearchIndex', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    permissions.edit = true;
    permissions.admin = true;
    CompanySearchAPI.usage.mockResolvedValue({ data: { usage: USAGE } });
  });

  it('shows the searches of the month and a hint before searching', async () => {
    const wrapper = await mountPage();

    expect(wrapper.get('[data-testid="company-search-usage"]').text()).toBe(
      '3 de 100 buscas este mês'
    );
    expect(wrapper.text()).toContain('Digite o que procura e onde.');
    expect(wrapper.get('input').attributes('placeholder')).toBe(
      'Ex.: clínicas odontológicas em Niterói'
    );
    expect(CompanySearchAPI.search).not.toHaveBeenCalled();
  });

  it('lists the companies found with their data and status', async () => {
    CompanySearchAPI.search.mockResolvedValue(
      answer([
        place(1),
        place(2, { status: 'existing' }),
        place(3, { status: 'blacklist', website: null, rating: null }),
      ])
    );
    const wrapper = await mountPage();
    await searchFor(wrapper, '  clínicas em Niterói ');

    expect(CompanySearchAPI.search).toHaveBeenCalledWith({
      q: 'clínicas em Niterói',
      page: 1,
    });
    const [first, second, third] = rows(wrapper);
    [
      '[TESTE] Clínica 1',
      'Dentista · 4,5 (12 avaliações)',
      '(21) 90000-0001',
      'clinica-teste-1.example',
      'Rua Fictícia, 1 - Niterói',
      'Criar lead',
    ].forEach(part => expect(first.text()).toContain(part));
    expect(first.get('a').attributes()).toMatchObject({
      href: 'https://www.clinica-teste-1.example/',
      target: '_blank',
      rel: 'noopener noreferrer nofollow',
    });
    expect(second.text()).toContain('Já é contato');
    expect(second.find('input[type="checkbox"]').exists()).toBe(false);
    expect(third.text()).toContain('Na blacklist');
    expect(third.find('a').exists()).toBe(false);
    expect(wrapper.get('[data-testid="company-search-usage"]').text()).toBe(
      '4 de 100 buscas este mês'
    );
  });

  it('does not search with less than 3 letters', async () => {
    const wrapper = await mountPage();
    await searchFor(wrapper, 'ab');

    expect(CompanySearchAPI.search).not.toHaveBeenCalled();
    expect(
      wrapper.get('[data-testid="company-search-submit"]').attributes()
    ).toHaveProperty('disabled');
  });

  it('says when nothing was found', async () => {
    CompanySearchAPI.search.mockResolvedValue(answer([]));
    const wrapper = await mountPage();
    await searchFor(wrapper);

    expect(wrapper.text()).toContain('Nenhuma empresa encontrada nesta busca.');
  });

  it('loads the next page below the first one', async () => {
    CompanySearchAPI.search
      .mockResolvedValueOnce(answer([place(1)], { has_more: true }))
      .mockResolvedValueOnce(answer([place(2)], { page: 2 }));
    const wrapper = await mountPage();
    await searchFor(wrapper);
    await wrapper
      .get('[data-testid="company-search-load-more"]')
      .trigger('click');
    await flushPromises();

    expect(CompanySearchAPI.search).toHaveBeenLastCalledWith({
      q: 'clínicas em Niterói',
      page: 2,
    });
    expect(rows(wrapper)).toHaveLength(2);
    expect(
      wrapper.find('[data-testid="company-search-load-more"]').exists()
    ).toBe(false);
  });

  it('creates one lead from its row', async () => {
    CompanySearchAPI.search.mockResolvedValue(answer([place(1), place(2)]));
    CompanySearchAPI.createLeads.mockResolvedValue({
      data: { created: 1, contact_ids: [7], skipped_leads: [] },
    });
    const wrapper = await mountPage();
    await searchFor(wrapper);
    await rows(wrapper)[0]
      .get('[data-testid="company-search-create"]')
      .trigger('click');
    await flushPromises();

    expect(CompanySearchAPI.createLeads).toHaveBeenCalledWith({
      query: 'clínicas em Niterói',
      leads: [
        {
          name: '[TESTE] Clínica 1',
          phone: '+552190000001',
          website: 'https://www.clinica-teste-1.example/',
          address: 'Rua Fictícia, 1 - Niterói',
          category: 'Dentista',
          rating: 4.5,
          reviews: 12,
        },
      ],
    });
    expect(rows(wrapper)[0].text()).toContain('Lead criado');
    expect(rows(wrapper)[1].text()).toContain('Criar lead');
    expect(alert).toHaveBeenCalledWith('1 lead criado.');
  });

  it('creates the selected leads and says which were left out', async () => {
    CompanySearchAPI.search.mockResolvedValue(
      answer([place(1), place(2), place(3)])
    );
    CompanySearchAPI.createLeads.mockResolvedValue({
      data: {
        created: 1,
        contact_ids: [7],
        skipped_leads: [
          { index: 1, name: '[TESTE] Clínica 3', reason: 'existing' },
        ],
      },
    });
    const wrapper = await mountPage();
    await searchFor(wrapper);
    await rows(wrapper)[0].get('input[type="checkbox"]').setValue(true);
    await rows(wrapper)[2].get('input[type="checkbox"]').setValue(true);
    const button = wrapper.get(
      '[data-testid="company-search-create-selected"]'
    );
    expect(button.text()).toContain('Criar 2 leads');
    await button.trigger('click');
    await flushPromises();

    expect(
      CompanySearchAPI.createLeads.mock.calls[0][0].leads.map(lead => lead.name)
    ).toEqual(['[TESTE] Clínica 1', '[TESTE] Clínica 3']);
    expect(rows(wrapper)[0].text()).toContain('Lead criado');
    expect(rows(wrapper)[2].text()).toContain('Já é contato');
    expect(alert).toHaveBeenCalledWith(
      '1 lead criado. Ficaram de fora: [TESTE] Clínica 3 (já é contato).'
    );
    expect(
      wrapper.find('[data-testid="company-search-create-selected"]').exists()
    ).toBe(false);
  });

  it('selects every new company at once', async () => {
    CompanySearchAPI.search.mockResolvedValue(
      answer([place(1), place(2, { status: 'existing' }), place(3)])
    );
    const wrapper = await mountPage();
    await searchFor(wrapper);
    await wrapper
      .get('[data-testid="company-search-select-all"] input')
      .setValue(true);

    expect(
      wrapper.get('[data-testid="company-search-create-selected"]').text()
    ).toContain('Criar 2 leads');
  });

  it('only shows the companies to who cannot edit contacts', async () => {
    permissions.edit = false;
    CompanySearchAPI.search.mockResolvedValue(answer([place(1)]));
    const wrapper = await mountPage();
    await searchFor(wrapper);

    expect(rows(wrapper)).toHaveLength(1);
    expect(wrapper.find('input[type="checkbox"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="company-search-create"]').exists()).toBe(
      false
    );
  });

  it('shows the error of the server, without retry at the monthly limit', async () => {
    CompanySearchAPI.search.mockRejectedValue({
      response: {
        data: {
          code: 'monthly_limit',
          message: 'O limite de buscas do mês acabou.',
          usage: { ...USAGE, searches_this_month: 100 },
        },
      },
    });
    const wrapper = await mountPage();
    await searchFor(wrapper);

    expect(wrapper.get('[role="alert"]').text()).toBe(
      'O limite de buscas do mês acabou.'
    );
    expect(wrapper.text()).not.toContain('Tentar de novo');
    expect(wrapper.get('[data-testid="company-search-usage"]').text()).toBe(
      '100 de 100 buscas este mês'
    );
  });

  it('shows a plain error with a way to try again', async () => {
    CompanySearchAPI.search.mockRejectedValue(new Error('offline'));
    const wrapper = await mountPage();
    await searchFor(wrapper);

    expect(wrapper.get('[role="alert"]').text()).toBe(
      'Não deu para buscar agora. Tente de novo.'
    );
    CompanySearchAPI.search.mockResolvedValue(answer([place(1)]));
    await wrapper
      .findAll('button')
      .find(button => button.text() === 'Tentar de novo')
      .trigger('click');
    await flushPromises();

    expect(rows(wrapper)).toHaveLength(1);
  });

  it('sends an administrator without a key to the Serper.dev page', async () => {
    CompanySearchAPI.usage.mockResolvedValue({
      data: { usage: { key_present: false, searches_this_month: 0 } },
    });
    const wrapper = await mountPage();

    expect(wrapper.find('form').exists()).toBe(false);
    expect(
      wrapper.get('[data-testid="company-search-no-key"]').text()
    ).toContain('Configurações > Integrações > Serper.dev');
    await wrapper
      .get('[data-testid="company-search-open-serper"]')
      .trigger('click');

    expect(push).toHaveBeenCalledWith({
      name: 'settings_integrations_serper',
      params: { accountId: 2 },
    });
  });

  it('asks an agent without a key to call an administrator', async () => {
    permissions.admin = false;
    CompanySearchAPI.usage.mockResolvedValue({
      data: { usage: { key_present: false, searches_this_month: 0 } },
    });
    const wrapper = await mountPage();

    expect(wrapper.text()).toContain('Peça a um administrador');
    expect(
      wrapper.find('[data-testid="company-search-open-serper"]').exists()
    ).toBe(false);
  });
});
