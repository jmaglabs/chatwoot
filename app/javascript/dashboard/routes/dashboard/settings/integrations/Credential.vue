<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmAiAPI from 'dashboard/api/crmAi';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import ProviderKeyCard from '../crmAi/ProviderKeyCard.vue';
import VoiceKeyCard from '../crmAi/VoiceKeyCard.vue';
import WebSearchKeyCard from '../crmAi/WebSearchKeyCard.vue';
import { AI_SETTINGS_ROUTE } from '../../crm/aiAgents/helpers';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import MetaTokenCard from './MetaTokenCard.vue';
import GoogleLoginCard from './GoogleLoginCard.vue';
import {
  ADS_PAGES,
  credentialGroup,
  findCredential,
  serviceName,
  sharedGroup,
} from './credentials';

// Integrações > one key of the account (an AI provider, a voice service or a
// web search service; OpenRouter, one key for its models, images, audios and
// voices, has its page in IA and uses the voice key card): the key form, Testar conexão, Trocar, Remover and who
// uses it, with the same cards and endpoints the AI settings had. This is the
// only place to manage these keys; the other pages show the status and link
// here. Serper.dev keeps its own page (Serper.vue). The ads connections (the
// Meta token and the Google Ads login) have their own cards, which load what
// they need.
const props = defineProps({
  group: { type: String, required: true },
  service: { type: String, required: true },
});
const { t } = useI18n();
const { accountScopedRoute, isModuleOn } = useAccount();

const isLoading = ref(true);
const loadFailed = ref(false);
const data = ref(null);

const isAds = computed(() => props.group === 'ads');
// A key of more than one group (OpenRouter) has one page, in its main group.
const pageGroup = computed(
  () => sharedGroup(props.group, props.service) || props.group
);
const isOpenrouter = computed(
  () => pageGroup.value === 'ai' && props.service === 'openrouter'
);
// Google Ads exists only with the Ads module, as its own page.
const adsServiceOn = computed(() => {
  if (!ADS_PAGES[props.service]) return false;
  if (props.service !== 'google_ads' || !isModuleOn) return true;
  return isModuleOn(FEATURE_FLAGS.CRM_ADS);
});
const knownGroup = computed(() => Boolean(credentialGroup(pageGroup.value)));
const provider = computed(() =>
  findCredential(data.value, pageGroup.value, props.service)
);
const name = computed(() => serviceName(props.service));
const encryptionMissing = computed(
  () => data.value?.settings?.encryption_available === false
);
const role = computed(() => {
  const settings = data.value?.settings || {};
  if (settings.web_search_provider === props.service) return 'main';
  if (settings.web_search_fallback_provider === props.service)
    return 'fallback';
  return '';
});

const GROUP_KEYS = {
  ai: 'AI',
  voice: 'VOICE',
  web_search: 'WEB_SEARCH',
  ads: 'ADS',
};
const groupKey = computed(() => GROUP_KEYS[pageGroup.value] || 'AI');
const description = computed(() =>
  isOpenrouter.value
    ? t('INTEGRATION_SETTINGS.CREDENTIALS.SERVICES.OPENROUTER.PAGE')
    : t(`INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.${groupKey.value}.PAGE`, {
        provider: name.value,
      })
);
// Where the settings that are not the key live (the agents choose the rest).
const SETTINGS_TABS = { ai: 'agents', voice: 'voice', web_search: 'web' };
const settingsLink = computed(() =>
  isAds.value
    ? accountScopedRoute(ADS_PAGES[props.service])
    : accountScopedRoute(
        AI_SETTINGS_ROUTE,
        {},
        {
          tab: SETTINGS_TABS[pageGroup.value],
        }
      )
);

const applySettings = next => {
  data.value = next || {};
};

const load = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const response = await CrmAiAPI.getSettings();
    applySettings(response.data);
  } catch (_) {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
};

onMounted(() => {
  if (isAds.value) {
    isLoading.value = false;
    return;
  }
  load();
});
</script>

