import { flushPromises, mount } from '@vue/test-utils';
import CrmAiAPI from 'dashboard/api/crmAi';
import AiAgentMediaCreation from '../components/AiAgentMediaCreation.vue';
import { buildConfig, emptyAgent, formFromAgent } from '../helpers';
import { forgetOpenrouterModels } from '../openrouterModels';
import { toolStepText } from '../tools';

const adminRole = vi.hoisted(() => ({ value: true }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => adminRole.value) }) };
});
vi.mock('vue-i18n', async () => {
  const { ref } = await import('vue');
  return {
    useI18n: () => ({
      locale: ref('pt_BR'),
      t: (key, params) =>
        [key, ...Object.values(params || {})]
          .filter(item => item !== undefined && item !== '')
          .join(' | '),
    }),
  };
});
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: name => ({ name, params: {} }),
  }),
}));
vi.mock('dashboard/api/crmAi', () => ({ default: { getModels: vi.fn() } }));

// Fictional models and keys only.
const IMAGE_MODELS = [
  { id: 'teste/imagem-a', name: 'Imagem A', shapes: ['1:1'] },
  { id: 'teste/imagem-b', name: 'Imagem B', shapes: null },
];
const VIDEO_MODELS = [
  {
    id: 'teste/video-a',
    name: 'Vídeo A',
    durations: [8, 5],
    price_per_second: 0.1,
    max_price_per_second: 0.4,
  },
  {
    id: 'teste/video-b',
    name: 'Vídeo B',
    durations: [],
    price_per_second: null,
  },
];
const openrouter = (on = true) => ({
  id: 'openrouter',
  key_present: on,
  enabled: on,
});
const answer = models => Promise.resolve({ data: { models } });

const mountField = async (form, providers = [openrouter()]) => {
  const wrapper = mount(AiAgentMediaCreation, {
    props: { modelValue: form, providers },
    global: {
      stubs: {
        'router-link': {
          props: ['to'],
          template: '<a :data-name="to.name" :data-hash="to.hash"><slot /></a>',
        },
      },
    },
  });
  await flushPromises();
  return wrapper;
};
const find = (wrapper, testId) => wrapper.find(`[data-testid="${testId}"]`);
const has = (wrapper, testId) => find(wrapper, testId).exists();
const optionTexts = (wrapper, testId) =>
  find(wrapper, testId)
    .findAll('option')
    .map(option => option.text());

beforeEach(() => {
  adminRole.value = true;
  forgetOpenrouterModels();
  CrmAiAPI.getModels.mockReset();
  CrmAiAPI.getModels.mockImplementation((provider, kind) =>
    answer(kind === 'video' ? VIDEO_MODELS : IMAGE_MODELS)
  );
});

