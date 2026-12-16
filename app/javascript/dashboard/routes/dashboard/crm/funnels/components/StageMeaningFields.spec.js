import { mount } from '@vue/test-utils';
import StageMeaningFields from './StageMeaningFields.vue';
import { NO_VALUE, STAGE_MEANINGS } from '../helpers/constants';

const mountFields = (props = {}) =>
  mount(StageMeaningFields, {
    props: { meaning: '', aiDescription: '', ...props },
  });

describe('StageMeaningFields', () => {
  it('starts without a preselected meaning', () => {
    const select = mountFields().find('select');

    expect(select.element.value).toBe('');
    const options = select.findAll('option');
    expect(options[0].element.value).toBe('');
    expect(options[0].element.disabled).toBe(true);
    expect(options.slice(1).map(option => option.element.value)).toEqual([
      NO_VALUE,
      ...STAGE_MEANINGS,
    ]);
  });

  it('shows the saved meaning and description', () => {
    const wrapper = mountFields({
      meaning: 'qualified',
      aiDescription: 'Cliente confirmou orçamento',
    });

    expect(wrapper.find('select').element.value).toBe('qualified');
    expect(wrapper.find('textarea').element.value).toBe(
      'Cliente confirmou orçamento'
    );
  });

  it('updates both models', async () => {
    const wrapper = mountFields();

    await wrapper.find('select').setValue('proposal');
    await wrapper.find('textarea').setValue('Proposta enviada');

    expect(wrapper.emitted('update:meaning')[0]).toEqual(['proposal']);
    expect(wrapper.emitted('update:aiDescription')[0]).toEqual([
      'Proposta enviada',
    ]);
  });

  it('limits the description to 500 characters and shows the count', () => {
    const wrapper = mountFields({ aiDescription: 'abc' });

    expect(wrapper.find('textarea').attributes('maxlength')).toBe('500');
    expect(wrapper.text()).toContain('3 / 500');
  });

  it('can be disabled while saving', () => {
    const wrapper = mountFields({ disabled: true });

    expect(wrapper.find('select').element.disabled).toBe(true);
    expect(wrapper.find('textarea').element.disabled).toBe(true);
  });
});
