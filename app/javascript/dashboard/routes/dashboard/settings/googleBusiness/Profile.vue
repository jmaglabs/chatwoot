<script setup>
// One Google Business profile, which is one connection of the account, with
// everything of it in tabs (?tab=).
import { computed, onActivated, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import NextButton from 'dashboard/components-next/button/Button.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import AiReplies from './components/AiReplies.vue';
import ConnectionTab from './components/ConnectionTab.vue';
import LoadState from './components/LoadState.vue';
import Notice from './components/Notice.vue';
import OldReviewsTab from './components/OldReviewsTab.vue';
import ProfileTabs from './components/ProfileTabs.vue';
import { PROFILE_TABS, profileProblem } from './helpers';
import { useGoogleConnections } from './useGoogleConnections';
import { useLoginResult } from './useLoginResult';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();

// Another profile is another page (SettingsWrapper), and this one stays the
// same while the address already is of the next page.
const profileId = Number(route.params.profileId);

const { settings, connections, loadFailed, load } = useGoogleConnections();
const result = useLoginResult(() => ({ tab: 'connection' }));

const connection = computed(() =>
  connections.value.find(({ profiles }) =>
    profiles.some(({ id }) => id === profileId)
  )
);
const profile = computed(() =>
  connection.value?.profiles.find(({ id }) => id === profileId)
);
const tab = computed(() =>
  PROFILE_TABS.includes(route.query.tab) ? route.query.tab : PROFILE_TABS[0]
);
const problem = computed(() =>
  profile.value ? profileProblem(t, connection.value, profile.value) : ''
);
const resultText = computed(() =>
  result.value === 'connected'
    ? t('GOOGLE_BUSINESS.RESULTS.reconnected')
    : t(`GOOGLE_BUSINESS.RESULTS.${result.value}`)
);
const connectionsPage = computed(() =>
  accountScopedRoute('settings_inbox_list')
);

onMounted(load);
// The page is kept alive: the connection may have changed.
onActivated(load);
</script>

<template>
  <SettingsLayout>
    <template #header>
      <div class="flex flex-col w-full min-w-0">
        <BaseSettingsHeader
          :title="profile?.title || t('GOOGLE_BUSINESS.TITLE')"
          :description="profile?.address || ''"
          :back-button-label="t('GOOGLE_BUSINESS.BACK')"
          :back-url="connectionsPage"
        >
          <template v-if="profile" #actions>
            <router-link
              :to="
                accountScopedRoute(
                  'google_business_reviews',
                  {},
                  { profile: profile.id }
                )
              "
            >
              <NextButton
                :label="t('GOOGLE_BUSINESS.ROW.REVIEWS')"
                icon="i-lucide-star"
                slate
                faded
                sm
                data-testid="google-business-reviews"
              />
            </router-link>
          </template>
        </BaseSettingsHeader>
        <ProfileTabs v-if="profile" :active="tab" />
      </div>
    </template>
    <template #body>
      <div class="flex flex-col max-w-3xl min-w-0 gap-6 pb-10">
        <Notice
          v-if="result"
          :tone="result === 'connected' ? 'teal' : 'amber'"
          data-testid="google-business-result"
        >
          {{ resultText }}
        </Notice>
        <LoadState v-if="!settings" :failed="loadFailed" @retry="load" />
        <div
          v-else-if="!profile"
          class="flex flex-col items-start min-w-0 gap-3"
          data-testid="google-business-gone"
        >
          <p class="mb-0 break-words text-body-main text-n-slate-11">
            {{ t('GOOGLE_BUSINESS.GONE') }}
          </p>
          <NextButton
            :label="t('GOOGLE_BUSINESS.SEE_CONNECTIONS')"
            slate
            faded
            @click="router.push(connectionsPage)"
          />
        </div>
        <template v-else>
          <Notice v-if="problem" data-testid="google-business-problem">
            {{ problem }}
          </Notice>
          <!-- Kept while another tab is open: it has what is being written. -->
          <AiReplies
            v-show="tab === 'ai'"
            :profile="profile"
            :ai-problem="settings.ai_problem"
            @saved="settings = $event"
          />
          <OldReviewsTab v-if="tab === 'old_reviews'" :profile="profile" />
          <ConnectionTab
            v-if="tab === 'connection'"
            :connection="connection"
            :profile="profile"
            :configured="settings.configured"
            @removed="router.push(connectionsPage)"
          />
        </template>
      </div>
    </template>
  </SettingsLayout>
</template>