<template>
  <SettingsLayout>
    <template #header>
      <BaseSettingsHeader
        :title="name"
        :description="description"
        :back-button-label="t('INTEGRATION_SETTINGS.HEADER')"
      />
    </template>
    <template #body>
      <div
        class="flex flex-col gap-4 max-w-3xl pb-10 min-w-0"
        data-testid="credential-page"
        :data-group="group"
        :data-service="service"
      >
        <template v-if="isAds">
          <p
            v-if="!adsServiceOn"
            role="alert"
            class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
            data-testid="credential-unknown"
          >
            {{ t('INTEGRATION_SETTINGS.CREDENTIALS.UNKNOWN') }}
          </p>
          <template v-else>
            <MetaTokenCard v-if="service === 'meta'" />
            <GoogleLoginCard v-else />
            <p
              class="mb-0 text-body-main text-n-slate-11 break-words"
              data-testid="credential-settings-note"
            >
              {{
                t('INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.ADS.REST', {
                  provider: name,
                })
              }}
              <router-link
                :to="settingsLink"
                class="font-medium underline"
                data-testid="credential-settings-link"
              >
                {{
                  t('INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.ADS.REST_LINK', {
                    provider: name,
                  })
                }}
              </router-link>
            </p>
          </template>
        </template>

        <div
          v-else-if="isLoading"
          class="flex items-center gap-2 text-n-slate-11 text-body-main"
          data-testid="credential-loading"
        >
          <Spinner />
          {{ t('INTEGRATION_SETTINGS.CREDENTIALS.LOADING') }}
        </div>

        <div
          v-else-if="loadFailed"
          role="alert"
          class="flex flex-wrap items-center justify-between gap-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main"
          data-testid="credential-load-error"
        >
          <span class="min-w-0 break-words">
            {{ t('INTEGRATION_SETTINGS.CREDENTIALS.LOAD_ERROR') }}
          </span>
          <NextButton
            data-testid="credential-retry"
            :label="t('INTEGRATION_SETTINGS.SERPER.RETRY')"
            slate
            faded
            sm
            @click="load"
          />
        </div>

        <p
          v-else-if="!knownGroup || !provider"
          role="alert"
          class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
          data-testid="credential-unknown"
        >
          {{ t('INTEGRATION_SETTINGS.CREDENTIALS.UNKNOWN') }}
        </p>

        <template v-else>
          <p
            v-if="encryptionMissing"
            role="alert"
            class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
            data-testid="credential-encryption"
          >
            {{ t('CRM_AI.PROVIDER.ENCRYPTION_MISSING') }}
          </p>
          <section
            class="flex flex-col rounded-xl outline outline-1 -outline-offset-1 outline-n-weak min-w-0"
          >
            <ul class="flex flex-col m-0 list-none">
              <VoiceKeyCard
                v-if="isOpenrouter"
                :provider="provider"
                :encryption-missing="encryptionMissing"
                everywhere
                @updated="applySettings"
              />
              <ProviderKeyCard
                v-else-if="pageGroup === 'ai'"
                :provider="provider"
                :encryption-missing="encryptionMissing"
                @updated="applySettings"
              />
              <VoiceKeyCard
                v-else-if="pageGroup === 'voice'"
                :provider="provider"
                :encryption-missing="encryptionMissing"
                @updated="applySettings"
              />
              <WebSearchKeyCard
                v-else
                :provider="provider"
                :role="role"
                :encryption-missing="encryptionMissing"
                on-integrations-page
                @updated="applySettings"
              />
            </ul>
          </section>
          <p
            class="mb-0 text-body-main text-n-slate-11 break-words"
            data-testid="credential-settings-note"
          >
            {{ t(`INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.${groupKey}.REST`) }}
            <router-link
              :to="settingsLink"
              class="font-medium underline"
              data-testid="credential-settings-link"
            >
              {{
                t(
                  `INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.${groupKey}.REST_LINK`
                )
              }}
            </router-link>
          </p>
        </template>
      </div>
    </template>
  </SettingsLayout>
</template>
