<script setup>
// "Publicações": what is already on Instagram and on Facebook and what was made
// here to go out, in lists or on a calendar. The address keeps the view, the
// network and the month. Of a Google Business profile only what was made here
// shows; the rest is in its own page.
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
import CrmEmptyState from '../crm/components/CrmEmptyState.vue';
import CrmPageLayout from '../crm/components/CrmPageLayout.vue';
import { GOOGLE_POSTS_ROUTES } from '../googleBusiness/googleBusiness.routes';
import SyncNotice from '../instagramComments/components/SyncNotice.vue';
import PostCalendar from './components/PostCalendar.vue';
import PostDetails from './components/PostDetails.vue';
import PostRows from './components/PostRows.vue';
import PublicationDetails from './components/PublicationDetails.vue';
import PublicationList from './components/PublicationList.vue';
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
// A profile is not an inbox, and may have the same id.
const GOOGLE = 'google-';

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
  clear: clearPosts,
  loadMore: loadMorePosts,
  retry,
} = useSocialPosts();
const {
  publications,
  counts,
  inboxes,
  googleProfiles,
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
const profileId = computed(() => Number(route.query.google) || undefined);
const inboxId = computed(() => Number(route.query.inbox) || undefined);
const network = computed({
  get: () =>
    profileId.value ? `${GOOGLE}${profileId.value}` : inboxId.value || ALL,
  set: value => {
    const isGoogle = String(value).startsWith(GOOGLE);
    change({
      inbox: isGoogle || value === ALL ? undefined : value,
      google: isGoogle ? value.slice(GOOGLE.length) : undefined,
    });
  },
});
// The list and the calendar also have what is already out.
const hasPosts = computed(
  () => !GROUPS.includes(view.value) && !profileId.value
);
const month = computed({
  get: () =>
    isMonth(route.query.month)
      ? route.query.month
      : dayIn(Date.now() / 1000, timezone.value).slice(0, 7),
  set: value => change({ month: value }),
});

const views = computed(() => [
  { value: LIST, label: t('SOCIAL_MEDIA.POSTS.VIEW.LIST') },
  ...GROUPS.map(value => ({
    value,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`SOCIAL_MEDIA.POSTS.VIEW.${value.toUpperCase()}`),
    count: counts.value[value] || undefined,
  })),
  { value: CALENDAR, label: t('SOCIAL_MEDIA.POSTS.VIEW.CALENDAR') },
]);
const networks = computed(() => [
  ...(inboxes.value || []).map(({ id, label }) => ({ value: id, label })),
  ...(googleProfiles.value || []).map(({ id, label }) => ({
    value: `${GOOGLE}${id}`,
    label,
  })),
]);
const networkOptions = computed(() => [
  { value: ALL, label: t('SOCIAL_MEDIA.POSTS.ALL_NETWORKS') },
  ...networks.value,
]);

const goingOut = computed(() => publications.value.filter(isPublishing));

const group = computed(() => {
  if (view.value !== LIST) return view.value;
  return profileId.value ? 'published' : SCHEDULED;
});
const reloadPublications = () =>
  loadPublications({
    inbox_id: profileId.value ? undefined : inboxId.value,
    google_profile_id: profileId.value,
    ...(view.value === CALENDAR
      ? { month: month.value }
      : { status: group.value }),
  });
const reload = () => {
  reloadPublications();
  if (profileId.value) clearPosts();
  if (!hasPosts.value) return;
  loadPosts({
    inboxId: inboxId.value,
    month: view.value === CALENDAR ? month.value : undefined,
  });
};
watch(
  () => [
    route.name,
    route.params.accountId,
    view.value,
    network.value,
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
    <template #tabs>
      <ScreenTabs group="posts" />
    </template>
    <template v-if="networks.length" #actions>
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
      v-else-if="!networks.length"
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
          v-if="networks.length > 1"
          v-model="network"
          :options="networkOptions"
          :aria-label="t('SOCIAL_MEDIA.POSTS.FILTER')"
          class="max-w-full [&>select]:max-w-full"
          data-testid="social-inbox"
        />
      </div>

      <p
        v-if="profileId && view === LIST"
        class="flex flex-wrap mb-0 text-xs gap-x-1 text-n-slate-11"
      >
        {{ t('SOCIAL_MEDIA.POSTS.GOOGLE_NOTE') }}
        <router-link
          :to="
            accountScopedRoute(
              GOOGLE_POSTS_ROUTES.LIST,
              {},
              { profile: profileId }
            )
          "
          class="text-n-blue-11"
        >
          {{ t('SOCIAL_MEDIA.POSTS.GOOGLE_ALL') }}
        </router-link>
      </p>
      <template v-if="hasPosts || view === CALENDAR">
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

      <PublicationList
        v-else
        :publications="publications"
        :timezone="timezone"
        :view="view"
        :is-loading="isLoadingPublications"
        :error="publicationsError"
        :has-more="hasMorePublications"
        :is-loading-more="isLoadingMorePublications"
        @open="publicationDetails.open($event)"
        @retry="reload"
        @more="loadMorePublications"
      />
    </template>
    <PostDetails ref="details" />
    <PublicationDetails
      ref="publicationDetails"
      :timezone="timezone"
      @changed="reloadPublications"
    />
  </CrmPageLayout>
</template>
