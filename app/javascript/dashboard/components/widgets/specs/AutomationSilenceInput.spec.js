import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import AutomationSilenceInput from '../AutomationSilenceInput.vue';

const mountInput = async initial => {
  const params = ref(initial);
  const wrapper = mount(
    {
      components: { AutomationSilenceInput },
      setup: () => ({ params }),
      template: '<AutomationSilenceInput v-model="params" />',
    },
    { global: { mocks: { $t: key => key } } }
  );
  await flushPromises();
  return { params, wrapper };
};

describe('AutomationSilenceInput', () => {
  it('starts with 1 hour', async () => {
    const { params } = await mountInput([]);
    expect(params.value).toEqual(['1', 'hours']);
  });

  it('opens a saved time as it is', async () => {
    const { params, wrapper } = await mountInput(['3', 'days']);

    expect(params.value).toEqual(['3', 'days']);
    expect(wrapper.find('input').element.value).toBe('3');
    expect(wrapper.find('select').element.value).toBe('days');
  });

  it('keeps the number when the unit changes', async () => {
    const { params, wrapper } = await mountInput(['2', 'hours']);
    await wrapper.find('select').setValue('days');
    await flushPromises();

    expect(params.value).toEqual(['2', 'days']);
    expect(wrapper.find('input').element.value).toBe('2');
  });

  it('keeps the time as text, as the macro stores it', async () => {
    const { params, wrapper } = await mountInput(['1', 'hours']);
    await wrapper.find('input').setValue('12');
    expect(params.value).toEqual(['12', 'hours']);

    await wrapper.find('input').setValue('');
    expect(params.value).toEqual(['', 'hours']);
  });

  it('corrects a time out of the limits when the person leaves the field', async () => {
    const { params, wrapper } = await mountInput(['1', 'hours']);
    await wrapper.find('input').setValue('0');
    await wrapper.find('input').trigger('blur');
    expect(params.value).toEqual(['1', 'hours']);

    await wrapper.find('select').setValue('days');
    await wrapper.find('input').setValue('200');
    await wrapper.find('input').trigger('blur');
    expect(params.value).toEqual(['90', 'days']);
  });
});
