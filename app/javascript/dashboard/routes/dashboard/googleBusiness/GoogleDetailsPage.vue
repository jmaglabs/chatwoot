<script setup>
// Google Business > Perfil: name, contacts and hours of a profile.
import { useI18n } from 'vue-i18n';
import GoogleProfileShell from './components/GoogleProfileShell.vue';
import ProfileDetails from './components/ProfileDetails.vue';
import { GOOGLE_DETAILS_ROUTE } from './googleBusiness.routes';

const { t } = useI18n();
</script>

<template>
  <GoogleProfileShell
    v-slot="{ profileId }"
    :title="t('GOOGLE_BUSINESS.DETAILS.TITLE')"
    :description="t('GOOGLE_BUSINESS.DETAILS.DESCRIPTION')"
    :route-name="GOOGLE_DETAILS_ROUTE"
  >
    <ProfileDetails :key="profileId" :profile-id="profileId" />
  </GoogleProfileShell>
</template>
