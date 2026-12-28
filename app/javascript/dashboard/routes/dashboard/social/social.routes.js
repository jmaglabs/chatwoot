import { SOCIAL_ACCESS } from 'dashboard/composables/useSocialAccess';

export const SOCIAL_ROUTES = {
  POSTS: 'social_posts',
  NEW_POST: 'social_posts_new',
  EDIT_POST: 'social_posts_edit',
  STORIES: 'social_stories',
  NEW_STORY: 'social_stories_new',
  EDIT_STORY: 'social_stories_edit',
  NEW_STORY_RULE: 'social_story_rules_new',
  EDIT_STORY_RULE: 'social_story_rules_edit',
  LIBRARY: 'social_library',
};

export const routes = [
  {
    path: 'social/posts',
    name: SOCIAL_ROUTES.POSTS,
    meta: SOCIAL_ACCESS,
    component: () => import('./PostsPage.vue'),
  },
  {
    path: 'social/posts/new',
    name: SOCIAL_ROUTES.NEW_POST,
    meta: SOCIAL_ACCESS,
    component: () => import('./ComposePage.vue'),
  },
  {
    path: 'social/posts/:publicationId/edit',
    name: SOCIAL_ROUTES.EDIT_POST,
    meta: SOCIAL_ACCESS,
    component: () => import('./ComposePage.vue'),
  },
  {
    path: 'social/stories',
    name: SOCIAL_ROUTES.STORIES,
    meta: SOCIAL_ACCESS,
    component: () => import('./stories/StoriesPage.vue'),
  },
  {
    path: 'social/stories/new',
    name: SOCIAL_ROUTES.NEW_STORY,
    meta: SOCIAL_ACCESS,
    component: () => import('./stories/StoryEditorPage.vue'),
  },
  {
    path: 'social/stories/:publicationId/edit',
    name: SOCIAL_ROUTES.EDIT_STORY,
    meta: SOCIAL_ACCESS,
    component: () => import('./stories/StoryEditorPage.vue'),
  },
  {
    path: 'social/stories/automatic/new',
    name: SOCIAL_ROUTES.NEW_STORY_RULE,
    meta: SOCIAL_ACCESS,
    component: () => import('./stories/StoryRuleEditorPage.vue'),
  },
  {
    path: 'social/stories/automatic/:ruleId/edit',
    name: SOCIAL_ROUTES.EDIT_STORY_RULE,
    meta: SOCIAL_ACCESS,
    component: () => import('./stories/StoryRuleEditorPage.vue'),
  },
  {
    path: 'social/library',
    name: SOCIAL_ROUTES.LIBRARY,
    meta: SOCIAL_ACCESS,
    component: () => import('./LibraryPage.vue'),
  },
];
