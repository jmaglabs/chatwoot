<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmAiAPI from 'dashboard/api/crmAi';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AccountAiChain from './AccountAiChain.vue';
import AgentlessAi from './AgentlessAi.vue';
import AgentDefaults from './AgentDefaults.vue';
import ContactMemorySettings from './ContactMemorySettings.vue';
import CredentialStatusList from '../integrations/CredentialStatusList.vue';
import VoiceSettings from './VoiceSettings.vue';
import WebSearchSettings from './WebSearchSettings.vue';
import { choiceProviders } from './helpers';

// Configurações da IA, one tab at a time (the page loads the settings once):
// general = the main AI of the account with its reserves, and whether each
// provider has a key (the keys are kept in Integrações, which this tab links to); agents = what new agents
// start with (they can change it), the language and tone of every agent and the
// memory of the contacts;
// team = that the Equipe de IA and the features without an agent follow the main AI;
// web = the web search with its services; voice = the voices of the audio
// replies.
const props = defineProps({
  // The initial setup shows only the keys.
  showAgentless: { type: Boolean, default: true },
  tab: { type: String, default: 'general' },
});
const emit = defineEmits(['updated']);
const { t } = useI18n();

const isLoading = ref(true);
const loadFailed = ref(false);
const settings = ref({});
const providerStatus = ref({ configured: false, providers: [] });
const accountAi = ref(null);
const webSearch = ref({ providers: [] });
const voice = ref({ providers: [] });

const encryptionMissing = computed(
  () => settings.value.encryption_available === false
);
const providersToChoose = computed(
  () =>
    choiceProviders({
      settings: settings.value,
      provider_status: providerStatus.value,
      account_ai: accountAi.value,
    }) || []
);
const showsTab = id => props.showAgentless && props.tab === id;
const showsKeys = computed(
  () => !props.showAgentless || props.tab === 'general'
);

// Every change answers with the whole page again (who uses each key, etc.).
const applySettings = data => {
  settings.value = data?.settings || {};
  providerStatus.value = {
    configured: false,
    providers: [],
    ...data?.provider_status,
  };
  accountAi.value = data?.account_ai || null;
  webSearch.value = { providers: [], ...data?.web_search };
  voice.value = { providers: [], ...data?.voice };
  emit('updated', data);
};

const load = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await CrmAiAPI.getSettings();
    applySettings(data);
  } catch (_) {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
};

onMounted(load);
</script>

<template>
  <div data-testid="crm-ai-provider" class="flex flex-col gap-6">
    <div
      v-if="isLoading"
      class="flex items-center gap-2 text-n-slate-11 text-body-main"
      data-testid="ai-provider-loading"
    >
      <Spinner />
      {{ t('CRM_AI.LOADING') }}
    </div>

    <div
      v-else-if="loadFailed"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main"
    >
      <span class="min-w-0 break-words">{{ t('CRM_AI.LOAD_ERROR') }}</span>
      <NextButton
        data-testid="ai-provider-retry"
        :label="t('CRM_AI.RETRY')"
        slate
        faded
        sm
        @click="load"
      />
    </div>

    <template v-else>
      <p
        v-if="encryptionMissing"
        role="alert"
        class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
        data-testid="ai-provider-encryption"
      >
        {{ t('CRM_AI.PROVIDER.ENCRYPTION_MISSING') }}
      </p>
      <AccountAiChain
        v-if="showsTab('general') && accountAi"
        :settings="settings"
        :providers="providerStatus.providers"
        :account-ai="accountAi"
        @updated="applySettings"
      />
      <section
        v-if="showsKeys"
        class="flex flex-col rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
        data-testid="ai-provider-keys"
      >
        <div class="flex flex-col gap-3 p-4">
          <div class="flex flex-col gap-1 min-w-0">
            <h3 class="text-heading-3 text-n-slate-12 mb-0 break-words">
              {{ t('CRM_AI.PROVIDER.TITLE') }}
            </h3>
            <p class="text-label-small text-n-slate-11 mb-0 break-words">
              {{ t('CRM_AI.PROVIDER.DESCRIPTION') }}
            </p>
          </div>
          <p
            v-if="!providerStatus.configured"
            role="status"
            class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0 break-words"
            data-testid="ai-provider-not-ready"
          >
            {{ t('CRM_AI.PROVIDER.NOT_READY') }}
          </p>
        </div>
        <CredentialStatusList
          class="border-t border-n-weak"
          group="ai"
          :data="{ provider_status: providerStatus }"
        />
      </section>
      <AgentDefaults
        v-if="showsTab('agents')"
        :settings="settings"
        :providers="providersToChoose"
        @updated="applySettings"
      />
      <ContactMemorySettings
        v-if="showsTab('agents')"
        :settings="settings"
        @updated="applySettings"
      />
      <AgentlessAi
        v-if="showsTab('team')"
        :settings="settings"
        :providers="providerStatus.providers"
      />
      <WebSearchSettings
        v-if="showsTab('web')"
        :settings="settings"
        :web-search="webSearch"
        @updated="applySettings"
      />
      <VoiceSettings v-if="showsTab('voice')" :voice="voice" />
    </template>
  </div>
</template>
