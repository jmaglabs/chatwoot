import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAiAPI from 'dashboard/api/crmAi';
import AiKnowledgePage from '../pages/AiKnowledgePage.vue';
import AiActivityPage from '../pages/AiActivityPage.vue';

const adminRole = vi.hoisted(() => ({ value: true }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => adminRole.value) }) };
});

// Real messages: also proves the titles exist.
withFullI18n();

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountScopedRoute: name => ({ name }) }),
}));
vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => ({ query: { aba: 'execucoes' } }),
  useRouter: () => ({ replace: vi.fn() }),
}));
vi.mock('dashboard/api/crmAi', () => ({ default: { getSettings: vi.fn() } }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: name =>
    ref(name === 'getCurrentRole' ? 'administrator' : undefined),
}));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<header><h1>{{ title }}</h1><p>{{ description }}</p></header>',
  },
}));
vi.mock('../../../settings/crmAi/Index.vue', () => ({
  default: { template: '<section data-testid="costs-stub" />' },
}));
vi.mock('../components/AiRunsList.vue', () => ({
  default: { template: '<section data-testid="runs-stub" />' },
}));
vi.mock('../components/CrmCompanyMemory.vue', () => ({
  default: { template: '<section data-testid="memory-stub" />' },
}));
vi.mock('../components/CrmKnowledgeBase.vue', () => ({
  default: { template: '<section data-testid="knowledge-stub" />' },
}));
vi.mock('../components/CrmKnowledgeSuggestions.vue', () => ({
  default: { template: '<section data-testid="suggestions-stub" />' },
}));

const mountPage = async page => {
  const wrapper = mount(page, {
    global: { stubs: { RouterLink: RouterLinkStub, Icon: true } },
  });
  await flushPromises();
  return wrapper;
};

describe.each([
  ['Cérebro', AiKnowledgePage, 'knowledge-stub', 'Brain'],
  ['Uso e auditoria da IA', AiActivityPage, 'runs-stub', 'AI usage and audit'],
])('%s page', (_name, page, content, title) => {
  beforeEach(() => {
    CrmAiAPI.getSettings.mockResolvedValue({
      data: {
        settings: { enabled: true },
        provider_status: { configured: true },
      },
    });
  });

  it('shows its own title and content, with no button of the agents page', async () => {
    const wrapper = await mountPage(page);

    expect(wrapper.get('h1').text()).toBe(title);
    expect(wrapper.find(`[data-testid="${content}"]`).exists()).toBe(true);
    expect(wrapper.find('nav').exists()).toBe(false);
    expect(wrapper.find('[data-testid="ai-agent-new"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="ai-setup-warning"]').exists()).toBe(
      false
    );
  });

  it('asks for the account API key once', async () => {
    CrmAiAPI.getSettings.mockResolvedValue({
      data: {
        settings: { enabled: true },
        provider_status: { configured: false },
      },
    });
    const wrapper = await mountPage(page);

    const warnings = wrapper.findAll('[role="status"]');
    expect(warnings).toHaveLength(1);
    expect(warnings[0].findComponent(RouterLinkStub).props('to')).toMatchObject(
      {
        name: 'settings_applications',
        hash: '#ai',
      }
    );
  });
});
