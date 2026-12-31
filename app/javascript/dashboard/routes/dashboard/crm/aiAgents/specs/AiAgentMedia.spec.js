import { mount, flushPromises } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import AiAgentMedia from '../components/AiAgentMedia.vue';
import CrmAiAPI from 'dashboard/api/crmAi';
import { forgetOpenrouterModels } from '../openrouterModels';
import { refusedMedia } from '../helpers';

vi.mock('dashboard/api/crmAi', () => ({ default: { getModels: vi.fn() } }));

// Invented models and providers: no key, no call leaves the test.
const OPENROUTER = {
  id: 'openrouter',
  catalog: true,
  takes_audio: true,
  models_without_audio: [],
  models_without_images: [],
};
const MODELS = [
  { id: 'acme/sees', name: 'Sees', images: true },
  { id: 'acme/blind', name: 'Blind', images: false },
];

const i18n = createI18n({
  legacy: false,
  locale: 'en',
  missing: (_, key) => key,
});

const mountMedia = form =>
  mount(AiAgentMedia, {
    props: { providers: [OPENROUTER], modelValue: form },
    global: { plugins: [i18n], stubs: { Checkbox: true } },
  });

describe('photos with an OpenRouter model', () => {
  beforeEach(() => {
    forgetOpenrouterModels();
    CrmAiAPI.getModels.mockReset();
    CrmAiAPI.getModels.mockResolvedValue({ data: { models: MODELS } });
  });

  it('warns when the chosen model does not read photos, by the OpenRouter list', async () => {
    const wrapper = mountMedia({
      provider: 'openrouter',
      model: 'acme/blind',
      see_images: true,
      hear_audio: true,
    });
    await flushPromises();

    expect(CrmAiAPI.getModels).toHaveBeenCalledWith('openrouter');
    expect(wrapper.text()).toContain('CRM_AI_AGENTS.MEDIA.PHOTO_REFUSED');
    expect(wrapper.text()).not.toContain('CRM_AI_AGENTS.MEDIA.AUDIO_REFUSED');
  });

  it('does not warn for a model that reads photos, nor read the list for another provider', async () => {
    const wrapper = mountMedia({
      provider: 'openrouter',
      model: 'acme/sees',
      see_images: true,
    });
    await flushPromises();
    expect(wrapper.text()).not.toContain('CRM_AI_AGENTS.MEDIA.PHOTO_REFUSED');

    CrmAiAPI.getModels.mockClear();
    mount(AiAgentMedia, {
      props: {
        providers: [{ id: 'openai', models_without_images: [] }],
        modelValue: {
          provider: 'openai',
          model: 'gpt-6-luna',
          see_images: true,
        },
      },
      global: { plugins: [i18n], stubs: { Checkbox: true } },
    });
    await flushPromises();
    expect(CrmAiAPI.getModels).not.toHaveBeenCalled();
  });

  it('does not refuse a model out of the list or while it loads', () => {
    const form = {
      provider: 'openrouter',
      model: 'acme/new',
      see_images: true,
    };
    expect(refusedMedia(form, [OPENROUTER], MODELS)).toEqual([]);
    expect(
      refusedMedia({ ...form, model: 'acme/blind' }, [OPENROUTER])
    ).toEqual([]);
    expect(
      refusedMedia({ ...form, model: 'acme/blind' }, [OPENROUTER], MODELS)
    ).toEqual(['see_images']);
  });

  it('warns that a model which does not see pictures sees no videos either', () => {
    const form = {
      provider: 'openrouter',
      model: 'acme/blind',
      see_videos: true,
    };
    expect(refusedMedia(form, [OPENROUTER], MODELS)).toEqual(['see_videos']);
    expect(
      refusedMedia({ ...form, model: 'acme/sees' }, [OPENROUTER], MODELS)
    ).toEqual([]);
  });
});
