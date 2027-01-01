import { flushPromises, mount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { SCREEN_TABS, tabRouteNames } from 'dashboard/helper/screenTabs';
import dashboard from 'dashboard/routes/dashboard/dashboard.routes';
import ScreenTabs from '../ScreenTabs.vue';

withFullI18n();

vi.mock('dashboard/composables/usePolicy');
// BackButton imports the router, which imports these routes back.
vi.mock('dashboard/routes/index', () => ({ default: {} }));

let router;
const mountTabs = async (group, { role = 'administrator', off = [] } = {}) => {
  usePolicy.mockReturnValue({
    shouldShow: (flag, permissions) =>
      ![flag].flat().some(one => off.includes(one)) &&
      (!permissions.length || permissions.includes(role)),
  });
  router = createRouter({
    history: createMemoryHistory(),
    routes: [
      ...dashboard.routes.map(route => ({
        ...route,
        // The addresses and rules are the real ones; the pages stay out.
        component: { template: '<router-view />' },
      })),
    ],
  });
  await router.push({
    name: SCREEN_TABS[group][0].route,
    params: { accountId: 1 },
  });
  const wrapper = mount(ScreenTabs, {
    props: { group },
    global: {
      plugins: [
        router,
        createStore({ getters: { getCurrentAccountId: () => 1 } }),
      ],
    },
  });
  await flushPromises();
  return wrapper;
};
const textsOf = wrapper => wrapper.findAll('a').map(link => link.text());

describe('ScreenTabs', () => {
  it.each([
    ['posts', ['Posts', 'Stories', 'library']],
    ['comments', ['Comments', 'Automations']],
    ['google', ['Reviews', 'Posts', 'Numbers', 'Profile', 'Photos']],
    [
      'agents',
      [
        'Agents',
        'Org chart',
        'Agent store',
        'Deliveries',
        'Routines',
        'Routers',
        'Chatbots',
      ],
    ],
  ])('lists the screens of %s', async (group, names) => {
    const wrapper = await mountTabs(group);
    const texts = textsOf(wrapper);
    expect(texts).toHaveLength(names.length);
    names.forEach((name, index) => expect(texts[index]).toContain(name));
  });

  it('marks the open screen and moves the mark along', async () => {
    const wrapper = await mountTabs('posts');
    const current = () => wrapper.get('[aria-current="page"]').attributes();
    expect(current()['data-testid']).toBe('screen-tab-social_posts');
    await router.push(
      wrapper
        .get('[data-testid="screen-tab-social_library"]')
        .attributes('href')
    );
    await flushPromises();
    expect(current()['data-testid']).toBe('screen-tab-social_library');
  });

  it('leaves out what the person or the account may not open', async () => {
    const wrapper = await mountTabs('agents', { off: ['chatbots'] });
    expect(textsOf(wrapper)).toHaveLength(6);
    // One tab alone is no choice: an attendant has only the reviews.
    const agent = await mountTabs('google', { role: 'agent' });
    expect(agent.find('[data-screen-tabs]').exists()).toBe(false);
  });

  it('only names routes that exist', async () => {
    await mountTabs('posts');
    const missing = Object.keys(SCREEN_TABS)
      .flatMap(tabRouteNames)
      .filter(name => !router.hasRoute(name));
    expect(missing).toEqual([]);
  });
});
