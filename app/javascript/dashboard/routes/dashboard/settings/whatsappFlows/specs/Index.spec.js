/* eslint-disable no-template-curly-in-string */
import { flushPromises, mount } from '@vue/test-utils';
import { KeepAlive, defineComponent, h, ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import FlowsIndex from '../Index.vue';
import WhatsappFlowDetail from '../components/WhatsappFlowDetail.vue';

const { alert, dispatch, push, route } = vi.hoisted(() => ({
  alert: vi.fn(),
  dispatch: vi.fn(),
  push: vi.fn(),
  route: { query: {} },
}));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/store', async () => {
  const { ref: vueRef } = await import('vue');
  return {
    useStore: () => ({ dispatch }),
    useMapGetter: key =>
      key === 'inboxes/getInboxes'
        ? vueRef([])
        : vueRef(() => [
            { attribute_key: 'cidade', attribute_display_name: 'Cidade' },
          ]),
  };
});
vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => route,
  useRouter: () => ({ push }),
}));
vi.mock('dashboard/api/whatsappFlows', () => ({
  default: {
    getAll: vi.fn(),
    sync: vi.fn(),
    updateContactMapping: vi.fn(),
    create: vi.fn(),
    flowJson: vi.fn(),
    uploadJson: vi.fn(),
    publish: vi.fn(),
    deprecate: vi.fn(),
    deleteFlow: vi.fn(),
  },
}));

withFullI18n();

const SALES = {
  id: 3,
  name: 'Vendas',
  phone_number: '+5511999990001',
  synced_at: 1700000000,
};
const SUPPORT = {
  id: 8,
  name: 'Suporte',
  phone_number: '+5511999990002',
  synced_at: null,
};

const FLOW = {
  id: 4,
  inbox_id: 3,
  inbox_name: 'Vendas',
  flow_id: '998877',
  name: 'Cadastro',
  status: 'PUBLISHED',
  categories: ['SIGN_UP', 'LEAD_GENERATION'],
  validation_errors: [],
  screens: [{ id: 'WELCOME', title: 'Boas-vindas' }],
  field_labels: { full_name: 'Nome completo' },
  field_options: {},
  contact_mapping: {},
  lead_rules: [],
};

const DRAFT = {
  ...FLOW,
  id: 5,
  inbox_id: 8,
  inbox_name: 'Suporte',
  name: 'Pesquisa',
  status: 'DRAFT',
  categories: ['SURVEY'],
  validation_errors: [{ error: 'INVALID', message: 'Tela sem rodapé' }],
};

const OLD = {
  ...FLOW,
  id: 6,
  name: 'Antigo',
  status: 'DEPRECATED',
  categories: ['OTHER'],
};

const SIMPLE_FLOW_JSON = {
  version: '7.3',
  screens: [
    {
      id: 'WELCOME',
      title: 'Boas-vindas',
      terminal: true,
      success: true,
      layout: {
        type: 'SingleColumnLayout',
        children: [
          {
            type: 'TextInput',
            name: 'full_name',
            label: 'Nome',
            required: true,
            'input-type': 'text',
          },
          {
            type: 'Footer',
            label: 'Enviar',
            'on-click-action': {
              name: 'complete',
              payload: { full_name: '${form.full_name}' },
            },
          },
        ],
      },
    },
  ],
};

// Native <dialog> is not in jsdom; this stand-in keeps open/close and confirm.
const DialogStub = defineComponent({
  props: {
    title: { type: String, default: '' },
    description: { type: String, default: '' },
    confirmButtonLabel: { type: String, default: '' },
  },
  emits: ['confirm'],
  setup(props, { emit, expose, slots }) {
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
            slots.description?.() || h('p', props.description),
            h(
              'button',
              { 'data-test-id': 'confirm-ok', onClick: () => emit('confirm') },
              props.confirmButtonLabel
            ),
          ])
        : null;
  },
});

// Keeps the slots of the real header and its search box.
const HeaderStub = defineComponent({
  props: {
    title: { type: String, default: '' },
    searchQuery: { type: String, default: '' },
  },
  emits: ['update:searchQuery'],
  setup(props, { emit, slots }) {
    return () =>
      h('div', [
        h('h1', props.title),
        slots.meta?.(),
        h('input', {
          'data-test-id': 'flows-search',
          value: props.searchQuery,
          onInput: event => emit('update:searchQuery', event.target.value),
        }),
        slots.tabs?.(),
        slots.count?.(),
        slots.actions?.(),
      ]);
  },
});

