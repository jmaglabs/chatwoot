import { mount } from '@vue/test-utils';
import LeadSourceForm from './LeadSourceForm.vue';

const FUNNELS = [
  {
    id: 3,
    name: 'Vendas',
    member_ids: [8],
    stages: [
      { id: 31, name: 'Novo lead', kind: 'open' },
      { id: 32, name: 'Proposta', kind: 'open' },
      { id: 33, name: 'Ganho', kind: 'won' },
    ],
  },
  {
    id: 4,
    name: 'Suporte',
    member_ids: [],
    stages: [{ id: 41, name: 'Aberto', kind: 'open' }],
  },
];

const INBOXES = [
  { id: 1, name: 'Site', channel_type: 'Channel::Api' },
  { id: 2, name: 'Telegram', channel_type: 'Channel::Telegram' },
];

const AGENTS = [
  { id: 7, name: 'Ana', role: 'administrator' },
  { id: 8, name: 'Bruno', role: 'agent' },
  { id: 9, name: 'Carla', role: 'agent' },
];

const LABELS = [
  { id: 1, title: 'site' },
  { id: 2, title: 'campanha' },
];

const mountForm = (props = {}) =>
  mount(LeadSourceForm, {
    props: {
      funnels: FUNNELS,
      inboxes: INBOXES,
      agents: AGENTS,
      labels: LABELS,
      ...props,
    },
  });

const select = (wrapper, field) =>
  wrapper.find(`[data-field="${field}"] select`);

const optionLabels = selectWrapper =>
  selectWrapper.findAll('option:not([disabled])').map(option => option.text());

describe('LeadSourceForm', () => {
  it('starts a new source with no funnel, stage, inbox or person chosen', () => {
    const wrapper = mountForm();

    ['funnel', 'stage', 'inbox', 'assignee'].forEach(field => {
      expect(select(wrapper, field).element.value).toBe('');
    });
    expect(select(wrapper, 'stage').attributes('disabled')).toBeDefined();
  });

  it('asks for a name, funnel and stage before saving', async () => {
    const wrapper = mountForm();

    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')).toBeUndefined();
    expect(wrapper.text()).toContain('CRM_LEAD_SOURCES.FORM.NAME_REQUIRED');
    expect(wrapper.text()).toContain('CRM_LEAD_SOURCES.FORM.FUNNEL_REQUIRED');
  });

  it('offers the open stages of the chosen funnel, with none chosen', async () => {
    const wrapper = mountForm();

    await select(wrapper, 'funnel').setValue(3);

    expect(select(wrapper, 'stage').element.value).toBe('');
    expect(optionLabels(select(wrapper, 'stage'))).toEqual([
      'Novo lead',
      'Proposta',
    ]);
  });

  it('only offers inboxes that can open a conversation and allowed people', async () => {
    const wrapper = mountForm();

    await select(wrapper, 'funnel').setValue(3);

    expect(optionLabels(select(wrapper, 'inbox'))).toEqual([
      'CRM_LEAD_SOURCES.FORM.NO_INBOX',
      'Site',
    ]);
    expect(optionLabels(select(wrapper, 'assignee'))).toEqual([
      'CRM_LEAD_SOURCES.FORM.NO_ASSIGNEE',
      'Ana',
      'Bruno',
    ]);
  });

  it('clears the stage when the funnel changes', async () => {
    const wrapper = mountForm();

    await select(wrapper, 'funnel').setValue(3);
    await select(wrapper, 'stage').setValue(32);
    await select(wrapper, 'funnel').setValue(4);

    expect(select(wrapper, 'stage').element.value).toBe('');
  });

  it('sends what the user filled in', async () => {
    const wrapper = mountForm();

    await wrapper.find('#crm-lead-source-name').setValue('  Site  ');
    await select(wrapper, 'funnel').setValue(3);
    await select(wrapper, 'stage').setValue(32);
    await select(wrapper, 'inbox').setValue(1);
    await select(wrapper, 'assignee').setValue(8);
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
      funnel_id: 3,
      stage_id: 32,
      inbox_id: 1,
      default_assignee_id: 8,
      labels: ['site'],
      active: true,
      field_mapping: { email: 'contato.email' },
    });
  });

  it('shows a saved source and sends "none" as empty values', async () => {
    const wrapper = mountForm({
      source: {
        id: 5,
        name: 'Landing page',
        funnel_id: 4,
        stage_id: 41,
        inbox_id: null,
        default_assignee_id: null,
        labels: ['antiga'],
        active: false,
        field_mapping: {},
      },
    });

    expect(select(wrapper, 'funnel').element.value).toBe('4');
    expect(select(wrapper, 'stage').element.value).toBe('41');
    expect(wrapper.text()).toContain('antiga');

    await wrapper.find('input[value="antiga"]').setValue(false);
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')[0][0]).toMatchObject({
      name: 'Landing page',
      inbox_id: null,
      default_assignee_id: null,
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
