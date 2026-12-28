<script setup>
// A network whose login does not let us post yet, and the way to allow it.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import instagramClient from 'dashboard/api/channel/instagramClient';

import Button from 'dashboard/components-next/button/Button.vue';
import Reauthorize from '../../settings/inbox/facebook/Reauthorize.vue';

const props = defineProps({
  connection: { type: Object, required: true },
});
const emit = defineEmits(['reconnected']);

const { t } = useI18n();
const { checkPermissions } = usePolicy();
const getInbox = useMapGetter('inboxes/getInbox');

const isAdmin = computed(() => checkPermissions(['administrator']));
const isFacebook = computed(() => props.connection.network === 'facebook');
const inbox = computed(() => getInbox.value(props.connection.id));
const isLeaving = ref(false);

// Instagram logs in on its own page and comes back to the settings.
const reconnectInstagram = async () => {
  isLeaving.value = true;
  try {
    const { data } = await instagramClient.generateAuthorization({
      inbox_id: props.connection.id,
    });
    window.location.href = data.url;
  } catch {
    useAlert(t('INBOX_MGMT.ADD.INSTAGRAM.ERROR_AUTH'));
    isLeaving.value = false;
  }
};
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
    <p v-if="!isAdmin" class="mb-0 text-n-slate-11">
      {{ t('SOCIAL_MEDIA.COMPOSE.RECONNECT.ASK_ADMIN') }}
    </p>
    <Reauthorize
      v-else-if="isFacebook"
      v-slot="{ reconnect }"
      :inbox="inbox"
      with-posts
      @reauthorized="emit('reconnected')"
    >
      <p class="mb-0 text-n-slate-11">
        {{ t('SOCIAL_MEDIA.COMPOSE.RECONNECT.FACEBOOK_HINT') }}
      </p>
      <Button
        type="button"
        size="sm"
        :label="t('SOCIAL_MEDIA.COMPOSE.RECONNECT.ACTION')"
        data-testid="reconnect"
        @click="reconnect"
      />
    </Reauthorize>
    <template v-else>
      <p class="mb-0 text-n-slate-11">
        {{ t('SOCIAL_MEDIA.COMPOSE.RECONNECT.INSTAGRAM_HINT') }}
      </p>
      <Button
        type="button"
        size="sm"
        :label="t('SOCIAL_MEDIA.COMPOSE.RECONNECT.ACTION')"
        :is-loading="isLeaving"
        data-testid="reconnect"
        @click="reconnectInstagram"
      />
    </template>
  </div>
</template>