const mountPage = async () => {
  const Host = defineComponent({
    render: () => h(KeepAlive, null, [h(FlowsIndex)]),
  });
  const wrapper = mount(Host, {
    global: {
      stubs: {
        Dialog: DialogStub,
        BaseSettingsHeader: HeaderStub,
        'woot-loading-state': true,
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const rows = wrapper => wrapper.findAll('[data-test-id="flows-row"]');
const rowNamed = (wrapper, name) =>
  rows(wrapper).find(row => row.text().includes(name));

const openMenu = async (wrapper, name) => {
  const row = rowNamed(wrapper, name);
  await row.find('[data-test-id="flows-row-more"]').trigger('click');
  return row.find('[data-test-id="flows-row-menu"]');
};

const menuButton = (menu, label) =>
  menu.findAll('button').find(button => button.text() === label);

const chooseFilter = async (wrapper, key, label) => {
  await wrapper.find(`[data-test-id="flows-filter-${key}"]`).trigger('click');
  await wrapper
    .findAll('button')
    .find(button => button.text() === label)
    .trigger('click');
};

describe('WhatsApp Flows screen', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    route.query = {};
    WhatsappFlowsAPI.getAll.mockResolvedValue({
      data: { payload: [FLOW, DRAFT, OLD], inboxes: [SALES, SUPPORT] },
    });
    WhatsappFlowsAPI.updateContactMapping.mockImplementation(
      (inboxId, flowId, mapping) =>
        Promise.resolve({ data: { contact_mapping: mapping } })
    );
  });

  it('lists the Flows of every number with status, categories and number', async () => {
    const wrapper = await mountPage();

    expect(WhatsappFlowsAPI.getAll).toHaveBeenCalledTimes(1);
    expect(dispatch).toHaveBeenCalledWith('inboxes/get');
    expect(wrapper.find('h1').text()).toBe('WhatsApp Flows');
    expect(rows(wrapper)).toHaveLength(3);
    expect(wrapper.find('[data-test-id="flows-count"]').text()).toBe('3 flows');

    const published = rowNamed(wrapper, 'Cadastro');
    expect(published.text()).toContain('Published');
    expect(published.text()).toContain('Sign up, Lead generation');
    expect(published.find('[data-test-id="flows-row-number"]').text()).toBe(
      'Vendas · +5511999990001'
    );
    const draft = rowNamed(wrapper, 'Pesquisa');
    expect(draft.text()).toContain('Draft');
    expect(draft.text()).toContain('1 validation error at Meta');
    expect(draft.find('[data-test-id="flows-row-number"]').text()).toBe(
      'Suporte · +5511999990002'
    );
    expect(rowNamed(wrapper, 'Antigo').text()).toContain('Deprecated');
  });

  it('does not send the user to the Meta Flow Builder', async () => {
    const wrapper = await mountPage();
    expect(wrapper.text()).toContain('Last sync');
    expect(wrapper.find('[data-test-id="flows-sync"]').exists()).toBe(true);
    expect(wrapper.text()).not.toContain('Flow Builder');
    expect(wrapper.find('a[href*="business.facebook.com"]').exists()).toBe(
      false
    );
  });

  it('filters by number, status, category and search', async () => {
    const wrapper = await mountPage();

    await chooseFilter(wrapper, 'inbox', 'Suporte');
    expect(rows(wrapper).map(row => row.text())).toEqual([
      expect.stringContaining('Pesquisa'),
    ]);
    expect(wrapper.find('[data-test-id="flows-count"]').text()).toBe('1 flow');

    await chooseFilter(wrapper, 'inbox', 'All inboxes');
    await chooseFilter(wrapper, 'status', 'Deprecated');
    expect(rows(wrapper)).toHaveLength(1);
    expect(rows(wrapper)[0].text()).toContain('Antigo');

    await chooseFilter(wrapper, 'status', 'All statuses');
    await chooseFilter(wrapper, 'category', 'Lead generation');
    expect(rows(wrapper)).toHaveLength(1);
    expect(rows(wrapper)[0].text()).toContain('Cadastro');

    await chooseFilter(wrapper, 'category', 'All categories');
    await wrapper.find('[data-test-id="flows-search"]').setValue('pesq');
    expect(rows(wrapper)).toHaveLength(1);
    expect(rows(wrapper)[0].text()).toContain('Pesquisa');

    await wrapper.find('[data-test-id="flows-search"]').setValue('zzzz');
    expect(wrapper.find('[data-test-id="flows-no-results"]').exists()).toBe(
      true
    );
  });

  it('opens already filtered by the number of the inbox link', async () => {
    route.query = { inbox_id: '3' };
    const wrapper = await mountPage();

    expect(rows(wrapper)).toHaveLength(2);
    expect(rows(wrapper).every(row => row.text().includes('Vendas'))).toBe(
      true
    );
    expect(
      wrapper.find('[data-test-id="flows-filter-inbox"]').text()
    ).toContain('Vendas');
  });

  it('syncs every number and names the ones that failed', async () => {
    WhatsappFlowsAPI.sync.mockImplementation(inboxId =>
      inboxId === 8
        ? Promise.reject(new Error('Token'))
        : Promise.resolve({ data: {} })
    );
    const wrapper = await mountPage();

    await wrapper.find('[data-test-id="flows-sync"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.sync.mock.calls).toEqual([[3], [8]]);
    expect(WhatsappFlowsAPI.getAll).toHaveBeenCalledTimes(2);
    expect(alert).toHaveBeenCalledWith(
      'Some numbers could not be synced with Meta: Suporte'
    );
  });

  it('shows the error Meta returned when the only number fails to sync', async () => {
    WhatsappFlowsAPI.getAll.mockResolvedValue({
      data: { payload: [FLOW], inboxes: [SALES] },
    });
    WhatsappFlowsAPI.sync.mockRejectedValue({
      response: { data: { error: 'Token sem permissão' } },
    });
    const wrapper = await mountPage();

    await wrapper.find('[data-test-id="flows-sync"]').trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith('Token sem permissão');
  });

  it('links a refused token on sync to the inbox Configuration', async () => {
    WhatsappFlowsAPI.getAll.mockResolvedValue({
      data: { payload: [FLOW], inboxes: [SALES] },
    });
    WhatsappFlowsAPI.sync.mockRejectedValue({
      response: {
        data: { error: 'Conexão expirou', error_kind: 'token', inbox_id: 3 },
      },
    });
    const wrapper = await mountPage();

    await wrapper.find('[data-test-id="flows-sync"]').trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith('Conexão expirou', {
      type: 'link',
      to: {
        name: 'settings_inbox_show',
        params: { inboxId: 3, tab: 'configuration' },
      },
      message: 'Open inbox configuration',
      duration: 10000,
    });
  });

  it('warns about a number whose Meta token was refused, even with no Flows', async () => {
    WhatsappFlowsAPI.getAll.mockResolvedValue({
      data: {
        payload: [],
        inboxes: [{ ...SALES, meta_token_rejected: true }, SUPPORT],
      },
    });
    const wrapper = await mountPage();

    const banners = wrapper.findAll('[data-test-id="flows-token-banner"]');
    expect(banners).toHaveLength(1);
    expect(banners[0].text()).toContain(
      'The Meta connection of the Vendas inbox has expired'
    );
    expect(banners[0].text()).not.toContain('Session has expired');

    await banners[0].find('button').trigger('click');

    expect(push).toHaveBeenCalledWith({
      name: 'settings_inbox_show',
      params: { inboxId: 3, tab: 'configuration' },
    });
  });

  it('keeps the draft and links to the inbox when Meta refuses the delete', async () => {
    WhatsappFlowsAPI.deleteFlow.mockRejectedValue({
      response: {
        data: {
          error: 'A conexão com a Meta expirou na caixa Suporte.',
          error_kind: 'token',
          inbox_id: 8,
        },
      },
    });
    const wrapper = await mountPage();
    const before = rows(wrapper).length;

    const menu = await openMenu(wrapper, 'Pesquisa');
    await menuButton(menu, 'Delete').trigger('click');
    await wrapper
      .find('[data-test-id="confirm-dialog"]')
      .find('[data-test-id="confirm-ok"]')
      .trigger('click');
    await flushPromises();

    expect(rows(wrapper)).toHaveLength(before);
    expect(rowNamed(wrapper, 'Pesquisa')).toBeTruthy();
    expect(alert).toHaveBeenCalledWith(
      'A conexão com a Meta expirou na caixa Suporte.',
      expect.objectContaining({
        type: 'link',
        to: expect.objectContaining({
          params: { inboxId: 8, tab: 'configuration' },
        }),
      })
    );
  });

  it('says when the account has no Cloud API number', async () => {
    WhatsappFlowsAPI.getAll.mockResolvedValue({
      data: { payload: [], inboxes: [] },
    });
    const wrapper = await mountPage();

    expect(wrapper.text()).toContain(
      'This account has no official WhatsApp API (Cloud) number'
    );
    expect(
      wrapper.find('[data-test-id="flows-new"]').attributes('disabled')
    ).toBeDefined();
  });

  it('has the actions of each status in the row menu', async () => {
    const wrapper = await mountPage();

    const draftMenu = await openMenu(wrapper, 'Pesquisa');
    expect(draftMenu.findAll('button').map(button => button.text())).toEqual([
      'Edit flow',
      'Configure',
      'Publish',
      'Delete',
    ]);
    expect(
      menuButton(draftMenu, 'Publish').attributes('disabled')
    ).toBeDefined();

    const publishedMenu = await openMenu(wrapper, 'Cadastro');
    expect(
      publishedMenu.findAll('button').map(button => button.text())
    ).toEqual(['Configure', 'Deprecate', 'Delete']);

    const oldMenu = await openMenu(wrapper, 'Antigo');
    expect(oldMenu.findAll('button').map(button => button.text())).toEqual([
      'Configure',
      'Delete',
    ]);
  });

  it('publishes from the list only after the confirmation, on the right number', async () => {
    const ready = { ...DRAFT, id: 9, name: 'Pronto', validation_errors: [] };
    WhatsappFlowsAPI.getAll.mockResolvedValue({
      data: { payload: [ready], inboxes: [SALES, SUPPORT] },
    });
    WhatsappFlowsAPI.publish.mockResolvedValue({
      data: { ...ready, inbox_name: undefined, status: 'PUBLISHED' },
    });
    const wrapper = await mountPage();

    const menu = await openMenu(wrapper, 'Pronto');
    await menuButton(menu, 'Publish').trigger('click');
    const dialog = wrapper.find('[data-test-id="confirm-dialog"]');
    expect(dialog.text()).toContain('cannot be undone');
    expect(WhatsappFlowsAPI.publish).not.toHaveBeenCalled();

    await dialog.find('[data-test-id="confirm-ok"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.publish).toHaveBeenCalledWith(8, 9);
    expect(alert).toHaveBeenCalledWith('Flow published');
    const row = rowNamed(wrapper, 'Pronto');
    expect(row.text()).toContain('Published');
    expect(row.text()).toContain('Suporte');
  });

  it('deprecates from the list after the confirmation', async () => {
    WhatsappFlowsAPI.deprecate.mockResolvedValue({
      data: { ...FLOW, status: 'DEPRECATED' },
    });
    const wrapper = await mountPage();

    const menu = await openMenu(wrapper, 'Cadastro');
    await menuButton(menu, 'Deprecate').trigger('click');
    await wrapper.find('[data-test-id="confirm-ok"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.deprecate).toHaveBeenCalledWith(3, 4);
    expect(rowNamed(wrapper, 'Cadastro').text()).toContain('Deprecated');
  });

  it('deletes a draft from the list and warns about its lead rules', async () => {
    WhatsappFlowsAPI.getAll.mockResolvedValue({
      data: {
        payload: [
          FLOW,
          {
            ...DRAFT,
            lead_rules: [
              { id: 1, name: 'Leads do Flow', active: true },
              { id: 2, name: 'Regra antiga', active: false },
            ],
          },
        ],
        inboxes: [SALES, SUPPORT],
      },
    });
    WhatsappFlowsAPI.deleteFlow.mockResolvedValue({
      data: { deactivated_lead_rules: ['Leads do Flow'] },
    });
    const wrapper = await mountPage();

    const menu = await openMenu(wrapper, 'Pesquisa');
    await menuButton(menu, 'Delete').trigger('click');
    const dialog = wrapper.find('[data-test-id="confirm-dialog"]');
    expect(dialog.text()).toContain('On Meta: the draft is deleted');
    expect(dialog.text()).toContain('will be turned off: Leads do Flow.');
    expect(dialog.text()).not.toContain('Regra antiga');

    await dialog.find('[data-test-id="confirm-ok"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.deleteFlow).toHaveBeenCalledWith(8, 5, 'DRAFT');
    expect(alert).toHaveBeenCalledWith(
      'Flow deleted. Lead rules turned off: Leads do Flow'
    );
    expect(rows(wrapper)).toHaveLength(1);
  });

  it('explains that a published Flow is deprecated on Meta before deleting it', async () => {
    WhatsappFlowsAPI.deleteFlow.mockResolvedValue({
      data: { deactivated_lead_rules: [] },
    });
    const wrapper = await mountPage();
    const before = rows(wrapper).length;

    const menu = await openMenu(wrapper, 'Cadastro');
    await menuButton(menu, 'Delete').trigger('click');
    const dialog = wrapper.find('[data-test-id="confirm-dialog"]');
    expect(dialog.text()).toContain('Delete the Flow "Cadastro"?');
    expect(
      dialog
        .findAll('[data-test-id="flow-action-line"]')
        .map(line => line.text())
    ).toEqual([
      expect.stringMatching(/^On Meta: the Flow will be deprecated.*undone/),
      expect.stringMatching(/^In Chatwoot: it leaves the list.*answers/),
    ]);
    const confirm = dialog.find('[data-test-id="confirm-ok"]');
    expect(confirm.text()).toBe('Deprecate and delete');
    expect(WhatsappFlowsAPI.deleteFlow).not.toHaveBeenCalled();

    await confirm.trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.deleteFlow).toHaveBeenCalledWith(3, 4, 'PUBLISHED');
    expect(alert).toHaveBeenCalledWith('Flow deleted');
    expect(rows(wrapper)).toHaveLength(before - 1);
  });

  it('says that nothing changes on Meta for a deprecated Flow', async () => {
    const wrapper = await mountPage();

    const menu = await openMenu(wrapper, 'Antigo');
    await menuButton(menu, 'Delete').trigger('click');

    const dialog = wrapper.find('[data-test-id="confirm-dialog"]');
    expect(dialog.text()).toContain('On Meta: nothing changes');
    expect(dialog.find('[data-test-id="confirm-ok"]').text()).toBe('Delete');
  });

  it('shows the new status when the Flow changed before the delete', async () => {
    WhatsappFlowsAPI.deleteFlow.mockRejectedValue({
      response: {
        data: {
          error: 'This Flow changed status and nothing was deleted.',
          error_kind: 'status_changed',
          flow: { ...DRAFT, status: 'PUBLISHED', validation_errors: [] },
        },
      },
    });
    const wrapper = await mountPage();
    const before = rows(wrapper).length;

    const menu = await openMenu(wrapper, 'Pesquisa');
    await menuButton(menu, 'Delete').trigger('click');
    await wrapper.find('[data-test-id="confirm-ok"]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-test-id="confirm-dialog"]').exists()).toBe(
      false
    );
    expect(rows(wrapper)).toHaveLength(before);
    expect(rowNamed(wrapper, 'Pesquisa').text()).toContain('Published');
  });

  it('has no preview button in the row or its menu, in any status', async () => {
    const statuses = [
      'DRAFT',
      'PUBLISHED',
      'DEPRECATED',
      'BLOCKED',
      'THROTTLED',
    ];
    WhatsappFlowsAPI.getAll.mockResolvedValue({
      data: {
        payload: statuses.map((status, index) => ({
          ...FLOW,
          id: 100 + index,
          name: `Flow ${status}`,
          status,
        })),
        inboxes: [SALES, SUPPORT],
      },
    });
    const wrapper = await mountPage();

    expect(rows(wrapper)).toHaveLength(statuses.length);
    rows(wrapper).forEach(row => {
      expect(row.findAll('button')).toHaveLength(1);
      expect(row.find('[data-test-id="flows-row-more"]').exists()).toBe(true);
    });
    await statuses.reduce(async (previous, status) => {
      await previous;
      const menu = await openMenu(wrapper, `Flow ${status}`);
      expect(menu.text()).toContain('Configure');
      expect(menu.text()).not.toContain('Preview');
    }, Promise.resolve());
  });

  it('opens a Flow in its own view and saves the contact mapping', async () => {
    WhatsappFlowsAPI.updateContactMapping.mockResolvedValue({
      data: { ...FLOW, contact_mapping: { full_name: 'name' } },
    });
    const wrapper = await mountPage();

    await rowNamed(wrapper, 'Cadastro').trigger('click');
    expect(wrapper.find('[data-test-id="flows-list"]').exists()).toBe(false);
    const detail = wrapper.findComponent(WhatsappFlowDetail);
    expect(detail.find('[data-test-id="flow-detail-inbox"]').text()).toBe(
      'Number: Vendas'
    );
    await flushPromises();
    // No Meta preview page inside the screen and no call to Meta for it.
    expect(WhatsappFlowsAPI.flowJson).not.toHaveBeenCalled();
    expect(detail.find('iframe').exists()).toBe(false);
    expect(detail.text()).not.toContain('Open in a new tab');
    expect(detail.find('[data-test-id="flow-preview-empty"]').text()).toContain(
      'This flow has no pages saved in Chatwoot yet.'
    );

    const select = detail.find('[data-test-id="flow-mapping-row"] select');
    expect(select.element.value).toBe('');
    expect(select.findAll('option').map(option => option.text())).toContain(
      'Contact phone (only when empty)'
    );
    // When to send in the conversation and when as a template button.
    const help = detail.find('[data-test-id="flow-send-help"]');
    expect(
      help.find('[data-test-id="flow-send-help-conversation"]').text()
    ).toContain('In the conversation (customer wrote in the last 24 h)');
    expect(
      help.find('[data-test-id="flow-send-help-template"]').text()
    ).toContain('As a template button (first contact or after 24 h)');
    expect(help.find('a').attributes()).toMatchObject({
      href: 'https://business.facebook.com/wa/manage/message-templates/',
      target: '_blank',
    });
    expect(help.text()).not.toContain('Publish the Flow first');
    await select.setValue('name');
    await detail.find('[data-test-id="flow-save"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.updateContactMapping).toHaveBeenCalledWith(3, 4, {
      full_name: 'name',
    });
    expect(alert).toHaveBeenCalledWith('Settings saved');

    await detail.find('[data-test-id="flow-back"]').trigger('click');
    expect(rowNamed(wrapper, 'Cadastro').text()).toContain('Vendas');
  });

  it('creates a Flow on the chosen number with nothing pre-selected', async () => {
    const created = {
      ...DRAFT,
      id: 10,
      inbox_id: 3,
      inbox_name: undefined,
      name: 'Pesquisa NPS',
      validation_errors: [],
    };
    WhatsappFlowsAPI.create.mockResolvedValue({ data: created });
    const wrapper = await mountPage();

    await wrapper.find('[data-test-id="flows-new"]').trigger('click');
    expect(wrapper.find('[data-test-id="flows-list"]').exists()).toBe(false);
    const inboxSelect = wrapper.find(
      '[data-test-id="flow-create-inbox"] select'
    );
    expect(inboxSelect.element.value).toBe('');
    expect(
      inboxSelect.findAll('option:not([disabled])').map(option => option.text())
    ).toEqual(['Vendas · +5511999990001', 'Suporte · +5511999990002']);
    expect(
      wrapper
        .findAll('[data-test-id="flow-create-category"] input')
        .every(input => !input.element.checked)
    ).toBe(true);
    expect(wrapper.find('[data-test-id="flow-create-clone"]').exists()).toBe(
      false
    );

    await wrapper
      .find('[data-test-id="flow-create-name"]')
      .setValue('Pesquisa NPS');
    const survey = wrapper
      .findAll('[data-test-id="flow-create-category"]')
      .find(label => label.text() === 'Survey');
    await survey.find('input').setValue(true);
    expect(
      wrapper.find('[data-test-id="flow-create-submit"]').attributes('disabled')
    ).toBeDefined();

    await inboxSelect.setValue(3);
    const clone = wrapper.find('[data-test-id="flow-create-clone"] select');
    expect(clone.element.value).toBe('');
    expect(
      clone.findAll('option:not([disabled])').map(option => option.text())
    ).toEqual(['Do not copy, start from scratch', 'Cadastro', 'Antigo']);
    const submit = wrapper.find('[data-test-id="flow-create-submit"]');
    expect(submit.attributes('disabled')).toBeUndefined();

    // A page without blocks is pointed out before anything is created.
    await submit.trigger('click');
    await flushPromises();
    expect(WhatsappFlowsAPI.create).not.toHaveBeenCalled();
    expect(
      wrapper.find('[data-test-id="flow-builder-issues"]').text()
    ).toContain('Page 1: Add at least one block.');

    await wrapper
      .find('[data-test-id="flow-builder-add-shortText"]')
      .trigger('click');
    await wrapper.find('[data-test-id="flow-builder-label"]').setValue('Nome');
    const saveTo = wrapper.find('[data-test-id="flow-builder-save-to"]');
    expect(saveTo.findAll('option').map(option => option.text())).toEqual([
      'Do not save',
      'Name',
      'Email',
      'Phone',
      'Cidade',
    ]);
    await saveTo.setValue('name');
    WhatsappFlowsAPI.uploadJson.mockResolvedValue({ data: created });
    await submit.trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.create).toHaveBeenCalledWith(3, {
      name: 'Pesquisa NPS',
      categories: ['SURVEY'],
      cloneFlowId: '',
    });
    const [inboxId, flowId, text] = WhatsappFlowsAPI.uploadJson.mock.calls[0];
    expect([inboxId, flowId]).toEqual([3, 10]);
    expect(JSON.parse(text).screens[0].layout.children).toEqual([
      {
        type: 'TextInput',
        name: 'nome',
        label: 'Nome',
        required: true,
        'input-type': 'text',
      },
      {
        type: 'Footer',
        label: 'Submit',
        'on-click-action': {
          name: 'complete',
          payload: { nome: '${form.nome}' },
        },
      },
    ]);
    // Where the answer goes on the contact is saved with the new field name.
    expect(WhatsappFlowsAPI.updateContactMapping).toHaveBeenCalledWith(3, 10, {
      nome: 'name',
    });
    const detail = wrapper.findComponent(WhatsappFlowDetail);
    expect(detail.props('flow')).toMatchObject({
      id: 10,
      inbox_name: 'Vendas',
      contact_mapping: { nome: 'name' },
    });
    expect(detail.props('flow')).not.toHaveProperty('mappingSaved');
  });

  it('only publishes a draft without errors from its view', async () => {
    const wrapper = await mountPage();

    await rowNamed(wrapper, 'Pesquisa').trigger('click');
    const detail = wrapper.findComponent(WhatsappFlowDetail);

    expect(
      detail.find('[data-test-id="flow-publish"]').attributes('disabled')
    ).toBeDefined();
    expect(detail.find('[data-test-id="flow-delete"]').exists()).toBe(true);
    expect(detail.find('[data-test-id="flow-deprecate"]').exists()).toBe(false);
  });

  it('checks the Flow JSON before sending and shows Meta errors by line', async () => {
    const metaError = {
      error: 'INVALID_PROPERTY_VALUE',
      message: 'Valor inválido',
      line_start: 5,
      line_end: 5,
      column_start: 9,
      column_end: 20,
      pointers: [
        {
          line_start: 5,
          column_start: 9,
          path: 'screens[0].layout.children[1].label',
        },
      ],
    };
    WhatsappFlowsAPI.uploadJson.mockResolvedValue({
      data: {
        ...DRAFT,
        has_local_pages: true,
        validation_errors: [metaError],
      },
    });
    WhatsappFlowsAPI.flowJson.mockResolvedValue({
      data: { flow_json: JSON.stringify(SIMPLE_FLOW_JSON), pending: false },
    });
    const wrapper = await mountPage();
    const menu = await openMenu(wrapper, 'Pesquisa');
    await menuButton(menu, 'Configure').trigger('click');
    await flushPromises();
    const detail = wrapper.findComponent(WhatsappFlowDetail);
    expect(WhatsappFlowsAPI.flowJson).not.toHaveBeenCalled();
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
      8,
      5,
      '{"version": "7.3", "screens": []}'
    );
    // Plain language first; Meta's own text only as a technical detail.
    const shown = wrapper.find('[data-test-id="flow-validation-error"]');
    expect(shown.text().replace(/\s+/g, ' ')).toContain(
      'Page 1 (Boas-vindas) · item 2 · label (question or button): Meta did not accept what is here. Review this point.'
    );
    const technical = shown.find(
      '[data-test-id="flow-validation-error-detail"]'
    );
    expect(technical.text()).toContain('Line 5, column 9');
    expect(technical.text()).toContain('Valor inválido');
    expect(technical.text()).toContain('screens[0].layout.children[1].label');
    // The preview draws the copy that was just saved.
    expect(WhatsappFlowsAPI.flowJson).toHaveBeenCalledWith(8, 5, {
      local: true,
    });
    expect(
      detail.find('[data-test-id="flow-phone-preview-title"]').text()
    ).toBe('Boas-vindas');
  });

  it('starts a new Flow from a ready template and asks before replacing edits', async () => {
    const wrapper = await mountPage();
    await wrapper.find('[data-test-id="flows-new"]').trigger('click');
    const pick = id =>
      wrapper.find(`[data-test-id="flow-template-${id}"]`).trigger('click');
    const name = () =>
      wrapper.find('[data-test-id="flow-create-name"]').element.value;
    const checkedCategories = () =>
      wrapper
        .findAll('[data-test-id="flow-create-category"]')
        .filter(label => label.find('input').element.checked)
        .map(label => label.text());
    const pageNames = () =>
      wrapper
        .findAll('[data-test-id="flow-builder-page-select"]')
        .map(node => node.text());

    expect(
      wrapper.find('[data-test-id="flow-template-BLANK"]').attributes()
    ).toHaveProperty('aria-pressed', 'true');
    await pick('SURVEY');
    expect(name()).toBe('Satisfaction survey');
    expect(checkedCategories()).toEqual(['Survey']);
    expect(pageNames()).toEqual(['1. Your opinion']);
    expect(wrapper.text()).toContain('How was our service?');

    // Untouched pages switch at once; name and category follow the template.
    await pick('APPOINTMENT_BOOKING');
    expect(
      wrapper.find('[data-test-id="flow-template-confirm"]').exists()
    ).toBe(false);
    expect(name()).toBe('Appointment');
    expect(checkedCategories()).toEqual(['Appointment booking']);
    expect(pageNames()).toHaveLength(2);

    // "Blank" drops the name and category that only came from the template.
    await pick('BLANK');
    expect(name()).toBe('');
    expect(checkedCategories()).toEqual([]);
    await pick('APPOINTMENT_BOOKING');
    expect(name()).toBe('Appointment');

    // After an edit, it asks first and keeps a name the person typed.
    await wrapper
      .find('[data-test-id="flow-builder-page-title"]')
      .setValue('Horários');
    await wrapper.find('[data-test-id="flow-create-name"]').setValue('Agenda');
    await pick('CONTACT_US');
    const confirm = wrapper.find('[data-test-id="flow-template-confirm"]');
    expect(confirm.text()).toContain('Switch to the "Contact us" template?');
    expect(pageNames()[0]).toBe('1. Horários');
    await confirm
      .find('[data-test-id="flow-template-replace"]')
      .trigger('click');
    expect(name()).toBe('Agenda');
    expect(checkedCategories()).toEqual(['Contact us']);
    expect(pageNames()).toHaveLength(1);
    expect(
      wrapper.find('[data-test-id="flow-template-confirm"]').exists()
    ).toBe(false);
  });

  it('edits a draft in the visual editor and saves the generated JSON', async () => {
    WhatsappFlowsAPI.getAll.mockResolvedValue({
      data: {
        payload: [FLOW, { ...DRAFT, contact_mapping: { full_name: 'name' } }],
        inboxes: [SALES, SUPPORT],
      },
    });
    WhatsappFlowsAPI.flowJson.mockResolvedValue({
      data: { flow_json: JSON.stringify(SIMPLE_FLOW_JSON) },
    });
    WhatsappFlowsAPI.uploadJson.mockResolvedValue({
      data: { ...DRAFT, validation_errors: [] },
    });
    const wrapper = await mountPage();
    const menu = await openMenu(wrapper, 'Pesquisa');
    await menuButton(menu, 'Edit flow').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.flowJson).toHaveBeenCalledWith(8, 5);
    const builder = wrapper.find('[data-test-id="flow-builder"]');
    expect(
      builder
        .findAll('[data-test-id="flow-builder-page"]')
        .map(row => row.text())
    ).toEqual(['1. Boas-vindas']);
    expect(
      wrapper.find('[data-test-id="flow-phone-preview-title"]').text()
    ).toBe('Boas-vindas');

    // Empty question: pointed out, nothing sent.
    const label = wrapper.find('[data-test-id="flow-builder-label"]');
    await label.setValue('');
    await wrapper.find('[data-test-id="flow-edit-save"]').trigger('click');
    await flushPromises();
    expect(WhatsappFlowsAPI.uploadJson).not.toHaveBeenCalled();
    expect(wrapper.find('[data-test-id="flow-builder-issue"]').text()).toBe(
      'Boas-vindas · Short text: Write the question.'
    );

    await label.setValue('Nome completo');
    // The saved contact mapping comes back on the field.
    const saveTo = wrapper.find('[data-test-id="flow-builder-save-to"]');
    expect(saveTo.element.value).toBe('name');
    await saveTo.setValue('custom_attribute:cidade');
    await wrapper.find('[data-test-id="flow-edit-save"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.updateContactMapping).toHaveBeenCalledWith(8, 5, {
      full_name: 'custom_attribute:cidade',
    });

    const [, , text] = WhatsappFlowsAPI.uploadJson.mock.calls[0];
    const input = JSON.parse(text).screens[0].layout.children[0];
    // The saved field name stays, so answers keep their key.
    expect(input).toMatchObject({ name: 'full_name', label: 'Nome completo' });
    expect(alert).toHaveBeenCalledWith('Flow saved on Meta, no errors');
    expect(wrapper.findComponent(WhatsappFlowDetail).exists()).toBe(true);
  });

  it('opens a Flow the editor cannot represent in advanced mode, with a warning', async () => {
    WhatsappFlowsAPI.flowJson.mockResolvedValue({
      data: {
        flow_json: JSON.stringify({
          ...SIMPLE_FLOW_JSON,
          data_api_version: '3.0',
        }),
      },
    });
    const wrapper = await mountPage();
    const menu = await openMenu(wrapper, 'Pesquisa');
    await menuButton(menu, 'Edit flow').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-test-id="flow-builder"]').exists()).toBe(false);
    expect(
      wrapper.find('[data-test-id="flow-edit-unsupported"]').text()
    ).toContain('endpoint');
    expect(wrapper.find('[data-test-id="flow-json-text"]').exists()).toBe(true);
  });

  it('offers the inbox Configuration when Meta refuses the token in the editor', async () => {
    const tokenError = {
      response: {
        data: {
          error: 'A conexão com a Meta expirou na caixa Suporte.',
          error_kind: 'token',
          inbox_id: 8,
        },
      },
    };
    WhatsappFlowsAPI.flowJson.mockRejectedValueOnce(tokenError);
    const wrapper = await mountPage();
    let menu = await openMenu(wrapper, 'Pesquisa');
    await menuButton(menu, 'Edit flow').trigger('click');
    await flushPromises();

    // Opening: the text from the API and the shortcut to paste a new token.
    const loadError = wrapper.find('[data-test-id="flow-edit-load-error"]');
    expect(loadError.text()).toContain(
      'A conexão com a Meta expirou na caixa Suporte.'
    );
    await loadError.find('[data-test-id="flow-token-action"]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'settings_inbox_show',
      params: { inboxId: 8, tab: 'configuration' },
    });

    // Saving: same shortcut under the editor.
    await wrapper.find('[data-test-id="flow-edit-back"]').trigger('click');
    await flushPromises();
    WhatsappFlowsAPI.flowJson.mockResolvedValue({
      data: { flow_json: JSON.stringify(SIMPLE_FLOW_JSON) },
    });
    WhatsappFlowsAPI.uploadJson.mockRejectedValue(tokenError);
    menu = await openMenu(wrapper, 'Pesquisa');
    await menuButton(menu, 'Edit flow').trigger('click');
    await flushPromises();
    await wrapper.find('[data-test-id="flow-edit-save"]').trigger('click');
    await flushPromises();
    const saveError = wrapper.find('[data-test-id="flow-edit-error"]');
    expect(saveError.text()).toContain(
      'A conexão com a Meta expirou na caixa Suporte.'
    );
    expect(saveError.find('[data-test-id="flow-token-action"]').exists()).toBe(
      true
    );
  });

  it('shows other editor errors without the inbox shortcut', async () => {
    WhatsappFlowsAPI.flowJson.mockRejectedValue({
      response: { data: { error: 'Limite de chamadas da Meta.' } },
    });
    const wrapper = await mountPage();
    const menu = await openMenu(wrapper, 'Pesquisa');
    await menuButton(menu, 'Edit flow').trigger('click');
    await flushPromises();

    const loadError = wrapper.find('[data-test-id="flow-edit-load-error"]');
    expect(loadError.text()).toBe('Limite de chamadas da Meta.');
    expect(loadError.find('[data-test-id="flow-token-action"]').exists()).toBe(
      false
    );
  });

  it('offers the inbox Configuration when Meta refuses the token on create', async () => {
    WhatsappFlowsAPI.create.mockRejectedValue({
      response: {
        data: {
          error: 'A conexão com a Meta expirou na caixa Vendas.',
          error_kind: 'token',
          inbox_id: 3,
        },
      },
    });
    const wrapper = await mountPage();
    await wrapper.find('[data-test-id="flows-new"]').trigger('click');
    await wrapper.find('[data-test-id="flow-create-inbox"] select').setValue(3);
    await wrapper
      .find('[data-test-id="flow-template-SIGN_UP"]')
      .trigger('click');
    await wrapper.find('[data-test-id="flow-create-submit"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.create).toHaveBeenCalled();
    const error = wrapper.find('[data-test-id="flow-create-error"]');
    expect(error.text()).toContain(
      'A conexão com a Meta expirou na caixa Vendas.'
    );
    await error.find('[data-test-id="flow-token-action"]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'settings_inbox_show',
      params: { inboxId: 3, tab: 'configuration' },
    });
  });

  it('shows the pages saved in Chatwoot on the phone preview, read-only', async () => {
    WhatsappFlowsAPI.getAll.mockResolvedValue({
      data: {
        payload: [{ ...DRAFT, validation_errors: [], has_local_pages: true }],
        inboxes: [SALES, SUPPORT],
      },
    });
    WhatsappFlowsAPI.flowJson.mockResolvedValue({
      data: { flow_json: JSON.stringify(SIMPLE_FLOW_JSON), pending: false },
    });
    const wrapper = await mountPage();
    await rowNamed(wrapper, 'Pesquisa').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.flowJson).toHaveBeenCalledWith(8, 5, {
      local: true,
    });
    const preview = wrapper.find('[data-test-id="flow-pages-preview"]');
    expect(preview.text()).toContain('Preview of the pages saved in Chatwoot.');
    expect(
      preview.find('[data-test-id="flow-phone-preview-title"]').text()
    ).toBe('Boas-vindas');
    expect(preview.find('input, textarea, select').exists()).toBe(false);
    expect(preview.find('[data-test-id="flow-preview-stale"]').exists()).toBe(
      false
    );
    expect(
      wrapper.find('[data-test-id="flow-publish"]').attributes('disabled')
    ).toBeUndefined();
  });

  it('warns when the pages on Meta differ from the saved copy', async () => {
    WhatsappFlowsAPI.getAll.mockResolvedValue({
      data: {
        payload: [
          {
            ...DRAFT,
            has_local_pages: true,
            screens: [{ id: 'WELCOME_SCREEN', title: 'Welcome' }],
          },
        ],
        inboxes: [SALES, SUPPORT],
      },
    });
    WhatsappFlowsAPI.flowJson.mockResolvedValue({
      data: { flow_json: JSON.stringify(SIMPLE_FLOW_JSON), pending: false },
    });
    const wrapper = await mountPage();
    await rowNamed(wrapper, 'Pesquisa').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-test-id="flow-preview-stale"]').text()).toBe(
      'The pages on Meta may differ from this preview. Open "Edit flow" to update it.'
    );
  });

  it('offers the editor when a draft has no pages saved in Chatwoot', async () => {
    const wrapper = await mountPage();
    await rowNamed(wrapper, 'Pesquisa').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.flowJson).not.toHaveBeenCalled();
    const empty = wrapper.find('[data-test-id="flow-preview-empty"]');
    expect(empty.text()).toContain(
      'Open the editor to build or review the pages.'
    );
    WhatsappFlowsAPI.flowJson.mockResolvedValue({
      data: { flow_json: JSON.stringify(SIMPLE_FLOW_JSON) },
    });
    await empty.find('[data-test-id="flow-preview-edit"]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-test-id="flow-builder"]').exists()).toBe(true);
    expect(WhatsappFlowsAPI.flowJson).toHaveBeenCalledWith(8, 5);
  });

  it('fetches the pages of a published Flow from Meta only on request', async () => {
    WhatsappFlowsAPI.flowJson.mockResolvedValue({
      data: { flow_json: JSON.stringify(SIMPLE_FLOW_JSON), pending: false },
    });
    const wrapper = await mountPage();
    await rowNamed(wrapper, 'Cadastro').trigger('click');
    await flushPromises();
    expect(WhatsappFlowsAPI.flowJson).not.toHaveBeenCalled();

    await wrapper.find('[data-test-id="flow-preview-fetch"]').trigger('click');
    await flushPromises();

    expect(WhatsappFlowsAPI.flowJson).toHaveBeenCalledWith(3, 4, {
      local: false,
    });
    expect(
      wrapper.find('[data-test-id="flow-phone-preview-title"]').text()
    ).toBe('Boas-vindas');
    expect(
      wrapper.findComponent(WhatsappFlowDetail).props('flow')
    ).toMatchObject({ id: 4, has_local_pages: true, inbox_name: 'Vendas' });
  });

  it('warns and holds the publish while the pages were not sent to Meta', async () => {
    WhatsappFlowsAPI.getAll.mockResolvedValue({
      data: {
        payload: [
          {
            ...DRAFT,
            validation_errors: [],
            has_local_pages: true,
            pages_pending: true,
          },
        ],
        inboxes: [SALES, SUPPORT],
      },
    });
    WhatsappFlowsAPI.flowJson.mockResolvedValue({
      data: { flow_json: JSON.stringify(SIMPLE_FLOW_JSON), pending: true },
    });
    const wrapper = await mountPage();
    await rowNamed(wrapper, 'Pesquisa').trigger('click');
    await flushPromises();

    const warning = wrapper.find('[data-test-id="flow-pages-pending"]');
    expect(warning.text()).toContain(
      'The pages have not been sent to Meta yet. Reconnect the inbox and click Save again.'
    );
    const publish = wrapper.find('[data-test-id="flow-publish"]');
    expect(publish.attributes('disabled')).toBeDefined();
    expect(publish.attributes('title')).toBe(
      'Send the pages to Meta before publishing.'
    );
    // Our preview shows what is saved here, not Meta's default page.
    expect(
      wrapper.find('[data-test-id="flow-phone-preview-title"]').text()
    ).toBe('Boas-vindas');

    await warning
      .find('[data-test-id="flow-pages-pending-inbox"]')
      .trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'settings_inbox_show',
      params: { inboxId: 8, tab: 'configuration' },
    });

    // The editor opens the saved pages and says they were not sent.
    await warning
      .find('[data-test-id="flow-pages-pending-edit"]')
      .trigger('click');
    await flushPromises();
    expect(
      wrapper.find('[data-test-id="flow-edit-pages-pending"]').text()
    ).toContain('The pages have not been sent to Meta yet.');
  });

  it('keeps the warning when Meta refuses the token while saving in the editor', async () => {
    WhatsappFlowsAPI.flowJson.mockResolvedValue({
      data: { flow_json: JSON.stringify(SIMPLE_FLOW_JSON) },
    });
    WhatsappFlowsAPI.uploadJson.mockRejectedValue({
      response: {
        data: {
          error: 'A conexão com a Meta expirou na caixa Suporte.',
          error_kind: 'token',
          inbox_id: 8,
          flow: {
            ...DRAFT,
            validation_errors: [],
            has_local_pages: true,
            pages_pending: true,
          },
        },
      },
    });
    const wrapper = await mountPage();
    const menu = await openMenu(wrapper, 'Pesquisa');
    await menuButton(menu, 'Edit flow').trigger('click');
    await flushPromises();
    await wrapper.find('[data-test-id="flow-edit-save"]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-test-id="flow-edit-error"]').exists()).toBe(
      true
    );

    await wrapper.find('[data-test-id="flow-edit-back"]').trigger('click');
    await rowNamed(wrapper, 'Pesquisa').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-test-id="flow-pages-pending"]').exists()).toBe(
      true
    );
    expect(
      wrapper.find('[data-test-id="flow-publish"]').attributes('disabled')
    ).toBeDefined();
  });

  it('shows the not-sent warning at once when Meta refuses the JSON of the advanced mode', async () => {
    WhatsappFlowsAPI.uploadJson.mockRejectedValue({
      response: {
        data: {
          error: 'A conexão com a Meta expirou na caixa Suporte.',
          error_kind: 'token',
          inbox_id: 8,
          flow: {
            ...DRAFT,
            validation_errors: [],
            has_local_pages: true,
            pages_pending: true,
          },
        },
      },
    });
    WhatsappFlowsAPI.flowJson.mockResolvedValue({
      data: { flow_json: JSON.stringify(SIMPLE_FLOW_JSON), pending: true },
    });
    const wrapper = await mountPage();
    await rowNamed(wrapper, 'Pesquisa').trigger('click');
    await flushPromises();
    const detail = wrapper.findComponent(WhatsappFlowDetail);
    expect(detail.find('[data-test-id="flow-pages-pending"]').exists()).toBe(
      false
    );

    await detail
      .find('[data-test-id="flow-json-text"]')
      .setValue(JSON.stringify(SIMPLE_FLOW_JSON));
    await detail.find('[data-test-id="flow-json-submit"]').trigger('click');
    await flushPromises();

    expect(detail.find('[data-test-id="flow-pages-pending"]').exists()).toBe(
      true
    );
    expect(
      detail.find('[data-test-id="flow-publish"]').attributes('disabled')
    ).toBeDefined();
    expect(
      detail.find('[data-test-id="flow-phone-preview-title"]').text()
    ).toBe('Boas-vindas');
    // Same marks on a new flow object: no new read.
    WhatsappFlowsAPI.flowJson.mockClear();
    detail.vm.$emit('saved', { ...detail.props('flow') });
    await flushPromises();
    expect(WhatsappFlowsAPI.flowJson).not.toHaveBeenCalled();
  });

  it('says the draft was created but its pages were not sent when the token fails after create', async () => {
    const created = {
      ...DRAFT,
      id: 11,
      inbox_id: 3,
      inbox_name: undefined,
      name: 'Cadastro de Clientes',
      validation_errors: [],
      screens: [{ id: 'WELCOME_SCREEN', title: 'Welcome' }],
    };
    WhatsappFlowsAPI.create.mockResolvedValue({ data: created });
    WhatsappFlowsAPI.uploadJson.mockRejectedValue({
      response: {
        data: {
          error: 'A conexão com a Meta expirou na caixa Vendas.',
          error_kind: 'token',
          inbox_id: 3,
          flow: { ...created, has_local_pages: true, pages_pending: true },
        },
      },
    });
    WhatsappFlowsAPI.flowJson.mockResolvedValue({
      data: { flow_json: JSON.stringify(SIMPLE_FLOW_JSON), pending: true },
    });
    const wrapper = await mountPage();
    await wrapper.find('[data-test-id="flows-new"]').trigger('click');
    await wrapper.find('[data-test-id="flow-create-inbox"] select').setValue(3);
    await wrapper
      .find('[data-test-id="flow-template-SIGN_UP"]')
      .trigger('click');
    await wrapper.find('[data-test-id="flow-create-submit"]').trigger('click');
    await flushPromises();

    // The alert keeps "draft created, pages not sent" and links to the inbox.
    expect(alert).toHaveBeenCalledWith(
      'The draft was created, but its pages have not been sent to Meta yet. Reconnect the inbox and click Save again.',
      expect.objectContaining({
        type: 'link',
        to: {
          name: 'settings_inbox_show',
          params: { inboxId: 3, tab: 'configuration' },
        },
      })
    );
    const detail = wrapper.findComponent(WhatsappFlowDetail);
    expect(detail.props('flow')).toMatchObject({
      id: 11,
      pages_pending: true,
      inbox_name: 'Vendas',
    });
    expect(detail.find('[data-test-id="flow-pages-pending"]').exists()).toBe(
      true
    );
    expect(
      detail.find('[data-test-id="flow-publish"]').attributes('disabled')
    ).toBeDefined();
    // No stale warning while the pages wait to be sent.
    expect(detail.find('[data-test-id="flow-preview-stale"]').exists()).toBe(
      false
    );
  });

  it('keeps the old text when saving the pages after create fails for another reason', async () => {
    const created = { ...DRAFT, id: 12, inbox_id: 3, validation_errors: [] };
    WhatsappFlowsAPI.create.mockResolvedValue({ data: created });
    WhatsappFlowsAPI.uploadJson.mockRejectedValue({
      response: { data: { error: 'O Flow JSON pode ter até 1 MB.' } },
    });
    const wrapper = await mountPage();
    await wrapper.find('[data-test-id="flows-new"]').trigger('click');
    await wrapper.find('[data-test-id="flow-create-inbox"] select').setValue(3);
    await wrapper
      .find('[data-test-id="flow-template-SIGN_UP"]')
      .trigger('click');
    await wrapper.find('[data-test-id="flow-create-submit"]').trigger('click');
    await flushPromises();

    expect(alert).toHaveBeenCalledWith(
      'The draft was created, but its pages were not saved. Open the flow and use "Edit flow" to try again.'
    );
  });

  it('keeps the JSON editor of a draft in the collapsed advanced mode', async () => {
    const wrapper = await mountPage();
    await rowNamed(wrapper, 'Pesquisa').trigger('click');

    const advanced = wrapper.find('[data-test-id="flow-advanced"]');
    expect(advanced.element.tagName).toBe('DETAILS');
    expect(advanced.attributes('open')).toBeUndefined();
    expect(advanced.find('summary').text()).toBe('Advanced mode (JSON)');
    expect(advanced.find('[data-test-id="flow-json-text"]').exists()).toBe(
      true
    );
  });
});
