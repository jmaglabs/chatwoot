<script setup>
// Google Business > Fotos: the photos the business put in a profile.
import { useI18n } from 'vue-i18n';
import GoogleProfileShell from './components/GoogleProfileShell.vue';
import ProfilePhotos from './components/ProfilePhotos.vue';
import { GOOGLE_PHOTOS_ROUTE } from './googleBusiness.routes';

const { t } = useI18n();
</script>

<template>
  <GoogleProfileShell
    v-slot="{ profileId }"
    :title="t('GOOGLE_BUSINESS.PHOTOS.TITLE')"
    :description="t('GOOGLE_BUSINESS.PHOTOS.DESCRIPTION')"
    :route-name="GOOGLE_PHOTOS_ROUTE"
  >
    <ProfilePhotos :key="profileId" :profile-id="profileId" />
  </GoogleProfileShell>
</template>
