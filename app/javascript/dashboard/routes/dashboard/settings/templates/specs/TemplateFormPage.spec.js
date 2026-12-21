import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { useRoute } from 'vue-router';
import InboxesAPI from 'dashboard/api/inboxes';
import WhatsappTemplatesAPI from 'dashboard/api/whatsappTemplates';
import TemplateForm from '../TemplateForm.vue';

const push = vi.fn();
vi.mock('vue-router', () => ({
  useRoute: vi.fn(),
  useRouter: () => ({ push }),
}));
vi.mock('dashboard/components/widgets/BackButton.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key, locale: { value: 'pt_BR' } }),
}));
const inboxes = ref([]);
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: vi.fn().mockResolvedValue(true) }),
  useMapGetter: () => inboxes,
}));
const alert = vi.fn();
vi.mock('dashboard/composables', () => ({ useAlert: text => alert(text) }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/inboxes', () => ({
  default: { getMessageTemplates: vi.fn() },
}));
vi.mock('dashboard/api/whatsappTemplates', () => ({
  default: { createTemplate: vi.fn(), updateTemplate: vi.fn() },
}));

const FORM = 'WHATSAPP_TEMPLATE_MGMT.FORM';
const cloud = (id, name = `Caixa ${id}`) => ({
  id,
  name,
  channel_type: 'Channel::Whatsapp',
  provider: 'whatsapp_cloud',
});
const template = {
  id: '901',
  name: 'pedido',
  language: 'pt_BR',
  category: 'UTILITY',
  status: 'REJECTED',
  components: [{ type: 'BODY', text: 'Pedido confirmado.' }],
};

const load = async ({ params = {}, query = {} } = {}) => {
  useRoute.mockReturnValue({ params, query });
  const wrapper = mount(TemplateForm, {
    global: {
      stubs: { 'woot-loading-state': true },
      mocks: { $t: key => key },
    },
  });
  await flushPromises();
  return wrapper;
};
const byTest = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);
const submit = async wrapper => {
  await byTest(wrapper, 'template-form').trigger('submit');
  await flushPromises();
};

