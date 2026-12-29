<script setup>
// Conexões > Google Business: the login with Google and the business profiles
// this account uses.
import { onActivated, onDeactivated, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import AiReplies from './components/AiReplies.vue';
import LoginCard from './components/LoginCard.vue';
import ProfilePicker from './components/ProfilePicker.vue';

// How the visit to Google ended (GoogleBusiness::CallbacksController).
const RESULTS = [
  'connected',
  'denied',
  'permission_missing',
  'incomplete',
  'failed',
  'not_allowed',
];

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const isLoading = ref(true);
const loadFailed = ref(false);
const settings = ref(null);
const result = ref(
  RESULTS.includes(route.query.result) ? route.query.result : ''
);

async function load() {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await GoogleBusinessAPI.getSettings();
    settings.value = data;
  } catch {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
}

// Without the loading state: what is on the screen stays there meanwhile.
async function refresh() {
  try {
    const { data } = await GoogleBusinessAPI.getSettings();
    settings.value = data;
  } catch {
    // The page keeps what it had.
  }
}

const onDisconnected = data => {
  settings.value = data;
  result.value = '';
};

onMounted(() => {
  // A reload must not tell the result again.
  if (route.query.result) router.replace({ query: {} });
  load();
});
// The page is kept alive: on the next visit the result is old news and the
// connection may have changed.
onActivated(() => {
  if (settings.value) refresh();
});
onDeactivated(() => {
  result.value = '';
});
</script>

<template>
  <SettingsLayout>
    <template #header>
      <BaseSettingsHeader
        :title="t('GOOGLE_BUSINESS.TITLE')"
        :description="t('GOOGLE_BUSINESS.DESCRIPTION')"
        :back-button-label="t('GOOGLE_BUSINESS.BACK')"
        :back-url="accountScopedRoute('settings_inbox_list')"
      />
    </template>
    <template #body>
      <div class="flex flex-col max-w-3xl gap-6 pb-10">
        <p
          v-if="result"
          role="status"
          class="px-4 py-3 mb-0 break-words rounded-xl text-body-main"
          :class="
            result === 'connected'
              ? 'bg-n-teal-3 text-n-teal-12'
              : 'bg-n-amber-3 text-n-amber-12'
          "
          data-testid="google-business-result"
        >
          {{ t(`GOOGLE_BUSINESS.RESULTS.${result}`) }}
        </p>

        <div
          v-if="isLoading"
          class="flex items-center gap-2 text-n-slate-11 text-body-main"
        >
          <Spinner />
          {{ t('GOOGLE_BUSINESS.LOADING') }}
        </div>

        <div
          v-else-if="loadFailed"
          role="alert"
          class="flex flex-wrap items-center justify-between gap-3 px-4 py-3 rounded-xl bg-n-ruby-3 text-n-ruby-12 text-body-main"
        >
          <span class="min-w-0 break-words">
            {{ t('GOOGLE_BUSINESS.LOAD_ERROR') }}
          </span>
          <NextButton
            data-testid="google-business-retry"
            :label="t('GOOGLE_BUSINESS.RETRY')"
            slate
            faded
            sm
            @click="load"
          />
        </div>

        <template v-else>
          <LoginCard :settings="settings" @disconnected="onDisconnected" />
          <ProfilePicker
            v-if="settings.connected"
            :settings="settings"
            @saved="settings = $event"
            @failed="refresh"
          />
          <AiReplies
            v-if="settings.connected && settings.profiles.length"
            :settings="settings"
            @saved="settings = $event"
          />
        </template>
      </div>
    </template>
  </SettingsLayout>
</template>
