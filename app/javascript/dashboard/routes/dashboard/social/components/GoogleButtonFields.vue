<script setup>
// The button that Google shows below a post, and where it leads.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import { ACTIONS, CALL } from '../googlePost';

defineProps({
  // Whether the post itself may have a link.
  allowsLink: { type: Boolean, default: false },
});
const post = defineModel({ type: Object, required: true });

const { t } = useI18n();

const change = values => {
  post.value = { ...post.value, ...values };
};
const actions = computed(() => [
  { value: '', label: t('GOOGLE_BUSINESS.POSTS.BUTTON.NONE') },
  ...ACTIONS.map(value => ({
    value,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`GOOGLE_BUSINESS.POSTS.BUTTON.${value.toUpperCase()}`),
  })),
]);
</script>

<template>
  <div class="flex flex-col min-w-0 gap-3">
    <div class="flex flex-col gap-2">
      <label
        for="google-action"
        class="mb-0 text-sm font-medium text-n-slate-12"
      >
        {{ t('GOOGLE_BUSINESS.POSTS.BUTTON.LABEL') }}
      </label>
      <Select
        id="google-action"
        :model-value="post.action"
        :options="actions"
        class="max-w-full [&>select]:max-w-full"
        @update:model-value="action => change({ action })"
      />
      <p v-if="post.action === CALL" class="mb-0 text-xs text-n-slate-11">
        {{ t('GOOGLE_BUSINESS.POSTS.BUTTON.CALL_HINT') }}
      </p>
      <p
        v-else-if="allowsLink && !post.action"
        class="mb-0 text-xs text-n-slate-11"
      >
        {{ t('GOOGLE_BUSINESS.POSTS.BUTTON.LINK_HINT') }}
      </p>
    </div>
    <Input
      v-if="post.action && post.action !== CALL"
      :model-value="post.action_url"
      type="url"
      :label="t('GOOGLE_BUSINESS.POSTS.BUTTON.URL')"
      :placeholder="t('SOCIAL_MEDIA.COMPOSE.LINK.PLACEHOLDER')"
      required
      data-testid="google-action-url"
      @update:model-value="value => change({ action_url: value })"
    />
  </div>
</template>
