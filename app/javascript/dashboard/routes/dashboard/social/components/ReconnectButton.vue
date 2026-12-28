<script setup>
// Logs an inbox in again, asking for everything the page "Redes sociais" uses.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import instagramClient from 'dashboard/api/channel/instagramClient';

import Button from 'dashboard/components-next/button/Button.vue';
import Reauthorize from '../../settings/inbox/facebook/Reauthorize.vue';

const props = defineProps({
  connection: { type: Object, required: true }, // { id, network }
});
const emit = defineEmits(['reconnected']);

const { t } = useI18n();
const getInbox = useMapGetter('inboxes/getInbox');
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
  <Reauthorize
    v-if="connection.network === 'facebook'"
    v-slot="{ reconnect }"
    :inbox="inbox"
    with-posts
    @reauthorized="emit('reconnected')"
  >
    <Button
      type="button"
      size="sm"
      :label="t('SOCIAL_MEDIA.COMPOSE.RECONNECT.ACTION')"
      data-testid="reconnect"
      @click="reconnect"
    />
  </Reauthorize>
  <Button
    v-else
    type="button"
    size="sm"
    :label="t('SOCIAL_MEDIA.COMPOSE.RECONNECT.ACTION')"
    :is-loading="isLeaving"
    data-testid="reconnect"
    @click="reconnectInstagram"
  />
</template>
