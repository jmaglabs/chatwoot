<script setup>
// One post, with the ways to the network and to its comments.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { INSTAGRAM_COMMENTS_ACCESS } from 'dashboard/composables/useSocialAccess';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import AdPicture from '../../crm/ads/AdPicture.vue';
import { INSTAGRAM_COMMENTS_ROUTE } from '../../instagramComments/instagramComments.routes';
import NetworkName from './NetworkName.vue';

const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { checkPermissions } = usePolicy();
const exactTimestamp = useExactTimestamp();

const dialog = ref(null);
const post = ref(null);

const canOpenComments = computed(() =>
  checkPermissions(INSTAGRAM_COMMENTS_ACCESS.permissions)
);
const counts = computed(() =>
  [
    ['SOCIAL_MEDIA.POSTS.LIKES', post.value.like_count],
    ['SOCIAL_MEDIA.POSTS.COMMENTS', post.value.comments_count],
  ]
    .filter(([, count]) => Number.isInteger(count))
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    .map(([key, count]) => t(key, { count }, count))
);

const open = chosen => {
  post.value = chosen;
  dialog.value.open();
};
const openComments = () => {
  dialog.value.close();
  router.push(
    accountScopedRoute(
      INSTAGRAM_COMMENTS_ROUTE,
      {},
      { inbox: post.value.inbox_id, post: post.value.id }
    )
  );
};
const networkName = computed(() =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`SOCIAL_MEDIA.NETWORKS.${post.value.network.toUpperCase()}`)
);

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    width="lg"
    overflow-y-auto
    :show-cancel-button="false"
    :show-confirm-button="false"
  >
    <div v-if="post" class="flex flex-col gap-4" data-testid="post-details">
      <div
        class="flex flex-wrap items-center text-sm gap-x-3 gap-y-1 text-n-slate-11"
      >
        <NetworkName :network="post.network" class="text-n-slate-12" />
        <span>{{ exactTimestamp(post.posted_at) }}</span>
        <Button
          type="button"
          icon="i-lucide-x"
          size="sm"
          color="slate"
          variant="ghost"
          class="ms-auto"
          :aria-label="t('SOCIAL_MEDIA.POSTS.CLOSE')"
          @click="dialog.close()"
        />
      </div>
      <AdPicture
        v-if="post.thumbnail_url"
        :src="post.thumbnail_url"
        class="w-full !object-contain rounded-xl max-h-80 min-h-24"
      />
      <p
        class="mb-0 overflow-y-auto text-sm break-words whitespace-pre-line text-n-slate-12 max-h-60"
      >
        {{ post.caption || t('SOCIAL_MEDIA.POSTS.NO_CAPTION') }}
      </p>
      <p class="flex flex-wrap mb-0 text-xs gap-x-3 gap-y-1 text-n-slate-11">
        <span v-for="count in counts" :key="count">{{ count }}</span>
      </p>
      <div class="flex flex-wrap gap-2">
        <Button
          v-if="canOpenComments"
          type="button"
          size="sm"
          icon="i-lucide-message-circle-heart"
          :label="t('SOCIAL_MEDIA.POSTS.OPEN_COMMENTS')"
          data-testid="open-comments"
          @click="openComments"
        />
        <a
          v-if="post.permalink"
          :href="post.permalink"
          target="_blank"
          rel="noopener noreferrer"
          class="inline-flex items-center h-8 gap-2 px-3 text-sm font-medium rounded-lg bg-n-alpha-2 text-n-slate-12 hover:bg-n-alpha-3"
        >
          <span class="i-lucide-external-link size-4 shrink-0" />
          {{ t('SOCIAL_MEDIA.POSTS.OPEN_ON', { network: networkName }) }}
        </a>
      </div>
    </div>
  </Dialog>
</template>
