<script setup>
// The publications of one group, page by page.
import { useI18n } from 'vue-i18n';

import Button from 'dashboard/components-next/button/Button.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import PublicationRows from './PublicationRows.vue';

defineProps({
  publications: { type: Array, required: true },
  timezone: { type: String, required: true },
  view: { type: String, required: true }, // names the text of an empty one
  isLoading: { type: Boolean, required: true },
  error: { type: String, required: true },
  hasMore: { type: Boolean, required: true },
  isLoadingMore: { type: Boolean, required: true },
});
const emit = defineEmits(['open', 'retry', 'more']);

const { t } = useI18n();
</script>

<template>
  <ListingState
    v-if="isLoading || error"
    :is-loading="isLoading"
    :error="error"
    @retry="emit('retry')"
  />
  <template v-else>
    <PublicationRows
      v-if="publications.length"
      :publications="publications"
      :timezone="timezone"
      @open="emit('open', $event)"
    />
    <!-- eslint-disable @intlify/vue-i18n/no-dynamic-keys -->
    <p v-else class="py-10 mb-0 text-sm text-center text-n-slate-11">
      {{ t(`SOCIAL_MEDIA.POSTS.EMPTY.${view.toUpperCase()}`) }}
    </p>
    <!-- eslint-enable @intlify/vue-i18n/no-dynamic-keys -->
    <Button
      v-if="hasMore"
      type="button"
      size="sm"
      variant="faded"
      color="slate"
      class="self-center shrink-0"
      :label="t('SOCIAL_MEDIA.POSTS.LOAD_MORE')"
      :is-loading="isLoadingMore"
      :disabled="isLoadingMore"
      data-testid="more-publications"
      @click="emit('more')"
    />
  </template>
</template>
