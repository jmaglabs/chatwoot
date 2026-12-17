import { flushPromises, mount } from '@vue/test-utils';
import { defineComponent, h, ref } from 'vue';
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
    create: vi.fn(),
    flowJson: vi.fn(),
    uploadJson: vi.fn(),
    publish: vi.fn(),
    deprecate: vi.fn(),
    deleteDraft: vi.fn(),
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

const PREVIEW_URL =
  'https://business.facebook.com/wa/manage/flows/998877/preview/?token=abc';

// Native <dialog> is not in jsdom; this stand-in keeps open/close and confirm.
const DialogStub = defineComponent({
  props: {
    title: { type: String, default: '' },
    description: { type: String, default: '' },
    confirmButtonLabel: { type: String, default: '' },
  },
  emits: ['confirm'],
  setup(props, { emit, expose }) {
    const isOpen = ref(false);
    expose({
      open: () => {
        isOpen.value = true;
      },
      close: () => {
        isOpen.value = false;
      },
    });
    return () =>
      isOpen.value
        ? h('div', { 'data-test-id': 'confirm-dialog' }, [
            h('p', props.title),
            h('p', props.description),
            h(
              'button',
              { 'data-test-id': 'confirm-ok', onClick: () => emit('confirm') },
              props.confirmButtonLabel
            ),
          ])
        : null;
  },
});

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
        Dialog: DialogStub,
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
    WhatsappFlowsAPI.preview.mockResolvedValue({
      data: { preview_url: PREVIEW_URL },
    });
  });

  const buttonNamed = (wrapper, text) =>
    wrapper.findAll('button').find(button => button.text() === text);

  const openFlow = async (wrapper, index) => {
    await wrapper
      .findAll('[data-test-id="flows-row"]')
      [index].findAll('button')
      .find(button => button.text() === 'Configure')
      .trigger('click');
    await flushPromises();
    return wrapper.findComponent(WhatsappFlowDetail);
  };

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

  it('shows the Meta preview inside the page at 430 x 800', async () => {
    const wrapper = await mountPage();
    const detail = await openFlow(wrapper, 0);

    const frame = detail.find('[data-test-id="flow-preview-frame"]');
    expect(WhatsappFlowsAPI.preview).toHaveBeenCalledWith(3, 4);
    expect(frame.attributes()).toMatchObject({
      src: PREVIEW_URL,
      width: '430',
      height: '800',
    });
  });

  it('creates a Flow in its own view with nothing pre-selected', async () => {
    const created = {
      ...DRAFT,
      id: 9,
      name: 'Pesquisa NPS',
      validation_errors: [],
    };
    WhatsappFlowsAPI.create.mockResolvedValue({ data: created });
    const wrapper = await mountPage();

    await wrapper.find('[data-test-id="flows-new"]').trigger('click');
    expect(wrapper.find('[data-test-id="flows-table"]').exists()).toBe(false);
    const submit = wrapper.find('[data-test-id="flow-create-submit"]');
    expect(
      wrapper
        .findAll('[data-test-id="flow-create-category"] input')
        .every(input => !input.element.checked)
    ).toBe(true);
    expect(wrapper.find('select').element.value).toBe('');
    expect(submit.attributes('disabled')).toBeDefined();

    await wrapper
      .find('[data-test-id="flow-create-name"]')
      .setValue('Pesquisa NPS');
    const survey = wrapper
      .findAll('[data-test-id="flow-create-category"]')
      .find(label => label.text() === 'Survey');
    await survey.find('input').setValue(true);
    await wrapper.find('[data-test-id="flow-create-submit"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.create).toHaveBeenCalledWith(3, {
      name: 'Pesquisa NPS',
      categories: ['SURVEY'],
      cloneFlowId: '',
    });
    expect(wrapper.findComponent(WhatsappFlowDetail).props('flow').id).toBe(9);
  });

  it('only publishes after the confirmation and blocks drafts with errors', async () => {
    WhatsappFlowsAPI.getForInbox.mockResolvedValue({
      data: {
        payload: [
          DRAFT,
          { ...DRAFT, id: 6, name: 'Pronto', validation_errors: [] },
        ],
      },
    });
    WhatsappFlowsAPI.publish.mockResolvedValue({
      data: {
        ...DRAFT,
        id: 6,
        name: 'Pronto',
        status: 'PUBLISHED',
        validation_errors: [],
      },
    });
    const wrapper = await mountPage();

    let detail = await openFlow(wrapper, 0);
    expect(
      detail.find('[data-test-id="flow-publish"]').attributes('disabled')
    ).toBeDefined();
    await buttonNamed(detail, 'Back to Flows').trigger('click');

    detail = await openFlow(wrapper, 1);
    await detail.find('[data-test-id="flow-publish"]').trigger('click');
    const dialog = wrapper.find('[data-test-id="confirm-dialog"]');
    expect(dialog.text()).toContain('cannot be undone');
    expect(WhatsappFlowsAPI.publish).not.toHaveBeenCalled();

    await dialog.find('[data-test-id="confirm-ok"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.publish).toHaveBeenCalledWith(3, 6);
    expect(alert).toHaveBeenCalledWith('Flow published');
    expect(wrapper.findComponent(WhatsappFlowDetail).props('flow').status).toBe(
      'PUBLISHED'
    );
  });

  it('deprecates a published Flow after the confirmation', async () => {
    WhatsappFlowsAPI.deprecate.mockResolvedValue({
      data: { ...FLOW, status: 'DEPRECATED' },
    });
    const wrapper = await mountPage();
    const detail = await openFlow(wrapper, 0);

    expect(detail.find('[data-test-id="flow-delete"]').exists()).toBe(false);
    await detail.find('[data-test-id="flow-deprecate"]').trigger('click');
    await wrapper.find('[data-test-id="confirm-ok"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.deprecate).toHaveBeenCalledWith(3, 4);
  });

  it('deletes a draft and goes back to the list', async () => {
    WhatsappFlowsAPI.deleteDraft.mockResolvedValue({});
    const wrapper = await mountPage();
    const detail = await openFlow(wrapper, 1);

    await detail.find('[data-test-id="flow-delete"]').trigger('click');
    await wrapper.find('[data-test-id="confirm-ok"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.deleteDraft).toHaveBeenCalledWith(3, 5);
    const rows = wrapper.findAll('[data-test-id="flows-row"]');
    expect(rows).toHaveLength(1);
    expect(rows[0].text()).toContain('Cadastro');
  });

  it('warns about the lead rules a deleted draft turns off', async () => {
    WhatsappFlowsAPI.getForInbox.mockResolvedValue({
      data: {
        payload: [
          {
            ...DRAFT,
            lead_rules: [
              { id: 1, name: 'Leads do Flow', active: true },
              { id: 2, name: 'Regra antiga', active: false },
            ],
          },
        ],
      },
    });
    WhatsappFlowsAPI.deleteDraft.mockResolvedValue({
      data: { deactivated_lead_rules: ['Leads do Flow'] },
    });
    const wrapper = await mountPage();
    const detail = await openFlow(wrapper, 0);

    await detail.find('[data-test-id="flow-delete"]').trigger('click');
    const dialog = wrapper.find('[data-test-id="confirm-dialog"]');
    expect(dialog.text()).toContain('will be turned off: Leads do Flow.');
    expect(dialog.text()).not.toContain('Regra antiga');

    await dialog.find('[data-test-id="confirm-ok"]').trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith(
      'Draft deleted. Lead rules turned off: Leads do Flow'
    );
  });

  it('checks the Flow JSON before sending and shows Meta errors by line', async () => {
    const metaError = {
      error: 'INVALID_PROPERTY_VALUE',
      message: 'Valor inválido',
      line_start: 5,
      line_end: 5,
      column_start: 9,
      column_end: 20,
      pointers: [{ line_start: 5, column_start: 9, path: 'screens[0].layout' }],
    };
    WhatsappFlowsAPI.uploadJson.mockResolvedValue({
      data: { ...DRAFT, validation_errors: [metaError] },
    });
    const wrapper = await mountPage();
    const detail = await openFlow(wrapper, 1);
    const textarea = detail.find('[data-test-id="flow-json-text"]');

    await textarea.setValue('{\n  "version": "7.3",\n  screens\n}');
    await detail.find('[data-test-id="flow-json-submit"]').trigger('click');
    await flushPromises();
    expect(detail.find('[data-test-id="flow-json-error"]').text()).toContain(
      'Invalid JSON at line 3'
    );
    expect(WhatsappFlowsAPI.uploadJson).not.toHaveBeenCalled();

    await textarea.setValue('{"version": "7.3", "screens": []}');
    await detail.find('[data-test-id="flow-json-submit"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.uploadJson).toHaveBeenCalledWith(
      3,
      5,
      '{"version": "7.3", "screens": []}'
    );
    const shown = wrapper.find('[data-test-id="flow-validation-error"]');
    expect(shown.text()).toContain('Line 5, column 9');
    expect(shown.text()).toContain('Valor inválido');
    expect(shown.text()).toContain('screens[0].layout');
  });
});
