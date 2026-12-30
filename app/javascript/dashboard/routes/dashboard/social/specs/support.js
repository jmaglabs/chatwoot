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

const PATHS = {
  social_posts: 'social/posts',
  social_posts_new: 'social/posts/new',
  social_posts_edit: 'social/posts/:publicationId/edit',
  social_stories: 'social/stories',
  social_stories_new: 'social/stories/new',
  social_stories_edit: 'social/stories/:publicationId/edit',
  social_story_rules_new: 'social/stories/automatic/new',
  social_story_rules_edit: 'social/stories/automatic/:ruleId/edit',
  social_library: 'social/library',
  instagram_comments: 'comments',
  google_business_posts: 'google-business/posts',
  google_business_posts_new: 'google-business/posts/new',
  google_business_posts_edit: 'google-business/posts/:publicationId/edit',
  google_business_numbers: 'google-business/numbers',
  google_business_details: 'google-business/profile',
  google_business_photos: 'google-business/photos',
  google_business_settings: 'settings/google-business',
};

// The page of a route of "Redes sociais", with the others empty.
export const mountSocialPage = async (
  component,
  name,
  query = {},
  params = {},
  props = {}
) => {
  const page = { template: '<div />' };
  const router = createRouter({
    history: createMemoryHistory(),
    routes: Object.entries(PATHS).map(([route, path]) => ({
      path: `/app/accounts/:accountId/${path}`,
      name: route,
      component: route === name ? component : page,
      props: route === name && props,
    })),
  });
  await router.push({ name, params: { accountId: 1, ...params }, query });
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
  const wrapper = mount(
    { template: '<router-view />' },
    {
      global: {
        plugins: [router, store],
        stubs: { TeleportWithDirection: { template: '<div><slot /></div>' } },
      },
      attachTo: document.body,
    }
  );
  await flushPromises();
  return {
    wrapper,
    router,
    byTest: test => wrapper.find(`[data-testid="${test}"]`),
    allByTest: test => wrapper.findAll(`[data-testid="${test}"]`),
  };
};
