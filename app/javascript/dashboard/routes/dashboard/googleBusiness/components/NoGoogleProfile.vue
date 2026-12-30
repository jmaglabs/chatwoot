<script setup>
// The posts need a profile: the way to connect one.
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';

import Button from 'dashboard/components-next/button/Button.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';

const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();
</script>

<template>
  <CrmEmptyState
    icon="i-lucide-store"
    :title="t('GOOGLE_BUSINESS.POSTS.NO_PROFILE.TITLE')"
    :hint="t('GOOGLE_BUSINESS.POSTS.NO_PROFILE.HINT')"
    data-testid="google-posts-no-profile"
  >
    <Button
      type="button"
      size="sm"
      :label="t('GOOGLE_BUSINESS.POSTS.NO_PROFILE.ACTION')"
      @click="router.push(accountScopedRoute('google_business_settings'))"
    />
  </CrmEmptyState>
</template>
