<script setup>
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import Policy from 'dashboard/components/policy.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import { ROUTES } from 'dashboard/routes/dashboard/crm/funnels/helpers/constants';

// Shortcut from the leads page to the rules that mark them (administrators).
const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();
</script>

<template>
  <Policy :permissions="['administrator']">
    <Button
      :label="t('CRM_LEADS.RULES.LINK')"
      icon="i-lucide-settings-2"
      color="slate"
      size="sm"
      variant="ghost"
      data-testid="lead-rules-link"
      @click="router.push(accountScopedRoute(ROUTES.LEAD_RULES))"
    />
  </Policy>
</template>
