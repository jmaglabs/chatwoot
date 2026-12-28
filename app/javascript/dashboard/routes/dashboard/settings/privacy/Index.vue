<script setup>
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import RequestsSection from './RequestsSection.vue';
import AnonymizationsSection from './AnonymizationsSection.vue';
import RetentionSection from './RetentionSection.vue';

// Configurações > Privacidade (LGPD). Administrators only (route meta).
const { t } = useI18n();
const { accountScopedRoute } = useAccount();

// One line for each kind of request (Art. 18), in the order of the law.
const HOWTO_KEYS = [
  'CONFIRMATION',
  'ACCESS',
  'CORRECTION',
  'ANONYMIZATION',
  'DELETION',
  'SHARING',
  'REVOCATION',
];

const OUTSIDE_KEYS = [
  'TWILIO',
  'WHATSAPP',
  'INSTAGRAM',
  'EMAIL',
  'AI',
  'WEBHOOKS',
  'BACKUPS',
];
</script>

<template>
  <SettingsLayout>
    <template #header>
      <BaseSettingsHeader
        :title="t('LGPD.TITLE')"
        :description="t('LGPD.DESCRIPTION')"
      />
    </template>
    <template #body>
      <div class="flex max-w-3xl flex-col gap-6 pb-10">
        <RequestsSection />
        <section
          class="flex flex-col gap-3 rounded-xl p-4 outline outline-1 -outline-offset-1 outline-n-weak"
          data-testid="lgpd-howto"
        >
          <h3 class="mb-0 text-heading-2 text-n-slate-12">
            {{ t('LGPD.HOWTO.TITLE') }}
          </h3>
          <ul
            class="m-0 flex list-disc flex-col gap-1 ps-4 text-body-main text-n-slate-11"
          >
            <li v-for="key in HOWTO_KEYS" :key="key">
              {{ t(`LGPD.HOWTO.${key}`) }}
            </li>
          </ul>
          <router-link
            :to="
              accountScopedRoute('settings_data_imports', {}, { tab: 'export' })
            "
            class="text-body-main text-n-blue-11"
            data-testid="lgpd-exports-link"
          >
            {{ t('LGPD.HOWTO.EXPORTS_LINK') }}
          </router-link>
        </section>
        <AnonymizationsSection />
        <RetentionSection />
        <section
          class="flex flex-col gap-3 rounded-xl bg-n-alpha-1 p-4"
          data-testid="lgpd-outside"
        >
          <h3 class="mb-0 text-heading-2 text-n-slate-12">
            {{ t('LGPD.OUTSIDE.TITLE') }}
          </h3>
          <p class="mb-0 text-body-main text-n-slate-11">
            {{ t('LGPD.OUTSIDE.DESCRIPTION') }}
          </p>
          <ul
            class="m-0 flex list-disc flex-col gap-1 ps-4 text-body-main text-n-slate-11"
          >
            <li v-for="key in OUTSIDE_KEYS" :key="key">
              {{ t(`LGPD.OUTSIDE.${key}`) }}
            </li>
          </ul>
        </section>
      </div>
    </template>
  </SettingsLayout>
</template>
