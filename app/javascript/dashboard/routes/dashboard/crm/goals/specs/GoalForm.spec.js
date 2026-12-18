import { mount } from '@vue/test-utils';
import GoalForm from '../components/GoalForm.vue';

const FUNNELS = [
  { id: 3, name: 'Vendas' },
  { id: 4, name: 'Renovações' },
];
const AGENTS = [
  { id: 7, name: 'Ana Lima', available_name: 'Ana' },
  { id: 8, name: 'Bruno' },
];

const mountForm = (props = {}) =>
  mount(GoalForm, {
    props: { month: '2026-12', funnels: FUNNELS, agents: AGENTS, ...props },
  });

const selects = wrapper => {
  const [seller, funnel, metric] = wrapper.findAll('select');
  return { seller, funnel, metric };
};

const submitted = (wrapper, index = 0) => wrapper.emitted('submit')[index][0];

describe('GoalForm', () => {
  it('creates a team goal for every funnel by default', async () => {
    const wrapper = mountForm();

    await wrapper.find('#crm-goal-target').setValue('20');
    await wrapper.find('form').trigger('submit');

    expect(submitted(wrapper)).toEqual({
      month: '2026-12',
      user_id: null,
      funnel_id: null,
      metric: 'won_count',
      target: 20,
    });
  });

  it('sends a value goal of a seller and funnel in cents', async () => {
    const wrapper = mountForm();
    const { seller, funnel, metric } = selects(wrapper);

    await seller.setValue('7');
    await funnel.setValue('4');
    await metric.setValue('won_value');
    await wrapper.find('#crm-goal-target').setValue('50.000,00');
    await wrapper.find('form').trigger('submit');

    expect(submitted(wrapper)).toEqual({
      month: '2026-12',
      user_id: 7,
      funnel_id: 4,
      metric: 'won_value',
      target: 5000000,
    });
  });

  it('starts with the row the user clicked', () => {
    const wrapper = mountForm({
      defaults: { user_id: 8, funnel_id: 3, metric: 'won_value' },
    });
    const { seller, funnel, metric } = selects(wrapper);

    expect(seller.element.value).toBe('8');
    expect(funnel.element.value).toBe('3');
    expect(metric.element.value).toBe('won_value');
  });

  it('asks for a target above zero', async () => {
    const wrapper = mountForm();

    await wrapper.find('#crm-goal-target').setValue('0');
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')).toBeUndefined();
    expect(wrapper.text()).toContain('CRM_GOALS.FORM.TARGET_INVALID');
  });

  it('edits only the target of an existing goal', async () => {
    const wrapper = mountForm({
      goal: {
        id: 51,
        user_id: 7,
        funnel_id: null,
        metric: 'won_value',
        target: 250000,
      },
    });
    const { seller, metric } = selects(wrapper);
    const target = wrapper.find('#crm-goal-target');

    expect(seller.element.disabled).toBe(true);
    expect(metric.element.disabled).toBe(true);
    expect(target.element.value).toBe('2500.00');

    await target.setValue('3000');
    await wrapper.find('form').trigger('submit');

    expect(submitted(wrapper)).toEqual({ target: 300000 });
  });

  it('cancels without saving', async () => {
    const wrapper = mountForm();

    await wrapper
      .findAll('button')
      .find(button => button.text() === 'CRM_GOALS.FORM.CANCEL')
      .trigger('click');

    expect(wrapper.emitted('cancel')).toHaveLength(1);
  });
});
