<script setup>
// "Stories": the ones that go out by themselves, and the ones made one by one.
// The address keeps the view and the network.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';

import Button from 'dashboard/components-next/button/Button.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import ListingTabs from 'dashboard/components-next/listing/ListingTabs.vue';
import ScreenTabs from 'dashboard/components-next/screenTabs/ScreenTabs.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';
import CrmPageLayout from '../../crm/components/CrmPageLayout.vue';
import PublicationDetails from '../components/PublicationDetails.vue';
import PublicationRows from '../components/PublicationRows.vue';
import StoryRules from './StoryRules.vue';
import { SOCIAL_ROUTES } from '../social.routes';
import { usePublications } from '../usePublications';

const AUTOMATIC = 'automatic';
// The groups of the stories, as the API names them.
const GROUPS = ['scheduled', 'draft', 'failed', 'published'];
const ALL = 'all';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const details = ref(null);

const {
  publications,
  counts,
  inboxes,
  timezone,
  isFirstLoad,
  loadError,
  isLoadingMore,
  hasMore,
  load,
  loadMore,
} = usePublications({
  onSettled: settled => {
    useAlert(
      settled.some(({ status }) => status === 'failed')
        ? t('SOCIAL_STORIES.FAILED')
        : t('SOCIAL_STORIES.PUBLISHED')
    );
    // eslint-disable-next-line no-use-before-define
    reload();
  },
});

const change = query => router.replace({ query: { ...route.query, ...query } });
const view = computed({
  get: () => (GROUPS.includes(route.query.view) ? route.query.view : AUTOMATIC),
  set: value => change({ view: value === AUTOMATIC ? undefined : value }),
});
const inboxId = computed({
  get: () => Number(route.query.inbox) || ALL,
  set: value => change({ inbox: value === ALL ? undefined : value }),
});
const chosenInbox = computed(() =>
  inboxId.value === ALL ? undefined : inboxId.value
);

/* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
const views = computed(() => [
  { value: AUTOMATIC, label: t('SOCIAL_STORIES.VIEW.AUTOMATIC') },
  ...GROUPS.map(group => ({
    value: group,
    label: t(`SOCIAL_STORIES.VIEW.${group.toUpperCase()}`),
    count: (group !== 'published' && counts.value[group]) || undefined,
  })),
]);
const emptyText = computed(() =>
  t(`SOCIAL_STORIES.EMPTY.${view.value.toUpperCase()}`)
);
/* eslint-enable @intlify/vue-i18n/no-dynamic-keys */
const inboxOptions = computed(() => [
  { value: ALL, label: t('SOCIAL_MEDIA.POSTS.ALL_NETWORKS') },
  ...(inboxes.value || []).map(({ id, label }) => ({ value: id, label })),
]);

// The automatic view only needs the counts and the networks of the answer.
const reload = () =>
  load({
    kind: 'story',
    inbox_id: chosenInbox.value,
    status: view.value === AUTOMATIC ? 'scheduled' : view.value,
  });
watch(
  () => [route.name, route.params.accountId, view.value, inboxId.value],
  ([name]) => name === SOCIAL_ROUTES.STORIES && reload(),
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="t('SOCIAL_STORIES.TITLE')"
    :description="t('SOCIAL_STORIES.DESCRIPTION')"
    stable-scrollbar
  >
    <template #tabs>
      <ScreenTabs group="posts" />
    </template>
    <template v-if="inboxes?.length" #actions>
      <Button
        type="button"
        size="sm"
        variant="faded"
        color="slate"
        icon="i-lucide-plus"
        :label="t('SOCIAL_STORIES.NEW')"
        data-testid="new-story"
        @click="router.push(accountScopedRoute(SOCIAL_ROUTES.NEW_STORY))"
      />
      <Button
        type="button"
        size="sm"
        icon="i-lucide-repeat"
        :label="t('SOCIAL_STORIES.NEW_RULE')"
        data-testid="new-story-rule"
        @click="router.push(accountScopedRoute(SOCIAL_ROUTES.NEW_STORY_RULE))"
      />
    </template>
    <ListingState
      v-if="!inboxes"
      :is-loading="isFirstLoad"
      :error="loadError"
      @retry="reload"
    />
    <CrmEmptyState
      v-else-if="!inboxes.length"
      icon="i-lucide-circle-dashed"
      :title="t('SOCIAL_MEDIA.POSTS.NO_INBOX.TITLE')"
      :hint="t('SOCIAL_MEDIA.POSTS.NO_INBOX.HINT')"
    />
    <template v-else>
      <div class="flex flex-wrap items-center justify-between gap-3">
        <ListingTabs
          v-model="view"
          class="max-w-full"
          :tabs="views"
          :label="t('SOCIAL_STORIES.VIEW.LABEL')"
        />
        <Select
          v-if="inboxes.length > 1"
          v-model="inboxId"
          :options="inboxOptions"
          :aria-label="t('SOCIAL_MEDIA.POSTS.FILTER')"
          class="max-w-full [&>select]:max-w-full"
          data-testid="social-inbox"
        />
      </div>

      <StoryRules
        v-if="view === AUTOMATIC"
        :key="route.params.accountId"
        :inbox-id="chosenInbox"
        :timezone="timezone"
      />
      <ListingState
        v-else-if="isFirstLoad || loadError || !publications.length"
        :is-loading="isFirstLoad"
        :error="loadError && t('SOCIAL_STORIES.LOAD_ERROR')"
        :message="emptyText"
        @retry="reload"
      />
      <template v-else>
        <PublicationRows
          :publications="publications"
          :timezone="timezone"
          @open="details.open($event)"
        />
        <Button
          v-if="hasMore"
          type="button"
          size="sm"
          variant="faded"
          color="slate"
          class="self-center shrink-0"
          :label="t('SOCIAL_MEDIA.POSTS.LOAD_MORE')"
          :is-loading="isLoadingMore"
          :disabled="isLoadingMore"
          data-testid="more-stories"
          @click="loadMore"
        />
      </template>
    </template>
    <PublicationDetails ref="details" :timezone="timezone" @changed="reload" />
  </CrmPageLayout>
</template>
