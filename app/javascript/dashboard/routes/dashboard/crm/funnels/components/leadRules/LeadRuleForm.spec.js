import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import LeadRuleForm from './LeadRuleForm.vue';

withFullI18n();

const FUNNELS = [
  {
    id: 3,
    name: 'Vendas',
    stages: [
      { id: 31, name: 'Novo lead', kind: 'open' },
      { id: 32, name: 'Proposta', kind: 'open' },
      { id: 33, name: 'Ganho', kind: 'won' },
    ],
  },
  {
    id: 4,
    name: 'Suporte',
    stages: [{ id: 41, name: 'Aberto', kind: 'open' }],
  },
];

const mountForm = (props = {}) =>
  mount(LeadRuleForm, {
    props: {
      funnels: FUNNELS,
      inboxes: [
        { id: 1, name: 'WhatsApp', channel_type: 'Channel::Whatsapp' },
        { id: 7, name: 'Telegram', channel_type: 'Channel::Telegram' },
      ],
      agents: [
        { id: 11, name: 'Ana', available_name: 'Ana', role: 'agent' },
        { id: 12, name: 'Bruno', available_name: 'Bruno', role: 'agent' },
      ],
      labels: [{ id: 2, title: 'campanha' }],
      leadSources: [{ id: 6, name: 'Site' }],
      whatsappFlows: [{ id: 8, name: 'Cadastro', inbox_name: 'Oficial' }],
      ...props,
    },
  });

const select = (wrapper, field) =>
  wrapper.find(`[data-field="${field}"] select`);

const optionLabels = selectWrapper =>
  selectWrapper.findAll('option:not([disabled])').map(option => option.text());

