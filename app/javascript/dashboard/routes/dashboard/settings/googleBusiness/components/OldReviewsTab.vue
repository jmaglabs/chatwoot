<script setup>
// The reviews of this profile from before the AI: prepares the answers.
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import OldReviews from '../../../googleBusiness/components/OldReviews.vue';
import Section from './Section.vue';

defineProps({
  profile: { type: Object, required: true },
});

const { t } = useI18n();
const oldReviews = ref(null);
</script>

<template>
  <Section
    :title="t('GOOGLE_BUSINESS.REVIEWS.OLD.TITLE')"
    :description="t('GOOGLE_BUSINESS.REVIEWS.OLD.TAB_DESCRIPTION')"
    data-testid="google-business-old-reviews"
  >
    <OldReviews
      ref="oldReviews"
      :profile-id="String(profile.id)"
      :profile-title="profile.title"
      own-run-only
    />
    <div>
      <NextButton
        :label="t('GOOGLE_BUSINESS.REVIEWS.OLD.ACTION')"
        icon="i-lucide-sparkles"
        slate
        faded
        data-testid="google-business-old-open"
        @click="oldReviews?.open()"
      />
    </div>
  </Section>
</template>
