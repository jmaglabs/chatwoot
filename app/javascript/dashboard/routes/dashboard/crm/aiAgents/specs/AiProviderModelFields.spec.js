import { mount } from '@vue/test-utils';
import AiProviderModelFields from '../components/AiProviderModelFields.vue';

const providers = [
  {
    id: 'openai',
    key_present: true,
    models: ['gpt-6-luna', 'gpt-6-sol'],
    api_base_url: null,
  },
  {
    id: 'anthropic',
    key_present: true,
    models: ['claude-sonnet-5'],
    api_base_url: null,
  },
  { id: 'gemini', key_present: false, models: ['gemini-3.5-flash'] },
];

const mountFields = props => {
  const wrapper = mount(AiProviderModelFields, {
    props: {
      provider: '',
      model: '',
      providers,
      'onUpdate:provider': value => wrapper.setProps({ provider: value }),
      'onUpdate:model': value => wrapper.setProps({ model: value }),
      ...props,
    },
  });
  return wrapper;
};
const provider = wrapper => wrapper.get('[data-testid="ai-agent-provider"]');
const model = wrapper => wrapper.get('[data-testid="ai-agent-model"]');
const options = field =>
  field.findAll('option').map(option => option.element.value);

describe('AI provider and model fields', () => {
  it('offers only the providers with a key and no hidden default', () => {
    const wrapper = mountFields();

    expect(options(provider(wrapper))).toEqual(['', 'openai', 'anthropic']);
    expect(provider(wrapper).get('option').element.disabled).toBe(true);
    expect(model(wrapper).element.disabled).toBe(true);
    expect(wrapper.text()).not.toContain('Gemini');
  });

  it('offers the models of the provider and clears the model when it changes', async () => {
    const wrapper = mountFields({ provider: 'openai', model: 'gpt-6-sol' });
    expect(options(model(wrapper))).toEqual(['', 'gpt-6-sol', 'gpt-6-luna']);

    await provider(wrapper).setValue('anthropic');

    expect(wrapper.props('model')).toBe('');
    expect(options(model(wrapper))).toEqual(['', 'claude-sonnet-5']);
  });

  it('keeps a saved provider whose key was removed, marked and not offered', () => {
    const wrapper = mountFields({
      provider: 'gemini',
      model: 'gemini-3.5-flash',
    });

    const saved = provider(wrapper).findAll('option')[1];
    expect(provider(wrapper).element.value).toBe('gemini');
    expect(saved.text()).toBe('CRM_AI.CHOICE.PROVIDER_WITHOUT_KEY');
    expect(saved.element.disabled).toBe(true);
    expect(model(wrapper).element.value).toBe('gemini-3.5-flash');
    expect(model(wrapper).element.disabled).toBe(true);
  });

  it('keeps the saved choice while the providers load', () => {
    const wrapper = mountFields({
      provider: 'openai',
      model: 'gpt-antigo',
      providers: null,
    });

    expect(provider(wrapper).element.value).toBe('openai');
    expect(provider(wrapper).text()).not.toContain('WITHOUT_KEY');
    expect(model(wrapper).element.value).toBe('gpt-antigo');
  });

  it('takes a typed model when the key has its own API address', async () => {
    const wrapper = mountFields({
      provider: 'openai',
      providers: [
        { ...providers[0], api_base_url: 'https://llm.exemplo.test/v1' },
      ],
    });

    expect(model(wrapper).element.tagName).toBe('INPUT');
    await model(wrapper).setValue('llama-ficticio');
    expect(wrapper.props('model')).toBe('llama-ficticio');
  });

  it('can be left off when the label of that option is given', async () => {
    const wrapper = mountFields({ offLabel: 'Desligadas' });

    expect(provider(wrapper).get('option').text()).toBe('Desligadas');
    expect(provider(wrapper).get('option').element.disabled).toBe(false);
    expect(wrapper.find('[data-testid="ai-agent-model"]').exists()).toBe(false);
  });
});
