import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { withFullI18n } from 'test-i18n';
import CrmAiAPI from 'dashboard/api/crmAi';
import AiKnowledgePage from '../pages/AiKnowledgePage.vue';

// A real router, to prove what Back shows.
withFullI18n();
enableAutoUnmount(afterEach);

vi.mock('dashboard/api/crmAi', () => ({ default: { getSettings: vi.fn() } }));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: { template: '<header><slot name="tabs" /></header>' },
}));
vi.mock('../components/CrmCompanyMemory.vue', () => ({
  default: { template: '<section />' },
}));
vi.mock('../components/CrmKnowledgeBase.vue', () => ({
  default: { template: '<section />' },
}));
vi.mock('../../aiTeam/components/AiTeamBrainSetup.vue', () => ({
  default: { template: '<section />' },
}));
vi.mock('../components/CrmKnowledgeSuggestions.vue', () => ({
  default: { template: '<section />' },
}));

describe('AI knowledge page history', () => {
  beforeEach(() => {
    window.localStorage.clear();
    CrmAiAPI.getSettings.mockResolvedValue({
      data: {
        settings: { enabled: true },
        provider_status: { configured: true },
      },
    });
  });

  const open = async () => {
    const router = createRouter({
      history: createMemoryHistory(),
      routes: [
        { path: '/', name: 'crm_ai_knowledge', component: AiKnowledgePage },
      ],
    });
    router.push({ path: '/', query: { aba: 'tudo' } });
    await router.isReady();
    const wrapper = mount(AiKnowledgePage, {
      global: { plugins: [router], stubs: { Icon: true } },
    });
    await flushPromises();
    return { router, wrapper };
  };
  const pressed = (wrapper, view) =>
    wrapper
      .get(`[data-testid="knowledge-view-${view}"]`)
      .attributes('aria-pressed');
  const click = async (wrapper, view) => {
    await wrapper
      .get(`[data-testid="knowledge-view-${view}"]`)
      .trigger('click');
    await flushPromises();
  };
  const back = async router => {
    router.back();
    await flushPromises();
  };

  it('goes back from the list to the map it came from', async () => {
    const { router, wrapper } = await open();
    expect(router.currentRoute.value.query.visao).toBe('mapa');

    await click(wrapper, 'lista');
    expect(pressed(wrapper, 'lista')).toBe('true');
    await back(router);

    expect(pressed(wrapper, 'mapa')).toBe('true');
  });

  it('goes back from the map to the list it came from', async () => {
    window.localStorage.setItem('crm_brain_view', 'lista');
    const { router, wrapper } = await open();

    await click(wrapper, 'mapa');
    expect(pressed(wrapper, 'mapa')).toBe('true');
    await back(router);

    expect(pressed(wrapper, 'lista')).toBe('true');
  });
});
