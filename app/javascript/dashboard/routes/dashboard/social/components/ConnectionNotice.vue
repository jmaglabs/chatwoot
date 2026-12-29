<script setup>
// A network whose login does not let us post yet, and the way to allow it.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { usePolicy } from 'dashboard/composables/usePolicy';

import ReconnectButton from './ReconnectButton.vue';

const props = defineProps({
  connection: { type: Object, required: true },
});
const emit = defineEmits(['reconnected']);

const { t } = useI18n();
const { checkPermissions } = usePolicy();

const isAdmin = computed(() => checkPermissions(['administrator']));
const hint = computed(() => {
  if (!isAdmin.value) return t('SOCIAL_MEDIA.COMPOSE.RECONNECT.ASK_ADMIN');
  return props.connection.network === 'facebook'
    ? t('SOCIAL_MEDIA.COMPOSE.RECONNECT.FACEBOOK_HINT')
    : t('SOCIAL_MEDIA.COMPOSE.RECONNECT.INSTAGRAM_HINT');
});
</script>

<template>
  <div
    role="status"
    class="flex flex-col items-start gap-2 p-3 text-sm rounded-xl bg-n-amber-2 text-n-slate-12 outline outline-1 -outline-offset-1 outline-n-amber-4"
    data-testid="connection-notice"
  >
    <p class="mb-0 break-words">
      {{ t('SOCIAL_MEDIA.COMPOSE.RECONNECT.TITLE', { name: connection.name }) }}
    </p>
    <p class="mb-0 text-n-slate-11">{{ hint }}</p>
    <ReconnectButton
      v-if="isAdmin"
      :connection="connection"
      @reconnected="emit('reconnected')"
    />
  </div>
</template>
