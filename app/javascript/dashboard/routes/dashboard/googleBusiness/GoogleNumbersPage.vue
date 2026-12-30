<script setup>
// Google Business > Números: how many people saw a profile and what they did.
import { useI18n } from 'vue-i18n';
import GoogleProfileShell from './components/GoogleProfileShell.vue';
import ProfileKeywords from './components/ProfileKeywords.vue';
import ProfileNumbers from './components/ProfileNumbers.vue';
import { GOOGLE_NUMBERS_ROUTE } from './googleBusiness.routes';

const { t } = useI18n();
</script>

<template>
  <GoogleProfileShell
    v-slot="{ profileId }"
    :title="t('GOOGLE_BUSINESS.NUMBERS.TITLE')"
    :description="t('GOOGLE_BUSINESS.NUMBERS.DESCRIPTION')"
    :route-name="GOOGLE_NUMBERS_ROUTE"
  >
    <div :key="profileId" class="flex flex-col min-w-0 gap-4">
      <ProfileNumbers :profile-id="profileId" />
      <ProfileKeywords :profile-id="profileId" />
    </div>
  </GoogleProfileShell>
</template>
