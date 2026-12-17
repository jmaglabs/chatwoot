import { mount } from '@vue/test-utils';
import ExternalLookupBadge from '../ExternalLookupBadge.vue';
import ExternalLookupResult from '../ExternalLookupResult.vue';
import ExternalLookupSection from '../ExternalLookupSection.vue';

const RECORD = {
  found: true,
  name: 'Maria Exemplo',
  external_id: 'CLI-0001',
  profile_url: 'https://crm.example.com/clientes/CLI-0001',
  fields: [
    { label: 'Plano', value: 'Premium', type: 'badge', color: 'green' },
    { label: 'Situação', value: 'Em atraso', type: 'badge', color: 'red' },
    { label: 'Contrato', value: 'https://crm.example.com/c/1', type: 'link' },
    // eslint-disable-next-line no-script-url
    { label: 'Atalho', value: 'javascript:alert(1)', type: 'link' },
    {
      label: 'Senha',
      value: 'https://user:pass@crm.example.com',
      type: 'link',
    },
    { label: 'Observação', value: '<img src=x onerror=alert(1)><b>oi</b>' },
  ],
};

describe('ExternalLookupBadge', () => {
  it.each([
    ['loading', 'LOADING'],
    ['found', 'FOUND'],
    ['not_found', 'NOT_FOUND'],
    ['error', 'ERROR'],
    ['no_data', 'NO_DATA'],
  ])('shows the %s state', (status, key) => {
    const wrapper = mount(ExternalLookupBadge, {
      props: { status, systemName: 'CRM Exemplo' },
    });
    const badge = wrapper.find('[data-testid="external-lookup-badge"]');

    expect(badge.attributes('data-status')).toBe(status);
    expect(badge.text()).toBe(`EXTERNAL_CONTACT_LOOKUP.PANEL.BADGE.${key}`);
  });

  it('renders nothing while idle', () => {
    const wrapper = mount(ExternalLookupBadge, { props: { status: 'idle' } });

    expect(wrapper.find('[data-testid="external-lookup-badge"]').exists()).toBe(
      false
    );
  });

  it('never claims a verified identity', () => {
    const wrapper = mount(ExternalLookupBadge, { props: { status: 'found' } });

    expect(wrapper.html().toLowerCase()).not.toContain('verif');
  });

  it('asks to open the section when clicked', async () => {
    const wrapper = mount(ExternalLookupBadge, { props: { status: 'found' } });
    await wrapper.find('button').trigger('click');

    expect(wrapper.emitted('open')).toHaveLength(1);
  });
});

describe('ExternalLookupResult', () => {
  const mountResult = (data = RECORD) =>
    mount(ExternalLookupResult, { props: { data } });

  it('shows the name, the external id and every field', () => {
    const wrapper = mountResult();

    expect(wrapper.find('[data-testid="external-lookup-name"]').text()).toBe(
      'Maria Exemplo'
    );
    expect(
      wrapper.find('[data-testid="external-lookup-external-id"]').text()
    ).toContain('CLI-0001');
    expect(
      wrapper.findAll('[data-testid="external-lookup-field"]')
    ).toHaveLength(6);
  });

  it('colors badges from the closed list', () => {
    const badges = mountResult().findAll(
      '[data-testid="external-lookup-field-badge"]'
    );

    expect(badges[0].classes()).toContain('text-n-teal-11');
    expect(badges[1].classes()).toContain('text-n-ruby-11');
  });

  it('only turns https links without credentials into links', () => {
    const links = mountResult()
      .findAll('a')
      .map(link => link.attributes('href'));

    expect(links).toEqual([
      'https://crm.example.com/c/1',
      'https://crm.example.com/clientes/CLI-0001',
    ]);
  });

  it('opens links safely in a new tab', () => {
    mountResult()
      .findAll('a')
      .forEach(link => {
        expect(link.attributes('target')).toBe('_blank');
        expect(link.attributes('rel')).toBe('noopener noreferrer nofollow');
      });
  });

  it('renders HTML from the external system as plain text', () => {
    const wrapper = mountResult();

    expect(wrapper.find('img').exists()).toBe(false);
    expect(wrapper.find('b').exists()).toBe(false);
    expect(wrapper.text()).toContain('<img src=x onerror=alert(1)><b>oi</b>');
  });

  it('hides the profile link when it is not https', () => {
    const wrapper = mountResult({
      ...RECORD,
      profile_url: 'http://crm.example.com/clientes/CLI-0001',
    });

    expect(
      wrapper.find('[data-testid="external-lookup-profile-link"]').exists()
    ).toBe(false);
  });
});

describe('ExternalLookupSection', () => {
  const mountSection = props =>
    mount(ExternalLookupSection, {
      props: { systemName: 'CRM Exemplo', ...props },
    });

  it('shows the record when found', () => {
    const wrapper = mountSection({
      status: 'found',
      result: {
        status: 'found',
        data: RECORD,
        looked_up_at: '2026-12-17T12:00:00Z',
        cached: true,
      },
    });

    expect(
      wrapper.find('[data-testid="external-lookup-result"]').exists()
    ).toBe(true);
    expect(
      wrapper.find('[data-testid="external-lookup-time"]').text()
    ).toContain('EXTERNAL_CONTACT_LOOKUP.PANEL.CACHED');
    expect(
      wrapper.find('[data-testid="external-lookup-refresh"]').exists()
    ).toBe(true);
  });

  it.each([
    ['not_found', 'EXTERNAL_CONTACT_LOOKUP.PANEL.NOT_FOUND'],
    ['no_data', 'EXTERNAL_CONTACT_LOOKUP.PANEL.NO_DATA'],
    ['loading', 'EXTERNAL_CONTACT_LOOKUP.PANEL.LOADING'],
  ])('shows the %s message', (status, text) => {
    expect(mountSection({ status }).text()).toContain(text);
  });

  it('explains errors in plain words and offers a retry', async () => {
    const wrapper = mountSection({ status: 'error', errorCode: 'timeout' });

    expect(wrapper.text()).toContain(
      'EXTERNAL_CONTACT_LOOKUP.PANEL.AGENT_ERRORS.timeout'
    );
    expect(wrapper.text()).toContain(
      'EXTERNAL_CONTACT_LOOKUP.PANEL.ERROR_HINT'
    );
    await wrapper
      .find('[data-testid="external-lookup-retry"]')
      .trigger('click');
    expect(wrapper.emitted('refresh')).toHaveLength(1);
  });

  it('uses a generic reason for technical error codes', () => {
    const wrapper = mountSection({
      status: 'error',
      errorCode: 'contract_missing_name',
    });

    expect(wrapper.text()).toContain(
      'EXTERNAL_CONTACT_LOOKUP.PANEL.AGENT_ERRORS.default'
    );
    expect(wrapper.text()).not.toContain('contract_missing_name');
  });

  it('asks for a fresh lookup on refresh', async () => {
    const wrapper = mountSection({ status: 'not_found' });
    await wrapper
      .find('[data-testid="external-lookup-refresh"]')
      .trigger('click');

    expect(wrapper.emitted('refresh')).toHaveLength(1);
  });
});

describe('toIntlLocale', () => {
  it('turns Chatwoot locales into tags Intl accepts', async () => {
    const { toIntlLocale } = await import('../intlLocale');

    expect(toIntlLocale('pt_BR')).toBe('pt-BR');
    expect(toIntlLocale('en')).toBe('en');
    expect(toIntlLocale('not a locale!')).toBeUndefined();
    expect(() => (1234.5).toLocaleString(toIntlLocale('pt_BR'))).not.toThrow();
  });
});
