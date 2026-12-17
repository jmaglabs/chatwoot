import { mount } from '@vue/test-utils';
import LeadSourceForm from './LeadSourceForm.vue';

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

    expect(wrapper.find('select').exists()).toBe(false);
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
    await wrapper
      .find('[aria-controls="crm-lead-source-mapping"]')
      .trigger('click');
    await wrapper
      .find('#crm-lead-source-mapping-email')
      .setValue(' contato.email ');
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')[0][0]).toEqual({
      name: 'Site',
      labels: ['site'],
      active: true,
      field_mapping: { email: 'contato.email' },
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
      },
    });

    expect(wrapper.text()).toContain('antiga');

    await wrapper.find('input[value="antiga"]').setValue(false);
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')[0][0]).toEqual({
      name: 'Landing page',
      labels: [],
      active: false,
      field_mapping: {},
    });
  });

  it('shows the error of the server', () => {
    const wrapper = mountForm({ error: 'Esse nome já está em uso' });

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'Esse nome já está em uso'
    );
  });
});
