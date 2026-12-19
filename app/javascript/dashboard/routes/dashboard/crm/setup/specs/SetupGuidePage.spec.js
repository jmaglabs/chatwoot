import { mount } from '@vue/test-utils';
import ptBR from 'dashboard/i18n/locale/pt_BR/crmSetup.json';
import en from 'dashboard/i18n/locale/en/crmSetup.json';
import SetupGuidePage from '../SetupGuidePage.vue';
import { GUIDE_STEPS } from '../helpers';

const mocks = vi.hoisted(() => ({ push: vi.fn() }));

vi.mock('vue-router', () => ({ useRouter: () => ({ push: mocks.push }) }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<header><h1>{{ title }}</h1><slot name="actions" /></header>',
  },
}));

const fields = step => [
  'TITLE',
  'WHERE',
  'TEXT',
  ...(step.example ? ['EXAMPLE'] : []),
];

describe('Passo a passo da IA', () => {
  beforeEach(() => vi.clearAllMocks());

  it('shows the ten steps in order, with the examples marked as made up', () => {
    const wrapper = mount(SetupGuidePage, {
      global: { stubs: { RouterLink: true } },
    });

    const steps = wrapper.findAll('[data-testid^="setup-guide-step-"]');
    expect(steps).toHaveLength(10);
    expect(steps.map(step => step.attributes('data-testid'))).toEqual(
      GUIDE_STEPS.map(step => `setup-guide-step-${step.id}`)
    );
    expect(steps[0].text()).toContain('CRM_SETUP.GUIDE.STEPS.OPEN.WHERE');
    expect(steps[4].text()).toContain(
      'CRM_SETUP.GUIDE.STEPS.ASSISTANT.EXAMPLE'
    );
    expect(steps[6].text()).not.toContain('EXAMPLE');
    expect(wrapper.find('[data-testid="setup-guide-examples"]').exists()).toBe(
      true
    );
  });

  it('goes back to the Configuração inicial', async () => {
    const wrapper = mount(SetupGuidePage, {
      global: { stubs: { RouterLink: true } },
    });

    await wrapper
      .get('[data-testid="setup-guide-open-setup"]')
      .trigger('click');

    expect(mocks.push).toHaveBeenCalledWith({
      name: 'crm_setup',
      params: undefined,
      query: undefined,
    });
  });

  it.each([
    ['pt_BR', ptBR],
    ['en', en],
  ])('has every text of the guide in %s', (_lang, locale) => {
    const guide = locale.CRM_SETUP.GUIDE;
    ['OPEN', 'TITLE', 'DESCRIPTION', 'OPEN_SETUP', 'EXAMPLES_NOTE'].forEach(
      key => expect(guide[key]).toBeTruthy()
    );
    GUIDE_STEPS.forEach(step => {
      fields(step).forEach(field =>
        expect(guide.STEPS[step.id][field]).toBeTruthy()
      );
    });
    expect(Object.keys(guide.STEPS)).toEqual(GUIDE_STEPS.map(step => step.id));
  });
});
