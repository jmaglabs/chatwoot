<script setup>
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import NextButton from 'dashboard/components-next/button/Button.vue';
import { inboxConfigurationRoute } from './helpers';

// Error text under the Flow editor. When Meta refused the inbox access token
// (inboxId set), it also offers the shortcut to the inbox Configuration, where
// the user pastes a new token.
const props = defineProps({
  message: { type: String, required: true },
  inboxId: { type: [Number, String], default: null },
});

const { t } = useI18n();
const router = useRouter();

const openInboxConfiguration = () =>
  router.push(inboxConfigurationRoute(props.inboxId));
</script>

<template>
  <div class="flex flex-col items-start gap-2">
    <p class="break-words text-sm text-n-ruby-11">
      {{ message }}
    </p>
    <NextButton
      v-if="inboxId"
      link
      ruby
      sm
      icon="i-lucide-settings"
      :label="t('WHATSAPP_FLOWS.META_TOKEN.ACTION')"
      data-test-id="flow-token-action"
      @click="openInboxConfiguration"
    />
  </div>
</template>
