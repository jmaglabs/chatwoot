<script setup>
// A post as it is on Google now, also one made in the app of Google.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLocale } from 'shared/composables/useLocale';

import Label from 'dashboard/components-next/label/Label.vue';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import AdPicture from '../../crm/ads/AdPicture.vue';
import { formatTime } from '../../social/calendar';
import GooglePostFacts from '../../social/components/GooglePostFacts.vue';

const props = defineProps({
  post: { type: Object, required: true },
  timezone: { type: String, required: true },
});

const { t } = useI18n();
const { resolvedLocale } = useLocale();

const COLORS = { live: 'teal', processing: 'amber', rejected: 'ruby' };
const isRejected = computed(() => props.post.state === 'rejected');
</script>

<template>
  <article
    class="flex flex-col min-w-0 gap-3 p-4 sm:flex-row sm:gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    data-testid="google-post"
  >
    <AdPicture
      v-if="post.photo_url"
      :src="post.photo_url"
      class="w-full rounded-lg aspect-[4/3] sm:w-40 sm:self-start shrink-0"
    />
    <div class="flex flex-col flex-1 min-w-0 gap-2">
      <div
        class="flex flex-wrap items-center text-xs gap-x-3 gap-y-1 text-n-slate-11"
      >
        <!-- eslint-disable @intlify/vue-i18n/no-dynamic-keys -->
        <Label
          v-if="post.state"
          compact
          :color="COLORS[post.state] || 'blue'"
          :label="t(`GOOGLE_BUSINESS.POSTS.STATE.${post.state.toUpperCase()}`)"
        />
        <span>
          {{ t(`GOOGLE_BUSINESS.POSTS.TOPIC.${post.topic.toUpperCase()}`) }}
        </span>
        <!-- eslint-enable @intlify/vue-i18n/no-dynamic-keys -->
        <span v-if="post.scheduled_at">
          {{ formatTime(post.scheduled_at, resolvedLocale, timezone) }}
        </span>
        <LastActivity v-else-if="post.created_at" :time="post.created_at" />
      </div>
      <p v-if="isRejected" class="mb-0 text-sm break-words text-n-ruby-11">
        {{ t('GOOGLE_BUSINESS.POSTS.REJECTED_HINT') }}
      </p>
      <GooglePostFacts :post="post">
        <p
          class="mb-0 whitespace-pre-line [overflow-wrap:anywhere]"
          :class="{ 'text-n-slate-11': !post.text }"
        >
          {{ post.text || t('GOOGLE_BUSINESS.POSTS.NO_TEXT') }}
        </p>
      </GooglePostFacts>
      <a
        v-if="post.permalink"
        :href="post.permalink"
        target="_blank"
        rel="noopener noreferrer"
        class="inline-flex items-center self-start gap-1 text-sm text-n-blue-11"
      >
        <span class="i-lucide-external-link size-3.5 shrink-0" />
        {{ t('GOOGLE_BUSINESS.POSTS.SEE') }}
      </a>
    </div>
  </article>
</template>
