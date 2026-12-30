<script setup>
// The frame of the pages about one profile: which one, what is wrong with its
// login and, in the slot, what the page shows of it. The page starts again for
// another profile.
import { ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';

import Button from 'dashboard/components-next/button/Button.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import ScreenTabs from 'dashboard/components-next/screenTabs/ScreenTabs.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import CrmPageLayout from '../../crm/components/CrmPageLayout.vue';
import Notice from '../../settings/googleBusiness/components/Notice.vue';
import NoGoogleProfile from './NoGoogleProfile.vue';
import { useGoogleProfiles } from '../useGoogleProfiles';

const props = defineProps({
  title: { type: String, required: true },
  description: { type: String, required: true },
  // The name of the route of the page.
  routeName: { type: String, required: true },
});

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { profiles, profile, options, loadError, isPending, load, choose } =
  useGoogleProfiles();

// Brings back the name in the box when the person stays in the profile.
const boxKey = ref(0);
const change = async id => {
  if (!(await choose(id))) boxKey.value += 1;
};

watch(
  () => [route.name, route.params.accountId],
  ([name]) => name === props.routeName && load(),
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout :title="title" :description="description" stable-scrollbar>
    <template #tabs>
      <ScreenTabs group="google" />
    </template>
    <ListingState
      v-if="!profiles || (isPending && profile?.problem)"
      :is-loading="isPending"
      :error="loadError"
      @retry="load"
    />
    <NoGoogleProfile v-else-if="!profile" />
    <template v-else>
      <Select
        v-if="profiles.length > 1"
        :key="boxKey"
        :model-value="profile.id"
        :options="options"
        :aria-label="t('GOOGLE_BUSINESS.POSTS.PROFILE')"
        class="max-w-full [&>select]:max-w-full"
        data-testid="google-profile"
        @update:model-value="change"
      />
      <div
        v-if="profile.problem"
        class="flex flex-col items-start gap-3"
        data-testid="google-profile-problem"
      >
        <Notice tone="ruby" class="w-full">{{ profile.problem }}</Notice>
        <Button
          type="button"
          size="sm"
          :label="t('GOOGLE_BUSINESS.POSTS.NO_PROFILE.ACTION')"
          @click="router.push(accountScopedRoute('google_business_settings'))"
        />
      </div>
      <slot v-else :profile-id="profile.id" />
    </template>
  </CrmPageLayout>
</template>