describe('LeadRuleForm', () => {
  it('creates the WhatsApp ad rule, on and without a card by default', async () => {
    const wrapper = mountForm();

    await wrapper.find('#crm-lead-rule-name').setValue('  Anúncio  ');
    await select(wrapper, 'condition').setValue('whatsapp_ad');
    expect(select(wrapper, 'target').exists()).toBe(false);
    expect(wrapper.get('[data-testid="lead-rule-hint"]').text()).toContain(
      'Facebook or Instagram ad'
    );
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')[0][0]).toEqual({
      name: 'Anúncio',
      active: true,
      condition_type: 'whatsapp_ad',
      inbox_id: null,
      label_id: null,
      lead_source_id: null,
      any_lead_source: false,
      whatsapp_flow_id: null,
      keyword: '',
      funnel_id: null,
      stage_id: null,
      target_inbox_id: null,
      assignee_id: null,
    });
  });

  it('explains the switch in its current state', async () => {
    const wrapper = mountForm();
    const hint = () => wrapper.find('#crm-lead-rule-active-hint').text();

    expect(hint()).toBe('When on, it applies to new contacts that match it.');

    await wrapper
      .find('[aria-labelledby="crm-lead-rule-active"]')
      .trigger('click');

    expect(hint()).toBe(
      'When off, it marks nobody. Current leads stay as they are.'
    );
  });

  it('asks for a name and a condition before saving', async () => {
    const wrapper = mountForm();

    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')).toBeUndefined();
    expect(wrapper.text()).toContain('Give the rule a name.');
    expect(wrapper.text()).toContain('Choose the condition.');
  });

  it.each([
    ['inbox', 'inbox_id', 1],
    ['label', 'label_id', 2],
    ['lead_source', 'lead_source_id', 6],
    ['whatsapp_flow', 'whatsapp_flow_id', 8],
  ])('asks for the target of the %s condition', async (type, field, id) => {
    const wrapper = mountForm();
    await wrapper.find('#crm-lead-rule-name').setValue('Regra');
    await select(wrapper, 'condition').setValue(type);
    await wrapper.find('form').trigger('submit');
    expect(wrapper.emitted('submit')).toBeUndefined();
    expect(wrapper.text()).toContain('Choose an option.');

    await select(wrapper, 'target').setValue(id);
    await wrapper.find('form').trigger('submit');
    expect(wrapper.emitted('submit')[0][0]).toMatchObject({
      condition_type: type,
      [field]: id,
    });
  });

  it('lists the WhatsApp Flows with their inbox', async () => {
    const wrapper = mountForm();
    await select(wrapper, 'condition').setValue('whatsapp_flow');

    expect(optionLabels(select(wrapper, 'target'))).toEqual([
      'Cadastro (Oficial)',
    ]);
    expect(wrapper.get('[data-testid="lead-rule-hint"]').text()).toContain(
      'submits the chosen Flow'
    );
  });

  it('asks for the text of the first message', async () => {
    const wrapper = mountForm();
    await wrapper.find('#crm-lead-rule-name').setValue('Orçamento');
    await select(wrapper, 'condition').setValue('first_message');
    await wrapper.find('form').trigger('submit');
    expect(wrapper.text()).toContain('Write the text.');

    await wrapper.find('#crm-lead-rule-keyword').setValue(' orçamento ');
    await wrapper.find('form').trigger('submit');
    expect(wrapper.emitted('submit')[0][0].keyword).toBe('orçamento');
  });

  it('offers the open stages of the funnel and clears them when it changes', async () => {
    const wrapper = mountForm();
    expect(select(wrapper, 'stage').exists()).toBe(false);

    await select(wrapper, 'funnel').setValue(3);
    expect(optionLabels(select(wrapper, 'stage'))).toEqual([
      'First open stage',
      'Novo lead',
      'Proposta',
    ]);

    await select(wrapper, 'stage').setValue(32);
    await select(wrapper, 'funnel').setValue(4);
    expect(select(wrapper, 'stage').find('option:checked').text()).toBe(
      'First open stage'
    );
  });

  it('shows a saved rule and the error of the server', async () => {
    const wrapper = mountForm({
      rule: {
        id: 5,
        name: 'Campanha',
        active: false,
        condition_type: 'label',
        label_id: 2,
        funnel_id: 3,
        stage_id: 32,
      },
      error: 'Name already taken',
    });

    expect(wrapper.get('[role="alert"]').text()).toBe('Name already taken');
    await wrapper.find('form').trigger('submit');
    expect(wrapper.emitted('submit')[0][0]).toMatchObject({
      name: 'Campanha',
      active: false,
      condition_type: 'label',
      label_id: 2,
      funnel_id: 3,
      stage_id: 32,
    });
  });

  it('marks leads of any lead source', async () => {
    const wrapper = mountForm();
    await wrapper.find('#crm-lead-rule-name').setValue('Todos os leads');
    await select(wrapper, 'condition').setValue('lead_source');

    expect(optionLabels(select(wrapper, 'target'))).toEqual([
      'Any lead source',
      'Site',
    ]);
    await select(wrapper, 'target').setValue('any');
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')[0][0]).toMatchObject({
      condition_type: 'lead_source',
      lead_source_id: null,
      any_lead_source: true,
    });
  });

  it('starts with the source chosen on the source screen', () => {
    const wrapper = mountForm({ presetLeadSourceId: 6 });

    expect(select(wrapper, 'condition').element.value).toBe('lead_source');
    expect(select(wrapper, 'target').element.value).toBe('6');
  });

  it('sends the card to a person and opens a conversation, without a message', async () => {
    const wrapper = mountForm();
    await wrapper.find('#crm-lead-rule-name').setValue('Site');
    await select(wrapper, 'condition').setValue('whatsapp_ad');
    expect(select(wrapper, 'assignee').exists()).toBe(false);
    expect(optionLabels(select(wrapper, 'target-inbox'))).toEqual([
      'Do not open a conversation',
      'WhatsApp',
    ]);

    await select(wrapper, 'funnel').setValue(3);
    expect(optionLabels(select(wrapper, 'assignee'))).toEqual([
      'Funnel round-robin',
      'Ana',
      'Bruno',
    ]);
    await select(wrapper, 'assignee').setValue(12);
    await select(wrapper, 'target-inbox').setValue(1);
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')[0][0]).toMatchObject({
      funnel_id: 3,
      target_inbox_id: 1,
      assignee_id: 12,
    });
  });

  it('opens a conversation even without a card', async () => {
    const wrapper = mountForm();
    await wrapper.find('#crm-lead-rule-name').setValue('Site');
    await select(wrapper, 'condition').setValue('whatsapp_ad');
    await select(wrapper, 'target-inbox').setValue(1);
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')[0][0]).toMatchObject({
      funnel_id: null,
      target_inbox_id: 1,
      assignee_id: null,
    });
  });
});
