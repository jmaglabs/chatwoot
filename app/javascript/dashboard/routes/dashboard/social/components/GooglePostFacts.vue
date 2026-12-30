<script setup>
// What a post has only on Google, around its text (the slot): the title and
// the dates above, the coupon and the button below.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLocale } from 'shared/composables/useLocale';
import { formatMoment } from '../calendar';

const props = defineProps({
  // As shownOnGoogle or the API of Google gives it.
  post: { type: Object, required: true },
});

const { t } = useI18n();
const { resolvedLocale } = useLocale();

const show = moment => formatMoment(moment, resolvedLocale.value);
const period = computed(() => {
  const { starts_at: start, ends_at: end } = props.post;
  if (!start || !end) return start || end ? show(start || end) : '';
  return t('GOOGLE_BUSINESS.POSTS.FACTS.PERIOD', {
    start: show(start),
    end: show(end),
  });
});
// A draft keeps whatever was typed as a link.
const linkTo = url => (/^https?:\/\//i.test(url || '') ? url : undefined);
</script>

<template>
  <div class="flex flex-col min-w-0 gap-2 text-sm text-n-slate-12">
    <p v-if="post.title" class="mb-0 font-medium [overflow-wrap:anywhere]">
      {{ post.title }}
    </p>
    <p v-if="period" class="mb-0 text-n-slate-11">{{ period }}</p>
    <slot />
    <p v-if="post.coupon" class="mb-0 [overflow-wrap:anywhere]">
      {{ t('GOOGLE_BUSINESS.POSTS.FACTS.COUPON', { code: post.coupon }) }}
    </p>
    <p
      v-if="post.terms"
      class="mb-0 text-xs whitespace-pre-line text-n-slate-11 [overflow-wrap:anywhere]"
    >
      {{ t('GOOGLE_BUSINESS.POSTS.FACTS.TERMS', { terms: post.terms }) }}
    </p>
    <a
      v-if="post.redeem_url"
      :href="linkTo(post.redeem_url)"
      target="_blank"
      rel="noopener noreferrer"
      class="self-start font-medium text-n-blue-11"
    >
      {{ t('GOOGLE_BUSINESS.POSTS.FACTS.REDEEM') }}
    </a>
    <a
      v-if="post.action"
      :href="linkTo(post.action_url)"
      target="_blank"
      rel="noopener noreferrer"
      class="self-start font-medium text-n-blue-11"
      data-testid="google-button"
    >
      <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
      {{ t(`GOOGLE_BUSINESS.POSTS.BUTTON.${post.action.toUpperCase()}`) }}
    </a>
  </div>
</template>
