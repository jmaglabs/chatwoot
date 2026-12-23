<script setup>
import { useStoreGetters, useStore } from 'dashboard/composables/store';
import { computed, nextTick, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useBranding } from 'shared/composables/useBranding';
import { useAccount } from 'dashboard/composables/useAccount';
import {
  usePageCommands,
  recordCommands,
} from 'dashboard/modules/command-bar/composables/usePageCommands';
import { frontendURL } from 'dashboard/helper/URLHelper';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { picoSearch } from '@chatwoot/pico-search';
import CrmAiAPI from 'dashboard/api/crmAi';
import MetaCapiAPI from 'dashboard/api/metaCapi';
import GoogleAdsAPI from 'dashboard/api/googleAds';
import IntegrationItem from './IntegrationItem.vue';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import {
  INTEGRATION_GROUPS,
  adsCredentials,
  credentialItems,
  credentialRoute,
  sharedGroup,
} from './credentials';

// Integrações, grouped by kind: the keys of the account (IA, Voz, Pesquisa na
// web, Anúncios), each with its status and its own page, then the other
// integrations. The address can open on a group (#ai, #voice, #web_search,
// #ads), as the other pages do when they send the admin here. The credentials of an inbox stay in
// the inbox; a note at the end points there.
const store = useStore();
const getters = useStoreGetters();
const { replaceInstallationName } = useBranding();

const searchQuery = ref('');
const uiFlags = getters['integrations/getUIFlags'];

const integrationList = computed(
  () => getters['integrations/getAppIntegrations'].value
);

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountId, accountScopedRoute, isModuleOn } = useAccount();

// The CRM AI settings, only for the status of each key. Without the AI module
// (or when they fail to load) the key groups stay out, except Serper.dev,
// which the team also uses.
const aiSettings = ref(null);

const loadAiSettings = async () => {
  if (isModuleOn && !isModuleOn(FEATURE_FLAGS.AI_AGENTS)) return;
  try {
    const { data } = await CrmAiAPI.getSettings();
    aiSettings.value = data;
  } catch (_) {
    aiSettings.value = null;
  }
};

// The ads connections: the Meta token and, with the Ads module, the Google
// Ads login. Each one stays out when it fails to load.
const adsData = ref(adsCredentials());

const settingsOrNull = async request => {
  try {
    const { data } = await request();
    return data;
  } catch (_) {
    return null;
  }
};

const loadAdsSettings = async () => {
  const googleOn = !isModuleOn || isModuleOn(FEATURE_FLAGS.CRM_ADS);
  const [meta, google] = await Promise.all([
    settingsOrNull(() => MetaCapiAPI.getSettings()),
    googleOn ? settingsOrNull(() => GoogleAdsAPI.getSettings()) : null,
  ]);
  adsData.value = adsCredentials({ meta, google });
};

const STATES = {
  configured: { label: 'CONFIGURED', color: 'teal' },
  off: { label: 'OFF', color: 'amber' },
  refused: { label: 'REFUSED', color: 'ruby' },
  missing: { label: 'MISSING', color: 'slate' },
};
const GROUP_KEYS = {
  ai: 'AI',
  voice: 'VOICE',
  web_search: 'WEB_SEARCH',
  ads: 'ADS',
};

// A service with a text of its own (it serves more than one group).
const SERVICE_TEXTS = { openrouter: 'OPENROUTER' };

const credentialCard = item => {
  const target = credentialRoute(item.group, item.id);
  const state = STATES[item.state];
  return {
    id: item.id,
    icon: item.icon,
    name: item.name,
    description: SERVICE_TEXTS[item.id]
      ? t(
          `INTEGRATION_SETTINGS.CREDENTIALS.SERVICES.${SERVICE_TEXTS[item.id]}.CARD`
        )
      : t(
          `INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.${GROUP_KEYS[item.group]}.CARD`,
          { provider: item.name }
        ),
    statusLabel: t(`INTEGRATION_SETTINGS.CREDENTIALS.STATE.${state.label}`),
    statusColor: state.color,
    to: accountScopedRoute(target.name, target.params),
  };
};

const serperCard = () => ({
  id: 'serper',
  icon: 'i-lucide-search',
  name: t('INTEGRATION_SETTINGS.SERPER.NAME'),
  description: t('INTEGRATION_SETTINGS.SERPER.DESCRIPTION'),
  to: accountScopedRoute('settings_integrations_serper'),
});

const keyCards = groupId => {
  if (groupId === 'ads') {
    return credentialItems(adsData.value, 'ads').map(credentialCard);
  }
  if (!aiSettings.value) {
    return groupId === 'web_search' ? [serperCard()] : [];
  }
  // One card per key: a shared key only in its main group.
  return credentialItems(aiSettings.value, groupId)
    .filter(item => !sharedGroup(groupId, item.id))
    .map(item =>
      item.id === 'serper'
        ? { ...credentialCard(item), ...serperCard() }
        : credentialCard(item)
    );
};

