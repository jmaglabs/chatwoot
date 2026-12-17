import { flushPromises, mount } from '@vue/test-utils';
import CrmLeadSourcesAPI from 'dashboard/api/crmLeadSources';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import LeadSourceIntegration from './LeadSourceIntegration.vue';

vi.mock('dashboard/api/crmLeadSources', () => ({
  default: { sendTest: vi.fn(), regenerateToken: vi.fn() },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: vi.fn() }));

const DialogStub = {
  name: 'Dialog',
  emits: ['confirm'],
  methods: { open: vi.fn(), close: vi.fn() },
  template: '<div data-dialog><slot /></div>',
};

const URL =
  'https://app.example.com/crm/leads/abcdefghijklmnopqrstuvwxyz123456';

const mountSection = (source = {}) =>
  mount(LeadSourceIntegration, {
    props: { source: { id: 5, active: true, public_url: URL, ...source } },
    global: { stubs: { Dialog: DialogStub } },
  });

const buttonWith = (wrapper, label) =>
  wrapper.findAll('button').find(button => button.text() === label);

describe('LeadSourceIntegration', () => {
  afterEach(() => vi.clearAllMocks());

  it('shows the address with a curl and an HTML form example', () => {
    const wrapper = mountSection();

    expect(wrapper.find('#crm-lead-source-url').element.value).toBe(URL);
    const examples = wrapper.findAll('pre').map(pre => pre.text());
    expect(examples[0]).toContain(`<form action="${URL}" method="post">`);
    expect(examples[1]).toContain(`curl -X POST '${URL}'`);
  });

  it('builds the examples and the hint from the fields of the source', () => {
    const wrapper = mountSection({
      require_contact_identity: true,
      form_fields: [
        { key: 'notes', kind: 'standard', enabled: false },
        {
          key: 'empresa',
          kind: 'custom',
          label: 'Empresa',
          type: 'text',
          enabled: true,
          required: true,
          form_key: 'company',
        },
      ],
    });
    const [html, curl] = wrapper.findAll('pre').map(pre => pre.text());

    expect(html).toContain('name="company"');
    expect(html).not.toContain('name="mensagem"');
    expect(curl).toContain(
      '"company":"CRM_LEAD_SOURCES.INTEGRATION.SAMPLE_TEXT"'
    );
    expect(curl).not.toContain('mensagem');
    expect(wrapper.text()).toContain(
      'CRM_LEAD_SOURCES.INTEGRATION.FIELDS_HINT'
    );
    expect(wrapper.text()).toContain(
      'CRM_LEAD_SOURCES.INTEGRATION.ERRORS_HINT'
    );
  });

  it('copies the address', async () => {
    copyTextToClipboard.mockResolvedValue();
    const wrapper = mountSection();

    await wrapper.find('[data-action="copy-url"]').trigger('click');
    await flushPromises();

    expect(copyTextToClipboard).toHaveBeenCalledWith(URL);
    expect(useAlert).toHaveBeenCalledWith(
      'CRM_LEAD_SOURCES.INTEGRATION.COPIED'
    );
  });

  it('warns when the source is off', () => {
    expect(mountSection({ active: false }).text()).toContain(
      'CRM_LEAD_SOURCES.INTEGRATION.INACTIVE'
    );
  });

  it('sends a test lead', async () => {
    CrmLeadSourcesAPI.sendTest.mockResolvedValue({ data: { status: 'test' } });
    const wrapper = mountSection();

    await buttonWith(wrapper, 'CRM_LEAD_SOURCES.INTEGRATION.SEND_TEST').trigger(
      'click'
    );
    await flushPromises();

    expect(CrmLeadSourcesAPI.sendTest).toHaveBeenCalledWith(5);
    expect(wrapper.emitted('tested')).toHaveLength(1);
    expect(useAlert).toHaveBeenCalledWith(
      'CRM_LEAD_SOURCES.INTEGRATION.TEST_SENT_NO_CARD'
    );
  });

  it('says when the test lead became a card', async () => {
    CrmLeadSourcesAPI.sendTest.mockResolvedValue({
      data: { status: 'test', task: { id: 1, title: 'Lead', funnel_id: 2 } },
    });
    const wrapper = mountSection();

    await buttonWith(wrapper, 'CRM_LEAD_SOURCES.INTEGRATION.SEND_TEST').trigger(
      'click'
    );
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      'CRM_LEAD_SOURCES.INTEGRATION.TEST_SENT'
    );
  });

  it('only makes a new address after confirmation', async () => {
    CrmLeadSourcesAPI.regenerateToken.mockResolvedValue({
      data: { id: 5, public_url: `${URL}x` },
    });
    const wrapper = mountSection();

    await buttonWith(
      wrapper,
      'CRM_LEAD_SOURCES.INTEGRATION.REGENERATE'
    ).trigger('click');

    expect(CrmLeadSourcesAPI.regenerateToken).not.toHaveBeenCalled();

    wrapper.findComponent(DialogStub).vm.$emit('confirm');
    await flushPromises();

    expect(CrmLeadSourcesAPI.regenerateToken).toHaveBeenCalledWith(5);
    expect(wrapper.emitted('updated')[0][0]).toEqual({
      id: 5,
      public_url: `${URL}x`,
    });
  });
});