describe('images and videos of one agent', () => {
  it('starts off, with nothing to choose and no list read', async () => {
    const wrapper = await mountField({ ...emptyAgent() });

    const labels = wrapper
      .findAll('[role="radiogroup"] label')
      .map(label => label.text());
    expect(labels).toEqual([
      'CRM_AI_AGENTS.MEDIA_CREATION.MODES.OFF',
      'CRM_AI_AGENTS.MEDIA_CREATION.MODES.IMAGES',
      'CRM_AI_AGENTS.MEDIA_CREATION.MODES.IMAGES_AND_VIDEOS',
    ]);
    expect(
      find(wrapper, 'ai-agent-media-creation-off').find('input').element.checked
    ).toBe(true);
    expect(has(wrapper, 'ai-agent-image-model')).toBe(false);
    expect(has(wrapper, 'ai-agent-media-creation-limits')).toBe(false);
    expect(has(wrapper, 'ai-agent-media-creation-no-key')).toBe(false);
    expect(CrmAiAPI.getModels).not.toHaveBeenCalled();
  });

  it('with images, lists the image models and asks for one', async () => {
    const form = { ...emptyAgent() };
    const wrapper = await mountField(form);
    await find(wrapper, 'ai-agent-media-creation-images')
      .find('input')
      .setValue(true);
    await flushPromises();

    expect(CrmAiAPI.getModels).toHaveBeenCalledWith('openrouter', 'image');
    expect(CrmAiAPI.getModels).not.toHaveBeenCalledWith('openrouter', 'video');
    expect(optionTexts(wrapper, 'ai-agent-image-model')).toEqual([
      'CRM_AI_AGENTS.MEDIA_CREATION.CHOOSE_MODEL',
      'Imagem A',
      'Imagem B',
    ]);
    expect(has(wrapper, 'ai-agent-image-model-required')).toBe(true);
    expect(has(wrapper, 'ai-agent-video-model')).toBe(false);
    expect(wrapper.text()).toContain('CRM_AI_AGENTS.MEDIA_CREATION.IMAGE_COST');
    expect(has(wrapper, 'ai-agent-media-creation-limits')).toBe(true);

    await find(wrapper, 'ai-agent-image-model').setValue('teste/imagem-b');
    expect(form.image_model).toBe('teste/imagem-b');
    expect(has(wrapper, 'ai-agent-image-model-required')).toBe(false);
  });

  it('with videos, shows the price per second, the cost of the shortest video and the warning', async () => {
    const wrapper = await mountField({
      ...emptyAgent(),
      media_creation: 'images_and_videos',
      image_model: 'teste/imagem-a',
      video_model: 'teste/video-a',
    });

    expect(optionTexts(wrapper, 'ai-agent-video-model')).toEqual([
      'CRM_AI_AGENTS.MEDIA_CREATION.CHOOSE_MODEL',
      'CRM_AI_AGENTS.MEDIA_CREATION.VIDEO_PRICE | Vídeo A | 0,10',
      'Vídeo B',
    ]);
    expect(find(wrapper, 'ai-agent-video-cost').text()).toBe(
      'CRM_AI_AGENTS.MEDIA_CREATION.VIDEO_COST_RANGE | 5 | 0,50 | 2,00'
    );
    expect(find(wrapper, 'ai-agent-video-warning').text()).toBe(
      'CRM_AI_AGENTS.MEDIA_CREATION.VIDEO_WARNING'
    );
    expect(has(wrapper, 'ai-agent-image-model-required')).toBe(false);
    expect(has(wrapper, 'ai-agent-video-model-required')).toBe(false);
    expect(find(wrapper, 'ai-agent-image-model-chosen').text()).toBe(
      'Imagem A'
    );
    expect(find(wrapper, 'ai-agent-video-model-chosen').text()).toBe(
      'CRM_AI_AGENTS.MEDIA_CREATION.VIDEO_PRICE | Vídeo A | 0,10'
    );
  });

  it('keeps a saved model that left the list, marked', async () => {
    const wrapper = await mountField({
      ...emptyAgent(),
      media_creation: 'images',
      image_model: 'teste/imagem-antiga',
    });

    expect(optionTexts(wrapper, 'ai-agent-image-model')[1]).toBe(
      'CRM_AI_AGENTS.MEDIA_CREATION.SAVED_MODEL | teste/imagem-antiga'
    );
    expect(find(wrapper, 'ai-agent-image-model').element.value).toBe(
      'teste/imagem-antiga'
    );
  });

  it('says when the list could not be read, and tries again on click', async () => {
    CrmAiAPI.getModels.mockImplementationOnce(() =>
      Promise.reject(new Error())
    );
    const wrapper = await mountField({
      ...emptyAgent(),
      media_creation: 'images',
    });
    expect(has(wrapper, 'ai-agent-image-model-error')).toBe(true);

    await find(wrapper, 'ai-agent-image-model-retry').trigger('click');
    await flushPromises();
    expect(has(wrapper, 'ai-agent-image-model-error')).toBe(false);
    expect(optionTexts(wrapper, 'ai-agent-image-model')).toHaveLength(3);
  });

  it('without the OpenRouter key, points to Integrações (link only for admins)', async () => {
    const form = { ...emptyAgent(), media_creation: 'images' };
    const wrapper = await mountField(form, [openrouter(false)]);

    expect(find(wrapper, 'ai-agent-media-creation-no-key').text()).toContain(
      'CRM_AI_AGENTS.MEDIA_CREATION.NO_KEY'
    );
    const link = find(wrapper, 'ai-agent-media-creation-link');
    expect(link.attributes('data-name')).toBe('settings_applications');
    expect(link.attributes('data-hash')).toBe('#ai');

    adminRole.value = false;
    const other = await mountField(form, [openrouter(false)]);
    expect(has(other, 'ai-agent-media-creation-no-key')).toBe(true);
    expect(has(other, 'ai-agent-media-creation-link')).toBe(false);

    const turnedOff = await mountField(form, [
      { ...openrouter(), enabled: false },
    ]);
    expect(has(turnedOff, 'ai-agent-media-creation-no-key')).toBe(true);
  });
});

