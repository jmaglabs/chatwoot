<script setup>
// What only a post to Google has: whether it is an update, an event or an
// offer, and the title, the dates and the coupon of the last two.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import RadioOptions from '../../instagramComments/automations/RadioOptions.vue';
import { EVENT, OFFER, TITLE_LIMIT, TOPICS } from '../googlePost';

const post = defineModel({ type: Object, required: true });

const { t } = useI18n();

const change = values => {
  post.value = { ...post.value, ...values };
};
/* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
const topics = computed(() =>
  TOPICS.map(value => ({
    value,
    label: t(`GOOGLE_BUSINESS.POSTS.TOPIC.${value.toUpperCase()}`),
    hint: t(`GOOGLE_BUSINESS.POSTS.TOPIC.${value.toUpperCase()}_HINT`),
  }))
);
/* eslint-enable @intlify/vue-i18n/no-dynamic-keys */
</script>

<template>
  <div class="flex flex-col min-w-0 gap-6">
    <RadioOptions
      :model-value="post.topic"
      :label="t('GOOGLE_BUSINESS.POSTS.TOPIC.LABEL')"
      :options="topics"
      @update:model-value="topic => change({ topic })"
    />
    <template v-if="[EVENT, OFFER].includes(post.topic)">
      <Input
        :model-value="post.title"
        :label="t('GOOGLE_BUSINESS.POSTS.FIELDS.TITLE')"
        :message="
          t('GOOGLE_BUSINESS.POSTS.FIELDS.TITLE_HINT', { count: TITLE_LIMIT })
        "
        :maxlength="TITLE_LIMIT"
        required
        data-testid="google-title"
        @update:model-value="title => change({ title })"
      />
      <div class="flex flex-col gap-1">
        <div class="grid gap-4 sm:grid-cols-2">
          <Input
            :model-value="post.starts_at"
            type="datetime-local"
            :label="t('GOOGLE_BUSINESS.POSTS.FIELDS.STARTS_AT')"
            required
            data-testid="google-starts-at"
            @update:model-value="value => change({ starts_at: value })"
          />
          <Input
            :model-value="post.ends_at"
            type="datetime-local"
            :label="t('GOOGLE_BUSINESS.POSTS.FIELDS.ENDS_AT')"
            :min="post.starts_at"
            required
            data-testid="google-ends-at"
            @update:model-value="value => change({ ends_at: value })"
          />
        </div>
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('GOOGLE_BUSINESS.POSTS.FIELDS.DATES_HINT') }}
        </p>
      </div>
    </template>
    <template v-if="post.topic === OFFER">
      <Input
        :model-value="post.coupon"
        :label="t('GOOGLE_BUSINESS.POSTS.FIELDS.COUPON')"
        data-testid="google-coupon"
        @update:model-value="coupon => change({ coupon })"
      />
      <Input
        :model-value="post.redeem_url"
        type="url"
        :label="t('GOOGLE_BUSINESS.POSTS.FIELDS.REDEEM_URL')"
        :placeholder="t('SOCIAL_MEDIA.COMPOSE.LINK.PLACEHOLDER')"
        data-testid="google-redeem-url"
        @update:model-value="value => change({ redeem_url: value })"
      />
      <TextArea
        id="google-terms"
        :model-value="post.terms"
        :label="t('GOOGLE_BUSINESS.POSTS.FIELDS.TERMS')"
        auto-height
        @update:model-value="terms => change({ terms })"
      />
    </template>
  </div>
</template>