const otherCards = computed(() => [
  {
    id: 'api_mcp',
    icon: 'i-lucide-bot',
    name: t('INTEGRATION_SETTINGS.API_MCP.NAME'),
    description: t('INTEGRATION_SETTINGS.API_MCP.DESCRIPTION'),
    to: accountScopedRoute('settings_integrations_api_mcp'),
  },
  ...integrationList.value,
]);

const GROUP_TITLES = {
  ai: 'INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.AI.TITLE',
  voice: 'INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.VOICE.TITLE',
  web_search: 'INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.WEB_SEARCH.TITLE',
  ads: 'INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.ADS.TITLE',
  other: 'INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.OTHER.TITLE',
};

const groups = computed(() =>
  INTEGRATION_GROUPS.map(id => ({
    id,
    title: t(GROUP_TITLES[id]),
    items: id === 'other' ? otherCards.value : keyCards(id),
  }))
);

const visibleGroups = computed(() => {
  const query = searchQuery.value.trim();
  return groups.value
    .map(group => ({
      ...group,
      items: query
        ? picoSearch(group.items, query, ['name', 'description'])
        : group.items,
    }))
    .filter(group => group.items.length);
});

const scrollToGroup = async () => {
  const id = String(route?.hash || '').replace('#', '');
  if (!INTEGRATION_GROUPS.includes(id)) return;
  await nextTick();
  document
    .getElementById(`integrations-group-${id}`)
    ?.scrollIntoView?.({ block: 'start' });
};

onMounted(async () => {
  store.dispatch('integrations/get');
  await Promise.all([loadAiSettings(), loadAdsSettings()]);
  scrollToGroup();
});

usePageCommands(() =>
  recordCommands({
    id: 'configure_integration',
    title: t('INTEGRATION_APPS.CONFIGURE'),
    icon: 'i-lucide-settings-2',
    records: integrationList.value,
    label: integration => integration.name,
    run: integration =>
      router.push(
        frontendURL(
          `accounts/${accountId.value}/settings/integrations/${integration.id}`
        )
      ),
  })
);
</script>

<template>
  <SettingsLayout
    :is-loading="uiFlags.isFetching"
    :loading-message="$t('INTEGRATION_SETTINGS.LOADING')"
  >
    <template #header>
      <BaseSettingsHeader
        v-model:search-query="searchQuery"
        :title="$t('INTEGRATION_SETTINGS.HEADER')"
        :description="
          replaceInstallationName($t('INTEGRATION_SETTINGS.DESCRIPTION'))
        "
        :link-text="$t('INTEGRATION_SETTINGS.LEARN_MORE')"
        :search-placeholder="$t('INTEGRATION_SETTINGS.SEARCH_PLACEHOLDER')"
        feature-name="integrations"
      />
    </template>
    <template #body>
      <div class="flex-grow flex-shrink overflow-auto">
        <span
          v-if="!visibleGroups.length && searchQuery"
          class="flex-1 flex items-center justify-center py-20 text-center text-body-main !text-base text-n-slate-11"
        >
          {{ $t('INTEGRATION_SETTINGS.NO_RESULTS') }}
        </span>
        <div v-else class="flex flex-col gap-8 pb-10 min-w-0">
          <section
            v-for="group in visibleGroups"
            :id="`integrations-group-${group.id}`"
            :key="group.id"
            class="flex flex-col gap-3 min-w-0 scroll-mt-4"
            :data-testid="`integrations-group-${group.id}`"
          >
            <h2 class="mb-0 text-heading-2 text-n-slate-12 break-words">
              {{ group.title }}
            </h2>
            <div class="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4">
              <IntegrationItem
                v-for="item in group.items"
                :id="item.id"
                :key="item.id"
                :name="item.name"
                :description="item.description"
                :enabled="item.enabled"
                :icon="item.icon"
                :to="item.to"
                :status-label="item.statusLabel"
                :status-color="item.statusColor"
              />
            </div>
          </section>
          <p
            v-if="!searchQuery"
            class="px-4 py-3 mb-0 rounded-xl text-body-main text-n-slate-12 bg-n-alpha-1 dark:bg-n-solid-1 break-words"
            data-testid="integrations-inbox-note"
          >
            {{ $t('INTEGRATION_SETTINGS.CREDENTIALS.INBOX_NOTE') }}
            <router-link
              :to="accountScopedRoute('settings_inbox_list')"
              class="font-medium underline"
              data-testid="integrations-inbox-link"
            >
              {{ $t('INTEGRATION_SETTINGS.CREDENTIALS.INBOX_LINK') }}
            </router-link>
          </p>
        </div>
      </div>
    </template>
  </SettingsLayout>
</template>
