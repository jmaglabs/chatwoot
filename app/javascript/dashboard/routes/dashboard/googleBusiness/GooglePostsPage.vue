<script setup>
// Google Business > Publicações: what a profile shows on Google now, read
// there, and what was made here to go out. The address keeps the view and the
// profile.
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
import CrmPageLayout from '../crm/components/CrmPageLayout.vue';
import PublicationDetails from '../social/components/PublicationDetails.vue';
import PublicationList from '../social/components/PublicationList.vue';
import PublicationRows from '../social/components/PublicationRows.vue';
import { isPublishing, usePublications } from '../social/usePublications';
import GooglePostCard from './components/GooglePostCard.vue';
import NoGoogleProfile from './components/NoGoogleProfile.vue';
import { GOOGLE_POSTS_ROUTES } from './googleBusiness.routes';
import { useGooglePosts } from './useGooglePosts';

const LIVE = 'list';
const SCHEDULED = 'scheduled';
const GROUPS = [SCHEDULED, 'draft', 'failed'];

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const details = ref(null);

const {
  posts,
  isFirstLoad: isLoadingPosts,
  loadError: postsError,
  isLoadingMore: isLoadingMorePosts,
  hasMore: hasMorePosts,
  load: loadPosts,
  loadMore: loadMorePosts,
} = useGooglePosts();
const {
  publications,
  counts,
  googleProfiles,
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
        ? t('SOCIAL_MEDIA.PUBLICATION.FAILED')
        : t('SOCIAL_MEDIA.PUBLICATION.PUBLISHED')
    );
    // eslint-disable-next-line no-use-before-define
    reload();
  },
});

const change = query => router.replace({ query: { ...route.query, ...query } });
const view = computed({
  get: () => (GROUPS.includes(route.query.view) ? route.query.view : LIVE),
  set: value => change({ view: value === LIVE ? undefined : value }),
});
const isLive = computed(() => view.value === LIVE);
const profileId = computed({
  get: () => {
    const ids = (googleProfiles.value || []).map(({ id }) => id);
    const asked = Number(route.query.profile);
    return ids.includes(asked) ? asked : ids[0];
  },
  set: value => change({ profile: value }),
});

const views = computed(() => [
  { value: LIVE, label: t('SOCIAL_MEDIA.POSTS.VIEW.LIST') },
  ...GROUPS.map(group => ({
    value: group,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`SOCIAL_MEDIA.POSTS.VIEW.${group.toUpperCase()}`),
    count: counts.value[group] || undefined,
  })),
]);
const profileOptions = computed(() =>
  (googleProfiles.value || []).map(({ id, name }) => ({
    value: id,
    label: name,
  }))
);
const goingOut = computed(() => publications.value.filter(isPublishing));

const reloadPublications = () =>
  load({ google: true, status: isLive.value ? SCHEDULED : view.value });
const reloadPosts = () =>
  isLive.value && profileId.value && loadPosts(profileId.value);
const reload = () => {
  reloadPublications();
  reloadPosts();
};
const isHere = () => route.name === GOOGLE_POSTS_ROUTES.LIST;
watch(
  () => [route.name, route.params.accountId, view.value],
  () => isHere() && reloadPublications(),
  { immediate: true }
);
// The first answer above brings the profiles.
watch(
  () => [route.name, isLive.value, profileId.value],
  () => isHere() && reloadPosts()
);

const openNew = () =>
  router.push(
    accountScopedRoute(
      GOOGLE_POSTS_ROUTES.NEW,
      {},
      { profile: profileId.value }
    )
  );
</script>

<template>
  <CrmPageLayout
    :title="t('GOOGLE_BUSINESS.POSTS.TITLE')"
    :description="t('GOOGLE_BUSINESS.POSTS.DESCRIPTION')"
    stable-scrollbar
  >
    <template #tabs>
      <ScreenTabs group="google" />
    </template>
    <template v-if="googleProfiles?.length" #actions>
      <Button
        type="button"
        size="sm"
        icon="i-lucide-plus"
        :label="t('SOCIAL_MEDIA.POSTS.NEW')"
        data-testid="new-publication"
        @click="openNew"
      />
    </template>
    <ListingState
      v-if="!googleProfiles"
      :is-loading="isFirstLoad"
      :error="loadError"
      @retry="reload"
    />
    <NoGoogleProfile v-else-if="!googleProfiles.length" />
    <template v-else>
      <div class="flex flex-wrap items-center justify-between gap-3">
        <ListingTabs
          v-model="view"
          class="max-w-full"
          :tabs="views"
          :label="t('SOCIAL_MEDIA.POSTS.VIEW.LABEL')"
        />
        <Select
          v-if="isLive && googleProfiles.length > 1"
          v-model="profileId"
          :options="profileOptions"
          :aria-label="t('GOOGLE_BUSINESS.POSTS.PROFILE')"
          class="max-w-full [&>select]:max-w-full"
          data-testid="google-profile"
        />
      </div>

      <template v-if="isLive">
        <PublicationRows
          v-if="goingOut.length"
          :publications="goingOut"
          :timezone="timezone"
          @open="details.open($event)"
        />
        <ListingState
          v-if="isLoadingPosts || postsError"
          :is-loading="isLoadingPosts"
          :error="postsError"
          @retry="reloadPosts"
        />
        <template v-else>
          <p class="mb-0 text-xs text-n-slate-11">
            {{ t('GOOGLE_BUSINESS.POSTS.LIVE_NOTE') }}
          </p>
          <GooglePostCard
            v-for="post in posts"
            :key="post.name"
            :post="post"
            :timezone="timezone"
          />
          <p
            v-if="!posts.length"
            class="py-10 mb-0 text-sm text-center text-n-slate-11"
          >
            {{ t('GOOGLE_BUSINESS.POSTS.EMPTY') }}
          </p>
          <Button
            v-if="hasMorePosts"
            type="button"
            size="sm"
            variant="faded"
            color="slate"
            class="self-center shrink-0"
            :label="t('SOCIAL_MEDIA.POSTS.LOAD_MORE')"
            :is-loading="isLoadingMorePosts"
            :disabled="isLoadingMorePosts"
            data-testid="more-google-posts"
            @click="loadMorePosts"
          />
        </template>
      </template>
      <PublicationList
        v-else
        :publications="publications"
        :timezone="timezone"
        :view="view"
        :is-loading="isFirstLoad"
        :error="loadError"
        :has-more="hasMore"
        :is-loading-more="isLoadingMore"
        @open="details.open($event)"
        @retry="reloadPublications"
        @more="loadMore"
      />
    </template>
    <PublicationDetails ref="details" :timezone="timezone" @changed="reload" />
  </CrmPageLayout>
</template>