describe('images and videos in the agent configuration', () => {
  it('saves off without models by default', () => {
    expect(buildConfig({ ...emptyAgent(), name: 'Luna' })).toMatchObject({
      media_creation: 'off',
      image_model: null,
      video_model: null,
    });
  });

  it('round-trips the saved choice and turns an unknown mode off', () => {
    const form = formFromAgent({
      ...emptyAgent(),
      media_creation: 'images_and_videos',
      image_model: ' teste/imagem-a ',
      video_model: 'teste/video-a',
    });
    expect(buildConfig(form)).toMatchObject({
      media_creation: 'images_and_videos',
      image_model: 'teste/imagem-a',
      video_model: 'teste/video-a',
    });
    expect(formFromAgent({ name: 'Antigo' }).media_creation).toBe('off');
    expect(
      buildConfig({ ...form, media_creation: 'music' }).media_creation
    ).toBe('off');
  });
});

describe('images and videos in Execuções and in the test', () => {
  const t = (key, params) =>
    [key, ...Object.values(params || {})].filter(Boolean).join(' | ');
  const step = overrides => ({
    tool: 'create_image',
    media: true,
    status: 'ok',
    ...overrides,
  });

  it('says what was created, with which model and how long it took', () => {
    expect(
      toolStepText(t, step({ model: 'teste/imagem-a', latency_ms: 900 }))
    ).toBe('CRM_AI_TOOLS.RUN.IMAGE | teste/imagem-a (900 ms)');
    expect(
      toolStepText(
        t,
        step({ tool: 'create_video', model: 'teste/video-a', agent: 'Luna' })
      )
    ).toBe('CRM_AI_TOOLS.RUN.VIDEO_BY | Luna | teste/video-a');
  });

  it('says why it failed, the limit and the test', () => {
    expect(
      toolStepText(t, step({ status: 'error', error_code: 'media_no_credits' }))
    ).toBe(
      'CRM_AI_TOOLS.RUN.IMAGE_FAILED | CRM_AI_TOOLS.RUN.MEDIA_ERRORS.NO_CREDITS'
    );
    expect(
      toolStepText(
        t,
        step({ tool: 'create_video', status: 'error', error_code: 'x' })
      )
    ).toBe(
      'CRM_AI_TOOLS.RUN.VIDEO_FAILED | CRM_AI_TOOLS.RUN.MEDIA_ERRORS.OTHER'
    );
    expect(toolStepText(t, step({ status: 'limit' }))).toBe(
      'CRM_AI_TOOLS.RUN.MEDIA_LIMIT'
    );
    expect(
      toolStepText(t, step({ tool: 'create_video', status: 'simulated' }))
    ).toBe('CRM_AI_TOOLS.RUN.VIDEO_SIMULATED');
  });
});
