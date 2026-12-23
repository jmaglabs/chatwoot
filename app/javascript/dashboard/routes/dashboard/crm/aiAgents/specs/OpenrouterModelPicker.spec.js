import { mount, flushPromises } from '@vue/test-utils';
import OpenrouterModelPicker from '../components/OpenrouterModelPicker.vue';
import {
  forgetOpenrouterModels,
  loadOpenrouterModels,
  searchModels,
} from '../openrouterModels';
import CrmAiAPI from 'dashboard/api/crmAi';

vi.mock('dashboard/api/crmAi', () => ({ default: { getModels: vi.fn() } }));

// Fictional catalog: invented models and prices, no service is called.
const MODELS = [
  {
    id: 'acme/luna-mini',
    name: 'Acme: Luna Mini',
    input_price: 0.1,
    output_price: 0.5,
    images: true,
    tools: true,
  },
  {
    id: 'acme/sol-free',
    name: 'Acme: Sol (grátis)',
    input_price: 0,
    output_price: 0,
    images: false,
    tools: false,
  },
  {
    id: 'outra/estrela',
    name: 'Outra: Estrela',
    input_price: 3,
    output_price: 15,
    images: false,
    tools: true,
  },
];

const mountPicker = async (model = '') => {
  const wrapper = mount(OpenrouterModelPicker, {
    props: {
      modelValue: model,
      'onUpdate:modelValue': value => wrapper.setProps({ modelValue: value }),
    },
    global: { stubs: { Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};
const get = (wrapper, id) => wrapper.get(`[data-testid="ai-agent-${id}"]`);
const has = (wrapper, id) =>
  wrapper.find(`[data-testid="ai-agent-${id}"]`).exists();
const shownIds = wrapper =>
  wrapper
    .findAll('[data-testid="ai-agent-openrouter-option"]')
    .map(option => option.attributes('data-model'));

describe('OpenRouter model picker', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    forgetOpenrouterModels();
    CrmAiAPI.getModels.mockResolvedValue({ data: { models: MODELS } });
  });

  it('lists the models with the input and output price of each one', async () => {
    const wrapper = await mountPicker();

    expect(CrmAiAPI.getModels).toHaveBeenCalledWith('openrouter');
    expect(shownIds(wrapper)).toEqual([
      'acme/luna-mini',
      'acme/sol-free',
      'outra/estrela',
    ]);
    const [luna, free] = wrapper.findAll(
      '[data-testid="ai-agent-openrouter-option"]'
    );
    expect(luna.text()).toContain('CRM_AI.CHOICE.OPENROUTER.PRICE');
    expect(luna.text()).toContain('CRM_AI.CHOICE.OPENROUTER.IMAGES');
    expect(luna.text()).not.toContain('NO_TOOLS');
    expect(free.text()).toContain('CRM_AI.CHOICE.OPENROUTER.NO_TOOLS');
    expect(has(wrapper, 'openrouter-selected')).toBe(false);
  });

  it('searches by id or name and chooses a model', async () => {
    const wrapper = await mountPicker();

    await get(wrapper, 'openrouter-search').setValue('acme sol');
    expect(shownIds(wrapper)).toEqual(['acme/sol-free']);
    await get(wrapper, 'openrouter-search').setValue('nada-assim');
    expect(has(wrapper, 'openrouter-empty')).toBe(true);

    await get(wrapper, 'openrouter-search').setValue('estrela');
    await get(wrapper, 'openrouter-option').trigger('click');

    expect(wrapper.props('modelValue')).toBe('outra/estrela');
    expect(get(wrapper, 'openrouter-selected').text()).toContain(
      'Outra: Estrela'
    );
  });

  it('shows a saved model that left the list by its id', async () => {
    const wrapper = await mountPicker('acme/antigo');

    expect(get(wrapper, 'openrouter-selected').text()).toContain('acme/antigo');
  });

  it('lets the id be typed when the list does not load', async () => {
    CrmAiAPI.getModels.mockRejectedValue(new Error('offline'));
    const wrapper = await mountPicker();

    expect(has(wrapper, 'openrouter-error')).toBe(true);
    await wrapper.get('input[data-testid="ai-agent-model"]').setValue('a/b');
    expect(wrapper.props('modelValue')).toBe('a/b');
  });

  it('reads the list once for every picker, and again after a failure', async () => {
    CrmAiAPI.getModels.mockRejectedValueOnce(new Error('offline'));
    await expect(loadOpenrouterModels()).rejects.toThrow('offline');

    await loadOpenrouterModels();
    await loadOpenrouterModels();

    expect(CrmAiAPI.getModels).toHaveBeenCalledTimes(2);
  });

  it('finds a model only when every word is in its id or name', () => {
    expect(searchModels(MODELS, '').length).toBe(3);
    expect(searchModels(MODELS, 'LUNA acme').map(item => item.id)).toEqual([
      'acme/luna-mini',
    ]);
    expect(searchModels(null, 'luna')).toEqual([]);
  });
});
