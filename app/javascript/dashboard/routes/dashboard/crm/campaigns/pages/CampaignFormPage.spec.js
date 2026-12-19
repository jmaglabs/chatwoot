import { reactive } from 'vue';
import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import CrmCampaignsAPI from 'dashboard/api/crmCampaigns';
import CrmFollowupsAPI from 'dashboard/api/crmFollowups';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import { useAlert } from 'dashboard/composables';
import { ROUTES } from '../helpers/constants';
import CampaignFormPage from './CampaignFormPage.vue';

const push = vi.fn();
const dispatch = vi.fn();
const route = reactive({ params: {} });

vi.mock('vue-router', () => ({
  useRoute: () => route,
  useRouter: () => ({ push }),
}));

vi.mock('vuex', () => ({ useStore: () => ({ dispatch }) }));

vi.mock('dashboard/api/crmCampaigns', () => ({
  default: {
    show: vi.fn(),
    create: vi.fn(),
    update: vi.fn(),
    preview: vi.fn(),
  },
}));
vi.mock('dashboard/api/crmFunnels', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/crmFollowups', () => ({ default: { get: vi.fn() } }));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('dashboard/composables/store', async () => {
  const { ref } = await import('vue');
  const getters = {
    'inboxes/getInboxes': [
      { id: 3, name: 'WhatsApp Loja' },
      { id: 4, name: 'Instagram' },
    ],
    'labels/getContactLabels': [{ id: 1, title: 'vip' }],
  };
  return { useMapGetter: name => ref(getters[name] || []) };
});

vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<header><h1>{{ title }}</h1><slot name="actions" /></header>',
  },
}));

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params = {}) => ({
      name,
      params: { accountId: 1, ...params },
    }),
  }),
}));

enableAutoUnmount(afterEach);

const FUNNELS = [
  {
    id: 1,
    name: 'Vendas',
    stages: [
      { id: 11, name: 'Novo' },
      { id: 12, name: 'Proposta enviada' },
    ],
  },
  { id: 2, name: 'Pós-venda', stages: [{ id: 21, name: 'Entregue' }] },
];

const FLOWS = [
  { id: 7, name: 'Orçamento sem resposta', active: true },
  { id: 8, name: 'Reativação', active: false },
];

const mountPage = () =>
  mount(CampaignFormPage, { global: { stubs: { RouterLink: true } } });

const select = (wrapper, field) =>
  wrapper.find(`[data-field="${field}"] select`);

