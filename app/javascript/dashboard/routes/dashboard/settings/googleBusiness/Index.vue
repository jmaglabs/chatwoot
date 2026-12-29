<script setup>
// Nova conexão > Google Business: enters with Google and adds profiles to the
// account. The ones that are there stay. ?login= is the login to choose from.
import { computed, onActivated, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import LoadState from './components/LoadState.vue';
import LoginList from './components/LoginList.vue';
import Notice from './components/Notice.vue';
import ProfilePicker from './components/ProfilePicker.vue';
import { isRefused } from './helpers';
import { useGoogleConnections } from './useGoogleConnections';
import { useLoginResult } from './useLoginResult';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const { settings, connections, loadFailed, load } = useGoogleConnections();
const result = useLoginResult(({ login }) => (login ? { login } : {}));

const chosenLogin = computed(() =>
  connections.value.find(
    connection =>
      connection.id === Number(route.query.login) && !isRefused(connection)
  )
);
const choose = id => router.push({ query: { login: id } });
const closePicker = () => router.push({ query: {} });

// One profile: straight to its settings.
const onAdded = (data, locationNames) => {
  settings.value = data;
  const [added, ...others] = data.connections
    .flatMap(({ profiles }) => profiles)
    .filter(profile => locationNames.includes(profile.location_name));
  router.push(
    added && !others.length
      ? accountScopedRoute('google_business_profile', { profileId: added.id })
      : accountScopedRoute('settings_inbox_list')
  );
};

onMounted(load);
// The page is kept alive: the connections may have changed.
onActivated(load);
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
        <Notice
          v-if="result"
          :tone="result === 'connected' ? 'teal' : 'amber'"
          data-testid="google-business-result"
        >
          {{ t(`GOOGLE_BUSINESS.RESULTS.${result}`) }}
        </Notice>
        <LoadState v-if="!settings" :failed="loadFailed" @retry="load" />
        <ProfilePicker
          v-else-if="chosenLogin"
          :key="chosenLogin.id"
          :connection="chosenLogin"
          @added="onAdded"
          @cancel="closePicker"
          @failed="load"
        />
        <LoginList
          v-else
          :settings="settings"
          @choose="choose"
          @removed="settings = $event"
        />
      </div>
    </template>
  </SettingsLayout>
</template>