describe('TemplateForm', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    inboxes.value = [
      cloud(1),
      { id: 9, name: 'Site', channel_type: 'Channel::WebWidget' },
      { ...cloud(8), provider: 'default' },
    ];
    window.HTMLElement.prototype.scrollIntoView = vi.fn();
    WhatsappTemplatesAPI.createTemplate.mockResolvedValue({ data: {} });
    WhatsappTemplatesAPI.updateTemplate.mockResolvedValue({ data: {} });
    InboxesAPI.getMessageTemplates.mockResolvedValue({
      data: { payload: [template] },
    });
  });

  it('creates a template in the only Cloud inbox and goes back to the list', async () => {
    const wrapper = await load();
    expect(wrapper.findAll('#template-inbox option')).toHaveLength(2);

    await wrapper.find('#template-name').setValue('Atualização do Pedido');
    await wrapper.find('#template-body').setValue('Olá {{1}}, tudo certo.');
    await byTest(wrapper, 'template-body-samples')
      .find('input')
      .setValue('Ana');
    expect(byTest(wrapper, 'template-bubble-body').text()).toBe(
      'Olá Ana, tudo certo.'
    );
    await submit(wrapper);

    expect(WhatsappTemplatesAPI.createTemplate).toHaveBeenCalledTimes(1);
    const [inboxId, payload, sample] =
      WhatsappTemplatesAPI.createTemplate.mock.calls[0];
    expect([inboxId, sample]).toEqual(['1', null]);
    expect(payload).toMatchObject({
      name: 'atualizacao_do_pedido',
      language: 'pt_BR',
      category: 'UTILITY',
      header: { format: 'NONE' },
      body: { text: 'Olá {{1}}, tudo certo.', examples: ['Ana'] },
      call_permission: false,
    });
    expect(push).toHaveBeenCalledWith(
      expect.objectContaining({ name: 'settings_templates' })
    );
    expect(alert).toHaveBeenCalledWith(`${FORM}.SUCCESS`);
  });

  it('shows what is missing and sends nothing', async () => {
    inboxes.value = [cloud(1), cloud(2)];
    const wrapper = await load();
    await submit(wrapper);

    expect(WhatsappTemplatesAPI.createTemplate).not.toHaveBeenCalled();
    expect(byTest(wrapper, 'template-submit-error').text()).toBe(
      `${FORM}.FIX_ERRORS`
    );
    ['INBOX_REQUIRED', 'NAME_REQUIRED', 'REQUIRED'].forEach(key =>
      expect(wrapper.text()).toContain(`${FORM}.ERRORS.${key}`)
    );
  });

  it('opens with the call permission already filled in', async () => {
    inboxes.value = [cloud(1), cloud(2)];
    const wrapper = await load({
      query: { inbox_id: '2', call_permission: '1' },
    });
    expect(wrapper.find('#template-inbox').element.value).toBe('2');
    expect(byTest(wrapper, 'template-call-permission').exists()).toBe(true);
    expect(byTest(wrapper, 'template-bubble-call-permission').exists()).toBe(
      true
    );

    await wrapper.find('#template-name').setValue('permissao');
    await submit(wrapper);
    expect(WhatsappTemplatesAPI.createTemplate).toHaveBeenCalledWith(
      '2',
      expect.objectContaining({ call_permission: true, buttons: [] }),
      null
    );
  });

  it('adds buttons and turns off the call permission while they exist', async () => {
    const wrapper = await load();
    const callPermission = () =>
      byTest(wrapper, 'template-add-call-permission').element.disabled;
    expect(callPermission()).toBe(false);

    await byTest(wrapper, 'template-add-PHONE_NUMBER').trigger('click');
    expect(wrapper.findAll('[data-test-id="template-button"]')).toHaveLength(1);
    expect(callPermission()).toBe(true);
    expect(byTest(wrapper, 'template-add-PHONE_NUMBER').element.disabled).toBe(
      true
    );

    await byTest(wrapper, 'template-button-remove').trigger('click');
    expect(callPermission()).toBe(false);
  });

  it('sends the sample file of a media header', async () => {
    URL.createObjectURL = vi.fn(() => 'blob:sample');
    URL.revokeObjectURL = vi.fn();
    const wrapper = await load();
    await wrapper.find('#template-name').setValue('promo');
    await wrapper.find('#template-body').setValue('Oferta da semana.');
    await byTest(wrapper, 'template-header-IMAGE').trigger('click');

    const choose = async file => {
      const input = byTest(wrapper, 'template-sample');
      Object.defineProperty(input.element, 'files', {
        value: [file],
        configurable: true,
      });
      await input.trigger('change');
    };
    await choose(new File(['x'], 'a.gif', { type: 'image/gif' }));
    expect(wrapper.text()).toContain(`${FORM}.ERRORS.SAMPLE_TYPE_IMAGE`);

    const image = new File(['x'], 'a.png', { type: 'image/png' });
    await choose(image);
    await submit(wrapper);
    expect(WhatsappTemplatesAPI.createTemplate.mock.calls[0][2]).toEqual(image);
  });

  it('edits a template without changing name, language and inbox', async () => {
    const wrapper = await load({ params: { inboxId: '1', templateId: '901' } });
    ['name', 'language', 'inbox'].forEach(field =>
      expect(wrapper.find(`#template-${field}`).element.disabled).toBe(true)
    );
    expect(byTest(wrapper, 'template-edit-notice').exists()).toBe(true);

    await wrapper.find('#template-body').setValue('Pedido enviado.');
    await submit(wrapper);
    expect(WhatsappTemplatesAPI.updateTemplate).toHaveBeenCalledWith(
      '1',
      '901',
      expect.objectContaining({
        name: 'pedido',
        body: { text: 'Pedido enviado.', examples: [] },
      }),
      null
    );
  });

  it('keeps the category of an approved template', async () => {
    InboxesAPI.getMessageTemplates.mockResolvedValue({
      data: { payload: [{ ...template, status: 'APPROVED' }] },
    });
    const wrapper = await load({ params: { inboxId: '1', templateId: '901' } });
    expect(
      wrapper
        .findAll('input[name="template-category"]')
        .map(input => [input.element.value, input.element.disabled])
    ).toEqual([
      ['MARKETING', true],
      ['UTILITY', false],
      ['AUTHENTICATION', true],
    ]);
  });

  it('duplicates as a new template', async () => {
    const wrapper = await load({ query: { inbox_id: '1', copy: '901' } });
    expect(wrapper.find('#template-name').element.value).toBe('pedido_copia');
    await submit(wrapper);
    expect(WhatsappTemplatesAPI.updateTemplate).not.toHaveBeenCalled();
    expect(WhatsappTemplatesAPI.createTemplate).toHaveBeenCalledTimes(1);
  });

  it.each([
    ['is pending', { status: 'PENDING' }, 'ACTIONS.EDIT_LOCKED'],
    [
      'has a carousel',
      { components: [{ type: 'CAROUSEL' }] },
      'ACTIONS.UNSUPPORTED',
    ],
    ['is gone', { id: '1' }, 'FORM.NOT_FOUND'],
  ])('does not edit a template that %s', async (_, changes, key) => {
    InboxesAPI.getMessageTemplates.mockResolvedValue({
      data: { payload: [{ ...template, ...changes }] },
    });
    const wrapper = await load({ params: { inboxId: '1', templateId: '901' } });
    expect(byTest(wrapper, 'template-form').exists()).toBe(false);
    expect(byTest(wrapper, 'template-form-blocked').text()).toBe(
      `WHATSAPP_TEMPLATE_MGMT.${key}`
    );
  });

  it('explains when there is no Cloud inbox', async () => {
    inboxes.value = [];
    const wrapper = await load();
    expect(byTest(wrapper, 'template-form-blocked').text()).toBe(
      `${FORM}.NO_INBOX`
    );
  });

  it('shows the answer of Meta in the form and keeps what was typed', async () => {
    WhatsappTemplatesAPI.createTemplate.mockRejectedValue({
      response: {
        data: {
          error: 'Já existe um modelo com este nome',
          errors: [{ field: 'name', message: 'Escolha outro nome' }],
        },
      },
    });
    const wrapper = await load();
    await wrapper.find('#template-name').setValue('pedido');
    await wrapper.find('#template-body').setValue('Pedido confirmado.');
    await submit(wrapper);

    expect(byTest(wrapper, 'template-submit-error').text()).toBe(
      'Já existe um modelo com este nome'
    );
    expect(wrapper.text()).toContain('Escolha outro nome');
    expect(wrapper.find('#template-body').element.value).toBe(
      'Pedido confirmado.'
    );
    expect(push).not.toHaveBeenCalled();
  });
});