describe('CampaignFormPage', () => {
  beforeEach(() => {
    route.params = {};
    CrmFunnelsAPI.get.mockResolvedValue({ data: { payload: FUNNELS } });
    CrmFollowupsAPI.get.mockResolvedValue({ data: { payload: FLOWS } });
  });

  afterEach(() => vi.clearAllMocks());

  it('starts with nothing preselected and save disabled', async () => {
    const wrapper = mountPage();
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('labels/get');
    expect(select(wrapper, 'kind').element.value).toBe('');
    expect(select(wrapper, 'funnel').element.value).toBe('');
    expect(select(wrapper, 'label').element.value).toBe('');
    expect(
      wrapper.find('[data-test="save"]').attributes('disabled')
    ).toBeDefined();
    expect(
      wrapper.find('[data-test="preview"]').attributes('disabled')
    ).toBeDefined();
  });

  it('creates a message campaign with the audience as numbers', async () => {
    CrmCampaignsAPI.create.mockResolvedValue({ data: { id: 42 } });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper
      .find('input[data-field="name"]')
      .setValue('Convite para o evento');
    await select(wrapper, 'kind').setValue('message');
    await wrapper.find('[data-variable="contact.first_name"]').trigger('click');
    const content = wrapper.find('[data-field="content"] textarea');
    expect(content.element.value).toBe('{{contact.first_name}}');
    await content.setValue('Oi {{contact.first_name}}, temos novidades!');

    await select(wrapper, 'funnel').setValue('1');
    const stageBoxes = wrapper.findAll(
      '[data-field="stages"] input[type="checkbox"]'
    );
    expect(stageBoxes).toHaveLength(2);
    await stageBoxes[1].trigger('change');
    await wrapper
      .findAll('[data-field="inboxes"] input[type="checkbox"]')[0]
      .trigger('change');
    await select(wrapper, 'label').setValue('vip');

    expect(
      wrapper.find('[data-test="save"]').attributes('disabled')
    ).toBeUndefined();
    await wrapper.find('[data-test="campaign-form"]').trigger('submit');
    await flushPromises();

    expect(CrmCampaignsAPI.create).toHaveBeenCalledWith({
      name: 'Convite para o evento',
      kind: 'message',
      content: 'Oi {{contact.first_name}}, temos novidades!',
      audience: { funnel_id: 1, stage_ids: [12], inbox_ids: [3], label: 'vip' },
    });
    expect(push).toHaveBeenCalledWith({
      name: ROUTES.DETAIL,
      params: { accountId: 1, campaignId: 42 },
    });
  });

  it('asks for a flow on the flow kind and leaves it unselected', async () => {
    CrmCampaignsAPI.create.mockResolvedValue({ data: { id: 5 } });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('input[data-field="name"]').setValue('Reativar');
    await select(wrapper, 'kind').setValue('flow');
    expect(wrapper.find('[data-field="content"]').exists()).toBe(false);
    expect(select(wrapper, 'flow').element.value).toBe('');
    await select(wrapper, 'funnel').setValue('2');
    expect(
      wrapper.find('[data-test="save"]').attributes('disabled')
    ).toBeDefined();

    await select(wrapper, 'flow').setValue('7');
    await wrapper.find('[data-test="campaign-form"]').trigger('submit');
    await flushPromises();

    expect(CrmCampaignsAPI.create).toHaveBeenCalledWith({
      name: 'Reativar',
      kind: 'flow',
      followup_flow_id: 7,
      audience: { funnel_id: 2, stage_ids: [], inbox_ids: [], label: null },
    });
  });

  it('clears the stages when the funnel changes', async () => {
    const wrapper = mountPage();
    await flushPromises();

    await select(wrapper, 'funnel').setValue('1');
    await wrapper
      .findAll('[data-field="stages"] input[type="checkbox"]')[0]
      .trigger('change');
    await select(wrapper, 'funnel').setValue('2');

    const boxes = wrapper.findAll(
      '[data-field="stages"] input[type="checkbox"]'
    );
    expect(boxes).toHaveLength(1);
    expect(boxes[0].element.checked).toBe(false);
  });

  it('previews the audience without saving and drops the preview when filters change', async () => {
    CrmCampaignsAPI.preview.mockResolvedValue({
      data: {
        count: 3,
        max_recipients: 1000,
        over_limit: false,
        opted_out_count: 1,
        account_paused: false,
        sample: [
          {
            id: 9,
            title: 'Orçamento cozinha',
            stage_name: 'Novo',
            contact_name: 'Maria Teste',
            inbox_name: 'WhatsApp Loja',
          },
        ],
      },
    });
    const wrapper = mountPage();
    await flushPromises();

    await select(wrapper, 'funnel').setValue('1');
    await wrapper.find('[data-test="preview"]').trigger('click');
    await flushPromises();

    expect(CrmCampaignsAPI.preview).toHaveBeenCalledWith({
      funnel_id: 1,
      stage_ids: [],
      inbox_ids: [],
      label: null,
    });
    expect(CrmCampaignsAPI.create).not.toHaveBeenCalled();
    const result = wrapper.find('[data-test="preview-result"]');
    expect(result.exists()).toBe(true);
    expect(result.find('[data-test="preview-sample"]').text()).toContain(
      'Maria Teste'
    );
    expect(result.find('[data-test="preview-opted-out"]').exists()).toBe(true);
    expect(result.find('[data-test="preview-over-limit"]').exists()).toBe(
      false
    );

    await select(wrapper, 'label').setValue('vip');
    expect(wrapper.find('[data-test="preview-result"]').exists()).toBe(false);
  });

  it('warns when the audience is over the limit', async () => {
    CrmCampaignsAPI.preview.mockResolvedValue({
      data: {
        count: 1200,
        max_recipients: 1000,
        over_limit: true,
        opted_out_count: 0,
        account_paused: true,
        sample: [],
      },
    });
    const wrapper = mountPage();
    await flushPromises();

    await select(wrapper, 'funnel').setValue('1');
    await wrapper.find('[data-test="preview"]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-test="preview-over-limit"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-test="preview-paused"]').exists()).toBe(true);
  });

  it('loads a draft into the form and updates it', async () => {
    route.params = { campaignId: '42' };
    CrmCampaignsAPI.show.mockResolvedValue({
      data: {
        id: 42,
        name: 'Convite',
        kind: 'flow',
        editable: true,
        followup_flow: { id: 7, name: 'Orçamento sem resposta' },
        audience: { funnel_id: 1, stage_ids: [11], inbox_ids: [], label: '' },
      },
    });
    CrmCampaignsAPI.update.mockResolvedValue({ data: { id: 42 } });
    const wrapper = mountPage();
    await flushPromises();

    expect(CrmCampaignsAPI.show).toHaveBeenCalledWith('42');
    expect(select(wrapper, 'kind').element.value).toBe('flow');
    expect(select(wrapper, 'flow').element.value).toBe('7');
    expect(select(wrapper, 'funnel').element.value).toBe('1');

    await wrapper.find('[data-test="campaign-form"]').trigger('submit');
    await flushPromises();

    expect(CrmCampaignsAPI.update).toHaveBeenCalledWith('42', {
      name: 'Convite',
      kind: 'flow',
      followup_flow_id: 7,
      audience: { funnel_id: 1, stage_ids: [11], inbox_ids: [], label: null },
    });
  });

  it('refuses to edit a campaign that is no longer a draft', async () => {
    route.params = { campaignId: '42' };
    CrmCampaignsAPI.show.mockResolvedValue({
      data: { id: 42, name: 'Convite', kind: 'message', editable: false },
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[data-test="not-editable"]').exists()).toBe(true);
    expect(wrapper.find('[data-test="campaign-form"]').exists()).toBe(false);
  });

  it('shows the API error when saving fails', async () => {
    CrmCampaignsAPI.create.mockRejectedValue({
      response: { data: { message: 'Nome já usado' } },
    });
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.find('input[data-field="name"]').setValue('Convite');
    await select(wrapper, 'kind').setValue('message');
    await wrapper.find('[data-field="content"] textarea').setValue('Oi');
    await select(wrapper, 'funnel').setValue('1');
    await wrapper.find('[data-test="campaign-form"]').trigger('submit');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('Nome já usado');
    expect(push).not.toHaveBeenCalled();
  });
});
