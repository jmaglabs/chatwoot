import { flushPromises, mount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';

export const useDialogs = () => {
  HTMLDialogElement.prototype.showModal = function showModal() {
    this.setAttribute('open', '');
  };
  HTMLDialogElement.prototype.close = function close() {
    this.removeAttribute('open');
  };
};

// The page of a route of "Redes sociais", with the others only as names.
export const mountSocialPage = async (component, name, query = {}) => {
  const page = { template: '<div />' };
  const router = createRouter({
    history: createMemoryHistory(),
    routes: ['social_posts', 'social_library', 'instagram_comments'].map(
      route => ({
        path: `/app/accounts/:accountId/${route}`,
        name: route,
        component: page,
      })
    ),
  });
  await router.push({ name, params: { accountId: 1 }, query });
  const store = createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getUISettings: () => ({}),
      'globalConfig/isACustomBrandedInstance': () => false,
      'inboxes/getInbox': () => id => ({
        id,
        channel_type: 'Channel::Instagram',
      }),
    },
  });
  const wrapper = mount(component, {
    global: {
      plugins: [router, store],
      stubs: { TeleportWithDirection: { template: '<div><slot /></div>' } },
    },
    attachTo: document.body,
  });
  await flushPromises();
  return {
    wrapper,
    router,
    byTest: test => wrapper.find(`[data-testid="${test}"]`),
    allByTest: test => wrapper.findAll(`[data-testid="${test}"]`),
  };
};
