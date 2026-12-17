import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import WhatsappFlowsPage from '../WhatsappFlowsPage.vue';
import WhatsappFlowDetail from '../whatsappFlows/WhatsappFlowDetail.vue';

const { alert, dispatch } = vi.hoisted(() => ({
  alert: vi.fn(),
  dispatch: vi.fn(),
}));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
  useMapGetter: () =>
    ref(() => [{ attribute_key: 'cidade', attribute_display_name: 'Cidade' }]),
}));
vi.mock('dashboard/api/whatsappFlows', () => ({
  default: {
    getForInbox: vi.fn(),
    sync: vi.fn(),
    preview: vi.fn(),
    updateContactMapping: vi.fn(),
  },
}));

withFullI18n();

const FLOW = {
  id: 4,
  flow_id: '998877',
  name: 'Cadastro',
  status: 'PUBLISHED',
  categories: ['SIGN_UP', 'LEAD_GENERATION'],
  validation_errors: [],
  screens: [{ id: 'WELCOME', title: 'Boas-vindas' }],
  field_labels: { full_name: 'Nome completo' },
  field_options: {},
  contact_mapping: {},
};

const DRAFT = {
  ...FLOW,
  id: 5,
  name: 'Pesquisa',
  status: 'DRAFT',
  categories: ['SURVEY'],
  validation_errors: [{ error: 'INVALID', message: 'Tela sem rodapé' }],
};

const mountPage = async () => {
  const wrapper = mount(WhatsappFlowsPage, {
    props: { inbox: { id: 3 } },
    global: {
      stubs: {
        NextButton: {
          props: ['label'],
          emits: ['click'],
          template: '<button @click="$emit(\'click\')">{{ label }}</button>',
        },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

describe('WhatsappFlowsPage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    WhatsappFlowsAPI.getForInbox.mockResolvedValue({
      data: {
        payload: [FLOW, DRAFT],
        synced_at: 1700000000,
        business_account_id: '555',
      },
    });
  });

  it('lists the Flows with status, categories and Meta errors', async () => {
    const wrapper = await mountPage();
    const rows = wrapper.findAll('[data-test-id="flows-row"]');

    expect(WhatsappFlowsAPI.getForInbox).toHaveBeenCalledWith(3);
    expect(rows).toHaveLength(2);
    expect(rows[0].text()).toContain('Cadastro');
    expect(rows[0].text()).toContain('Published');
    expect(rows[0].text()).toContain('Sign up, Lead generation');
    expect(rows[1].text()).toContain('Draft');
    expect(rows[1].text()).toContain('1 validation error at Meta');
    expect(wrapper.find('a').attributes('href')).toBe(
      'https://business.facebook.com/wa/manage/flows/?waba_id=555'
    );
  });

  it('syncs on demand and shows the new list', async () => {
    WhatsappFlowsAPI.sync.mockResolvedValue({
      data: { payload: [FLOW], synced_at: 1700000100 },
    });
    const wrapper = await mountPage();

    await wrapper.find('[data-test-id="flows-sync"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.sync).toHaveBeenCalledWith(3);
    expect(wrapper.findAll('[data-test-id="flows-row"]')).toHaveLength(1);
    expect(alert).toHaveBeenCalledWith('Flows synced with Meta');
  });

  it('shows the error Meta returned when the sync fails', async () => {
    WhatsappFlowsAPI.sync.mockRejectedValue({
      response: { data: { error: 'Token sem permissão' } },
    });
    const wrapper = await mountPage();

    await wrapper.find('[data-test-id="flows-sync"]').trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith('Token sem permissão');
  });

  it('opens a Flow in its own view and saves the contact mapping', async () => {
    WhatsappFlowsAPI.updateContactMapping.mockResolvedValue({
      data: { ...FLOW, contact_mapping: { full_name: 'name' } },
    });
    const wrapper = await mountPage();

    await wrapper
      .findAll('button')
      .find(button => button.text() === 'Configure')
      .trigger('click');
    expect(wrapper.find('[data-test-id="flows-table"]').exists()).toBe(false);
    const detail = wrapper.findComponent(WhatsappFlowDetail);
    expect(detail.exists()).toBe(true);

    const select = detail.find('[data-test-id="flow-mapping-row"] select');
    expect(select.element.value).toBe('');
    await select.setValue('name');
    await detail
      .findAll('button')
      .find(button => button.text() === 'Save')
      .trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.updateContactMapping).toHaveBeenCalledWith(3, 4, {
      full_name: 'name',
    });
    expect(alert).toHaveBeenCalledWith('Settings saved');
  });
});
