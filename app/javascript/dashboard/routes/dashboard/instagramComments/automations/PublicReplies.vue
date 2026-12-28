<script setup>
import { useI18n } from 'vue-i18n';

import Button from 'dashboard/components-next/button/Button.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';

// Versions of the public reply: each comment gets one of them, at random.
const MAX_REPLIES = 5;

const replies = defineModel({ type: Array, default: () => [] });
const { t } = useI18n();

const change = (index, text) => {
  replies.value = replies.value.map((reply, item) =>
    item === index ? text : reply
  );
};
const add = () => {
  replies.value = [...replies.value, ''];
};
const remove = index => {
  replies.value = replies.value.filter((_, item) => item !== index);
};
</script>

<template>
  <div class="flex flex-col gap-3">
    <div
      v-for="(reply, index) in replies"
      :key="index"
      class="flex items-start gap-2"
      data-testid="public-reply"
    >
      <TextArea
        :id="`instagram-automation-reply-${index}`"
        :model-value="reply"
        :label="
          t('INSTAGRAM_COMMENTS.AUTOMATIONS.REPLIES.VERSION', {
            number: index + 1,
          })
        "
        :placeholder="t('INSTAGRAM_COMMENTS.AUTOMATIONS.REPLIES.PLACEHOLDER')"
        auto-height
        class="flex-1 min-w-0"
        @update:model-value="change(index, $event)"
      />
      <Button
        type="button"
        icon="i-lucide-trash-2"
        color="slate"
        variant="ghost"
        class="mt-6 shrink-0"
        :aria-label="
          t('INSTAGRAM_COMMENTS.AUTOMATIONS.REPLIES.REMOVE', {
            number: index + 1,
          })
        "
        @click="remove(index)"
      />
    </div>
    <Button
      v-if="replies.length < MAX_REPLIES"
      type="button"
      icon="i-lucide-plus"
      size="sm"
      color="slate"
      variant="faded"
      class="self-start"
      :label="
        replies.length
          ? t('INSTAGRAM_COMMENTS.AUTOMATIONS.REPLIES.ADD_VERSION')
          : t('INSTAGRAM_COMMENTS.AUTOMATIONS.REPLIES.ADD')
      "
      data-testid="add-public-reply"
      @click="add"
    />
  </div>
</template>
