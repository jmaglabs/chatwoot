<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { INBOX_TYPES } from 'dashboard/helper/inbox';

import Button from 'dashboard/components-next/button/Button.vue';
import Reauthorize from '../../settings/inbox/facebook/Reauthorize.vue';
import { NO_PERMISSION } from '../errors';

// What is on the screen is still good: only the request to Meta failed.
const props = defineProps({
  // { text, code }
  failure: { type: Object, required: true },
  inboxId: { type: Number, required: true },
});
const emit = defineEmits(['retry']);

const { t } = useI18n();
const { checkPermissions } = usePolicy();
const getInbox = useMapGetter('inboxes/getInbox');

const isRefused = computed(() => props.failure.code === NO_PERMISSION);
const inbox = computed(() => getInbox.value(props.inboxId));
const canReconnect = computed(
  () =>
    isRefused.value &&
    inbox.value?.channel_type === INBOX_TYPES.FB &&
    checkPermissions(['administrator'])
);
</script>

<template>
  <div
    role="status"
    class="flex flex-col items-start gap-2 p-3 text-sm rounded-xl bg-n-amber-2 text-n-slate-12 outline outline-1 -outline-offset-1 outline-n-amber-4"
  >
    <p class="mb-0 break-words">
      {{
        isRefused
          ? failure.text
          : t('INSTAGRAM_COMMENTS.SYNC_ERROR', { error: failure.text })
      }}
    </p>
    <Reauthorize
      v-if="canReconnect"
      v-slot="{ reconnect }"
      :inbox="inbox"
      with-comments
      @reauthorized="emit('retry')"
    >
      <p class="mb-0 text-n-slate-11">
        {{ t('INSTAGRAM_COMMENTS.RECONNECT.HINT') }}
      </p>
      <Button
        type="button"
        size="sm"
        :label="t('INSTAGRAM_COMMENTS.RECONNECT.ACTION')"
        data-testid="reconnect-page"
        @click="reconnect"
      />
    </Reauthorize>
    <Button
      v-else
      type="button"
      size="xs"
      variant="faded"
      color="slate"
      :label="t('LISTING.TRY_AGAIN')"
      @click="emit('retry')"
    />
  </div>
</template>
