import { mount } from '@vue/test-utils';
import AiAgentModelField from '../components/AiAgentModelField.vue';

const aiSettings = (settings = {}) => ({
  settings: { api_base_url: null, ...settings },
  provider_status: {
    effective_provider: 'openai',
    effective_model: 'gpt-6-luna',
    providers: [
      { id: 'openai', models: ['gpt-6-luna', 'gpt-6-sol'] },
      { id: 'anthropic', models: ['claude-sonnet-5'] },
    ],
  },
});

const mountField = props => mount(AiAgentModelField, { props });
const options = wrapper =>
  wrapper.findAll('option').map(option => option.element.value);
const field = wrapper => wrapper.get('[data-testid="ai-agent-model"]');

describe('AI agent model field', () => {
  it('offers the default and the models of the provider of the account', async () => {
    const wrapper = mountField({ modelValue: '', aiSettings: aiSettings() });

    expect(options(wrapper)).toEqual(['', 'gpt-6-luna', 'gpt-6-sol']);
    expect(wrapper.get('option').text()).toBe(
      'CRM_AI_AGENTS.FORM.MODEL_DEFAULT'
    );

    await field(wrapper).setValue('gpt-6-sol');
    expect(wrapper.emitted('update:modelValue')).toEqual([['gpt-6-sol']]);
  });

  it('keeps a saved model that is not in the list, also while the settings load', () => {
    const wrapper = mountField({ modelValue: 'gpt-antigo', aiSettings: null });

    expect(options(wrapper)).toEqual(['', 'gpt-antigo']);
    expect(field(wrapper).element.value).toBe('gpt-antigo');
    expect(wrapper.get('option').text()).toBe(
      'CRM_AI_AGENTS.FORM.MODEL_DEFAULT_UNKNOWN'
    );
  });

  it('is free text when the account has its own API address', async () => {
    const wrapper = mountField({
      modelValue: '',
      aiSettings: aiSettings({ api_base_url: 'https://llm.exemplo.test/v1' }),
    });

    expect(wrapper.find('select').exists()).toBe(false);
    await field(wrapper).setValue('llama-ficticio');
    expect(wrapper.emitted('update:modelValue')).toEqual([['llama-ficticio']]);
  });
});
