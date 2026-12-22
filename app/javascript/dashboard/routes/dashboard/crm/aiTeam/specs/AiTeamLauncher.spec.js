import { flushPromises, mount } from '@vue/test-utils';
import { reactive, ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import AiTeamLauncher from '../components/AiTeamLauncher.vue';

withFullI18n('pt_BR');

const route = reactive({ name: 'home' });
const allowed = ref(true);
vi.mock('vue-router', () => ({ useRoute: () => route }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(2),
    accountScopedRoute: name => ({ name, params: { accountId: 2 } }),
  }),
}));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref(() => false),
}));
vi.mock('dashboard/components-next/sidebar/provider', () => ({
  useRouteAccess: () => ({ isAllowed: () => allowed.value }),
}));

const mountLauncher = async () => {
  const wrapper = mount(AiTeamLauncher, {
    global: {
      stubs: {
        RouterLink: { props: ['to'], template: '<a><slot /></a>' },
        AiTeamChat: { template: '<div data-testid="chat" />' },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

describe('AiTeamLauncher', () => {
  beforeEach(() => {
    route.name = 'home';
    allowed.value = true;
  });

  it('opens the panel from the round button and closes it', async () => {
    const wrapper = await mountLauncher();
    const button = wrapper.find('[data-testid="ai-team-launcher"]');
    expect(button.classes()).toContain('rounded-full');
    await button.trigger('click');
    expect(wrapper.find('[data-testid="ai-team-panel"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="chat"]').exists()).toBe(true);
    await wrapper.find('[data-testid="ai-team-close"]').trigger('click');
    expect(wrapper.find('[data-testid="ai-team-panel"]').exists()).toBe(false);
  });

  it('is a tab on the right edge of a conversation, off the reply box', async () => {
    route.name = 'inbox_conversation';
    const wrapper = await mountLauncher();
    const button = wrapper.find('[data-testid="ai-team-launcher"]');
    expect(button.classes()).toContain('top-1/2');
    expect(button.classes()).not.toContain('rounded-full');
  });

  it('hides on the Equipe de IA screens and for who may not open the Central', async () => {
    route.name = 'crm_ai_team';
    expect(
      (await mountLauncher()).find('[data-testid="ai-team-launcher"]').exists()
    ).toBe(false);
    route.name = 'home';
    allowed.value = false;
    expect(
      (await mountLauncher()).find('[data-testid="ai-team-launcher"]').exists()
    ).toBe(false);
  });
});
