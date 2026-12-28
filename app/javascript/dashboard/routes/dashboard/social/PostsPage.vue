<script setup>
// "Publicações": what is already on Instagram and on Facebook and what was made
// here to go out, in lists or on a calendar. The address keeps the view, the
// network and the month.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';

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
import PublicationDetails from './components/PublicationDetails.vue';
import PublicationRows from './components/PublicationRows.vue';
import { dayIn, isMonth } from './calendar';
import { SOCIAL_ROUTES } from './social.routes';
import { isPublishing, usePublications } from './usePublications';
import { useSocialPosts } from './useSocialPosts';

const LIST = 'list';
const CALENDAR = 'calendar';
const SCHEDULED = 'scheduled';
// The groups of what was made here, as the API names them.
const GROUPS = [SCHEDULED, 'draft', 'failed'];
const ALL = 'all';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const details = ref(null);
const publicationDetails = ref(null);

const {
  posts,
  failures,
  isFirstLoad: isLoadingPosts,
  loadError: postsError,
  isSyncing,
  isLoadingMore: isLoadingMorePosts,
  hasMore: hasMorePosts,
  load: loadPosts,
  loadMore: loadMorePosts,
  retry,
} = useSocialPosts();
const {
  publications,
  counts,
  inboxes,
  timezone,
  isFirstLoad: isLoadingPublications,
  loadError: publicationsError,
  isLoadingMore: isLoadingMorePublications,
  hasMore: hasMorePublications,
  load: loadPublications,
  loadMore: loadMorePublications,
} = usePublications({
  onSettled: settled => {
    useAlert(
      settled.some(({ status }) => status === 'failed')
        ? t('SOCIAL_MEDIA.PUBLICATION.FAILED')
        : t('SOCIAL_MEDIA.PUBLICATION.PUBLISHED')
    );
    // eslint-disable-next-line no-use-before-define
    reload();
  },
});

const change = query => router.replace({ query: { ...route.query, ...query } });
const view = computed({
  get: () =>
    [CALENDAR, ...GROUPS].includes(route.query.view) ? route.query.view : LIST,
  set: value => change({ view: value === LIST ? undefined : value }),
});
// The list and the calendar also have what is already out.
const hasPosts = computed(() => !GROUPS.includes(view.value));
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
  ...GROUPS.map(group => ({
    value: group,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`SOCIAL_MEDIA.POSTS.VIEW.${group.toUpperCase()}`),
    count: counts.value[group] || undefined,
  })),
  { value: CALENDAR, label: t('SOCIAL_MEDIA.POSTS.VIEW.CALENDAR') },
]);
const inboxOptions = computed(() => [
  { value: ALL, label: t('SOCIAL_MEDIA.POSTS.ALL_NETWORKS') },
  ...(inboxes.value || []).map(({ id, name, username }) => ({
    value: id,
    label: username ? `${name} (@${username})` : name,
  })),
]);

const goingOut = computed(() => publications.value.filter(isPublishing));

const reloadPublications = () =>
  loadPublications({
    inbox_id: inboxId.value === ALL ? undefined : inboxId.value,
    ...(view.value === CALENDAR
      ? { month: month.value }
      : { status: hasPosts.value ? SCHEDULED : view.value }),
  });
const reload = () => {
  reloadPublications();
  if (!hasPosts.value) return;
  loadPosts({
    inboxId: inboxId.value === ALL ? undefined : inboxId.value,
    month: view.value === CALENDAR ? month.value : undefined,
  });
};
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
    <template v-if="inboxes?.length" #actions>
      <Button
        type="button"
        size="sm"
        icon="i-lucide-plus"
        :label="t('SOCIAL_MEDIA.POSTS.NEW')"
        data-testid="new-publication"
        @click="router.push(accountScopedRoute(SOCIAL_ROUTES.NEW_POST))"
      />
    </template>
    <ListingState
      v-if="!inboxes"
      :is-loading="isLoadingPublications"
      :error="publicationsError"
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
          class="max-w-full"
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

      <template v-if="hasPosts">
        <ListingState
          v-if="isLoadingPosts || postsError || publicationsError"
          :is-loading="isLoadingPosts"
          :error="postsError || publicationsError"
          @retry="reload"
        />
        <template v-else>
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
            :publications="publications"
            :timezone="timezone"
            :is-whole="
              !isLoadingPublications &&
              !isLoadingMorePosts &&
              !hasMorePosts &&
              !failures.length
            "
            @open="details.open($event)"
            @open-publication="publicationDetails.open($event)"
          />
          <template v-else>
            <PublicationRows
              v-if="goingOut.length"
              :publications="goingOut"
              :timezone="timezone"
              @open="publicationDetails.open($event)"
            />
            <PostRows :posts="posts" @open="details.open($event)" />
            <p
              v-if="!posts.length && !isLoadingMorePosts && !failures.length"
              class="py-10 mb-0 text-sm text-center text-n-slate-11"
            >
              {{ t('SOCIAL_MEDIA.POSTS.EMPTY.LIST') }}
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
            v-if="hasMorePosts && (view === LIST || !isLoadingMorePosts)"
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
            :is-loading="isLoadingMorePosts"
            :disabled="isLoadingMorePosts"
            data-testid="social-more-posts"
            @click="loadMorePosts"
          />
        </template>
      </template>

      <ListingState
        v-else-if="isLoadingPublications || publicationsError"
        :is-loading="isLoadingPublications"
        :error="publicationsError"
        @retry="reload"
      />
      <template v-else>
        <PublicationRows
          v-if="publications.length"
          :publications="publications"
          :timezone="timezone"
          @open="publicationDetails.open($event)"
        />
        <!-- eslint-disable @intlify/vue-i18n/no-dynamic-keys -->
        <p v-else class="py-10 mb-0 text-sm text-center text-n-slate-11">
          {{ t(`SOCIAL_MEDIA.POSTS.EMPTY.${view.toUpperCase()}`) }}
        </p>
        <!-- eslint-enable @intlify/vue-i18n/no-dynamic-keys -->
        <Button
          v-if="hasMorePublications"
          type="button"
          size="sm"
          variant="faded"
          color="slate"
          class="self-center shrink-0"
          :label="t('SOCIAL_MEDIA.POSTS.LOAD_MORE')"
          :is-loading="isLoadingMorePublications"
          :disabled="isLoadingMorePublications"
          data-testid="more-publications"
          @click="loadMorePublications"
        />
      </template>
    </template>
    <PostDetails ref="details" />
    <PublicationDetails
      ref="publicationDetails"
      :timezone="timezone"
      @changed="reloadPublications"
    />
  </CrmPageLayout>
</template>
