<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmAiAPI from 'dashboard/api/crmAi';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import WebSearchKeyCard from '../crmAi/WebSearchKeyCard.vue';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';

// Integrações > Serper.dev: the account's Serper key (Google results and Google
// Maps places), its monthly search limit and the searches of this month. One
// key per account, kept encrypted; the same key serves the team and the AI
// (Prospector and web search of the agents). This is the only place to manage
// it: Configurações da IA > Pesquisa na web only links here.
const PROVIDER = 'serper';
const { t } = useI18n();

const isLoading = ref(true);
const loadFailed = ref(false);
const settings = ref({});
const providers = ref([]);

const provider = computed(() =>
  providers.value.find(item => item.id === PROVIDER)
);
const encryptionMissing = computed(
  () => settings.value.encryption_available === false
);
const role = computed(() => {
  if (settings.value.web_search_provider === PROVIDER) return 'main';
  if (settings.value.web_search_fallback_provider === PROVIDER)
    return 'fallback';
  return '';
});

const applySettings = data => {
  settings.value = data?.settings || {};
  providers.value = data?.web_search?.providers || [];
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
  <SettingsLayout>
    <template #header>
      <BaseSettingsHeader
        :title="t('INTEGRATION_SETTINGS.SERPER.NAME')"
        :description="t('INTEGRATION_SETTINGS.SERPER.HEADER_DESCRIPTION')"
        :back-button-label="t('INTEGRATION_SETTINGS.HEADER')"
      />
    </template>
    <template #body>
      <div
        class="flex flex-col gap-4 max-w-3xl pb-10 min-w-0"
        data-testid="serper-integration"
      >
        <div
          v-if="isLoading"
          class="flex items-center gap-2 text-n-slate-11 text-body-main"
          data-testid="serper-loading"
        >
          <Spinner />
          {{ t('INTEGRATION_SETTINGS.SERPER.LOADING') }}
        </div>

        <div
          v-else-if="loadFailed || !provider"
          role="alert"
          class="flex flex-wrap items-center justify-between gap-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main"
          data-testid="serper-load-error"
        >
          <span class="min-w-0 break-words">
            {{ t('INTEGRATION_SETTINGS.SERPER.LOAD_ERROR') }}
          </span>
          <NextButton
            data-testid="serper-retry"
            :label="t('INTEGRATION_SETTINGS.SERPER.RETRY')"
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
            data-testid="serper-encryption"
          >
            {{ t('CRM_AI.PROVIDER.ENCRYPTION_MISSING') }}
          </p>
          <section
            class="flex flex-col rounded-xl outline outline-1 -outline-offset-1 outline-n-weak min-w-0"
          >
            <ul class="flex flex-col m-0 list-none">
              <WebSearchKeyCard
                :provider="provider"
                :role="role"
                :encryption-missing="encryptionMissing"
                on-integrations-page
                @updated="applySettings"
              />
            </ul>
          </section>
          <ul
            class="flex flex-col gap-1 m-0 ps-5 list-disc text-body-main text-n-slate-11 break-words"
            data-testid="serper-uses"
          >
            <li>{{ t('INTEGRATION_SETTINGS.SERPER.USES.TEAM') }}</li>
            <li>{{ t('INTEGRATION_SETTINGS.SERPER.USES.AI') }}</li>
            <li>{{ t('INTEGRATION_SETTINGS.SERPER.USES.LIMIT') }}</li>
          </ul>
        </template>
      </div>
    </template>
  </SettingsLayout>
</template>
