<script setup>
// "Publicações": what is already on Instagram and on Facebook, in a list or on
// a calendar. The address keeps the view, the network and the month.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';

import Button from 'dashboard/components-next/button/Button.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import ListingTabs from 'dashboard/components-next/listing/ListingTabs.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import CrmEmptyState from '../crm/components/CrmEmptyState.vue';
import CrmPageLayout from '../crm/components/CrmPageLayout.vue';
import SyncNotice from '../instagramComments/components/SyncNotice.vue';
import PostCalendar from './components/PostCalendar.vue';
import PostDetails from './components/PostDetails.vue';
import PostRows from './components/PostRows.vue';
import { dayIn, isMonth } from './calendar';
import { SOCIAL_ROUTES } from './social.routes';
import { useSocialPosts } from './useSocialPosts';

const LIST = 'list';
const CALENDAR = 'calendar';
const ALL = 'all';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const {
  posts,
  inboxes,
  timezone,
  failures,
  isFirstLoad,
  loadError,
  isSyncing,
  isLoadingMore,
  hasMore,
  load,
  loadMore,
  retry,
} = useSocialPosts();

const details = ref(null);

const change = query => router.replace({ query: { ...route.query, ...query } });
const view = computed({
  get: () => (route.query.view === CALENDAR ? CALENDAR : LIST),
  set: value => change({ view: value === LIST ? undefined : value }),
});
const inboxId = computed({
  get: () => Number(route.query.inbox) || ALL,
  set: value => change({ inbox: value === ALL ? undefined : value }),
});
const month = computed({
  get: () =>
    isMonth(route.query.month)
      ? route.query.month
      : dayIn(Date.now() / 1000, timezone.value).slice(0, 7),
  set: value => change({ month: value }),
});

const views = computed(() => [
  { value: LIST, label: t('SOCIAL_MEDIA.POSTS.VIEW.LIST') },
  { value: CALENDAR, label: t('SOCIAL_MEDIA.POSTS.VIEW.CALENDAR') },
]);
const inboxOptions = computed(() => [
  { value: ALL, label: t('SOCIAL_MEDIA.POSTS.ALL_NETWORKS') },
  ...inboxes.value.map(({ id, name, username }) => ({
    value: id,
    label: username ? `${name} (@${username})` : name,
  })),
]);

const reload = () =>
  load({
    inboxId: inboxId.value === ALL ? undefined : inboxId.value,
    month: view.value === CALENDAR ? month.value : undefined,
  });
watch(
  () => [
    route.name,
    route.params.accountId,
    view.value,
    inboxId.value,
    view.value === CALENDAR && month.value,
  ],
  ([name]) => name === SOCIAL_ROUTES.POSTS && reload(),
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="t('SOCIAL_MEDIA.POSTS.TITLE')"
    :description="t('SOCIAL_MEDIA.POSTS.DESCRIPTION')"
    stable-scrollbar
  >
    <ListingState
      v-if="isFirstLoad || loadError"
      :is-loading="isFirstLoad"
      :error="loadError"
      @retry="reload"
    />
    <CrmEmptyState
      v-else-if="!inboxes.length"
      icon="i-lucide-calendar-days"
      :title="t('SOCIAL_MEDIA.POSTS.NO_INBOX.TITLE')"
      :hint="t('SOCIAL_MEDIA.POSTS.NO_INBOX.HINT')"
    />
    <template v-else>
      <div class="flex flex-wrap items-center justify-between gap-3">
        <ListingTabs
          v-model="view"
          :tabs="views"
          :label="t('SOCIAL_MEDIA.POSTS.VIEW.LABEL')"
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

      <SyncNotice
        v-for="{ inboxId: failedId, failure } in failures"
        :key="failedId"
        :failure="failure"
        :inbox-id="failedId"
        @retry="retry(failedId)"
      />

      <PostCalendar
        v-if="view === CALENDAR"
        v-model:month="month"
        :posts="posts"
        :timezone="timezone"
        :is-whole="!isLoadingMore && !hasMore && !failures.length"
        @open="details.open($event)"
      />
      <template v-else>
        <PostRows :posts="posts" @open="details.open($event)" />
        <p
          v-if="!posts.length && !isLoadingMore && !failures.length"
          class="py-10 mb-0 text-sm text-center text-n-slate-11"
        >
          {{ t('SOCIAL_MEDIA.POSTS.EMPTY') }}
        </p>
      </template>

      <p
        v-if="isSyncing"
        role="status"
        class="mb-0 text-xs text-center text-n-slate-11"
      >
        {{ t('SOCIAL_MEDIA.POSTS.SYNCING') }}
      </p>
      <Button
        v-if="hasMore && (view === LIST || !isLoadingMore)"
        type="button"
        size="sm"
        variant="faded"
        color="slate"
        class="self-center shrink-0"
        :label="
          view === LIST
            ? t('SOCIAL_MEDIA.POSTS.LOAD_MORE')
            : t('SOCIAL_MEDIA.POSTS.LOAD_OLDER')
        "
        :is-loading="isLoadingMore"
        :disabled="isLoadingMore"
        data-testid="social-more-posts"
        @click="loadMore"
      />
    </template>
    <PostDetails ref="details" />
  </CrmPageLayout>
</template>
