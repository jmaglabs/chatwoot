import { mount } from '@vue/test-utils';
import LeadSourceForm from './LeadSourceForm.vue';

const STANDARD = ['name', 'email', 'phone', 'title', 'value', 'notes'].map(
  key => ({
    key,
    kind: 'standard',
    enabled: true,
    required: false,
    form_key: '',
  })
);

const fieldRow = (wrapper, key) => wrapper.find(`[data-field-key="${key}"]`);

const LABELS = [
  { id: 1, title: 'site' },
  { id: 2, title: 'campanha' },
];

const mountForm = (props = {}) =>
  mount(LeadSourceForm, {
    props: {
      labels: LABELS,
      ...props,
    },
  });

describe('LeadSourceForm', () => {
  it('has no funnel, stage, inbox or person: they live in the lead rules', () => {
    const wrapper = mountForm();

    ['funnel', 'stage', 'inbox', 'assignee'].forEach(field => {
      expect(wrapper.find(`[data-field="${field}"]`).exists()).toBe(false);
    });
  });

  it('asks only for a name before saving', async () => {
    const wrapper = mountForm();

    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')).toBeUndefined();
    expect(wrapper.text()).toContain('CRM_LEAD_SOURCES.FORM.NAME_REQUIRED');
  });

  it('sends what the user filled in', async () => {
    const wrapper = mountForm();

    await wrapper.find('#crm-lead-source-name').setValue('  Site  ');
    await wrapper.find('input[value="site"]').setValue(true);
    await fieldRow(wrapper, 'email')
      .find('[data-input="form-name"]')
      .setValue(' contato.email ');
    await fieldRow(wrapper, 'title')
      .find('[data-input="required"]')
      .setValue(true);
    await fieldRow(wrapper, 'notes')
      .find('[data-input="enabled"]')
      .trigger('click');
    await wrapper.find('form').trigger('submit');

    const expected = STANDARD.map(item => ({ ...item }));
    expected[1].form_key = 'contato.email';
    expected[3].required = true;
    expected[5].enabled = false;
    expect(wrapper.emitted('submit')[0][0]).toEqual({
      name: 'Site',
      labels: ['site'],
      active: true,
      form_fields: expected,
      require_contact_identity: true,
    });
  });

  it('shows a saved source and keeps labels deleted since', async () => {
    const wrapper = mountForm({
      source: {
        id: 5,
        name: 'Landing page',
        labels: ['antiga'],
        active: false,
        field_mapping: {},
        require_contact_identity: true,
      },
    });

    expect(wrapper.text()).toContain('antiga');

    await wrapper.find('input[value="antiga"]').setValue(false);
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')[0][0]).toEqual({
      name: 'Landing page',
      labels: [],
      active: false,
      form_fields: STANDARD,
      require_contact_identity: true,
    });
  });

  it('explains the switch in its current state', async () => {
    const wrapper = mountForm();
    const hint = () => wrapper.find('#crm-lead-source-active-hint').text();

    expect(hint()).toBe('CRM_LEAD_SOURCES.FORM.ACTIVE_HINT_ON');

    await wrapper
      .find('[aria-labelledby="crm-lead-source-active"]')
      .trigger('click');

    expect(hint()).toBe('CRM_LEAD_SOURCES.FORM.ACTIVE_HINT_OFF');
  });

  it('keeps name, e-mail and phone always on', () => {
    const wrapper = mountForm();

    ['name', 'email', 'phone'].forEach(key => {
      expect(
        fieldRow(wrapper, key).find('[data-input="enabled"]').attributes()
      ).toHaveProperty('disabled');
    });
    expect(
      fieldRow(wrapper, 'name').find('[data-input="required"]').element.checked
    ).toBe(true);
    expect(wrapper.find('[data-minimum]').exists()).toBe(true);
  });

  it('adds a custom field with a key made from its name', async () => {
    const wrapper = mountForm();

    await wrapper.find('#crm-lead-source-name').setValue('Site');
    await wrapper.find('[data-action="add-field"]').trigger('click');
    await wrapper.find('[data-draft="label"]').setValue('Plano desejado');
    expect(wrapper.find('[data-draft="key"]').element.value).toBe(
      'plano_desejado'
    );
    await wrapper.find('[data-draft="type"] select').setValue('list');
    await wrapper.find('[data-draft="options"]').setValue('Básico\nCompleto\n');
    await wrapper.find('[data-draft="required"]').setValue(true);
    await wrapper.find('[data-action="confirm-add"]').trigger('click');
    await wrapper.find('form').trigger('submit');

    const sent = wrapper.emitted('submit')[0][0].form_fields;
    expect(sent[6]).toEqual({
      key: 'plano_desejado',
      kind: 'custom',
      label: 'Plano desejado',
      type: 'list',
      options: ['Básico', 'Completo'],
      enabled: true,
      required: true,
      form_key: '',
    });
  });

  it('does not add a custom field without a name or with a taken key', async () => {
    const wrapper = mountForm();

    await wrapper.find('[data-action="add-field"]').trigger('click');
    await wrapper.find('[data-action="confirm-add"]').trigger('click');
    expect(wrapper.find('[data-add-form] [role="alert"]').text()).toBe(
      'CRM_LEAD_SOURCES.FORM.FIELDS.ERRORS.LABEL_REQUIRED'
    );

    await wrapper.find('[data-draft="label"]').setValue('Cidade');
    await wrapper.find('[data-draft="key"]').setValue('city');
    await wrapper.find('[data-action="confirm-add"]').trigger('click');
    expect(wrapper.find('[data-add-form] [role="alert"]').text()).toBe(
      'CRM_LEAD_SOURCES.FORM.FIELDS.ERRORS.KEY_TAKEN'
    );
    expect(fieldRow(wrapper, 'city').exists()).toBe(false);
  });

  it('removes a custom field', async () => {
    const wrapper = mountForm({
      source: {
        id: 5,
        name: 'Site',
        labels: [],
        active: true,
        require_contact_identity: true,
        form_fields: [
          ...STANDARD,
          {
            key: 'empresa',
            kind: 'custom',
            label: 'Empresa',
            type: 'text',
            options: [],
            enabled: true,
            required: false,
            form_key: '',
          },
        ],
      },
    });

    await fieldRow(wrapper, 'empresa')
      .find('[data-action="remove-field"]')
      .trigger('click');
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')[0][0].form_fields).toEqual(STANDARD);
  });

  it('blocks two fields with the same form name', async () => {
    const wrapper = mountForm();

    await wrapper.find('#crm-lead-source-name').setValue('Site');
    await fieldRow(wrapper, 'title')
      .find('[data-input="form-name"]')
      .setValue('email');
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')).toBeUndefined();
    expect(fieldRow(wrapper, 'title').text()).toContain(
      'CRM_LEAD_SOURCES.FORM.FIELDS.ERRORS.FORM_NAME_TAKEN'
    );
  });

  it('lets an old source turn on the contact rule', async () => {
    const wrapper = mountForm({
      source: {
        id: 7,
        name: 'Antiga',
        labels: [],
        active: true,
        require_contact_identity: false,
        field_mapping: { phone: 'whatsapp' },
      },
    });

    expect(wrapper.find('[data-minimum]').exists()).toBe(false);
    expect(
      fieldRow(wrapper, 'name').find('[data-input="required"]').element.checked
    ).toBe(false);

    await wrapper.find('[data-require-contact]').setValue(true);
    await wrapper.find('form').trigger('submit');

    const sent = wrapper.emitted('submit')[0][0];
    expect(sent.require_contact_identity).toBe(true);
    expect(sent.form_fields[2].form_key).toBe('whatsapp');
  });

  it('shows the error of the server', () => {
    const wrapper = mountForm({ error: 'Esse nome já está em uso' });

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'Esse nome já está em uso'
    );
  });
});
