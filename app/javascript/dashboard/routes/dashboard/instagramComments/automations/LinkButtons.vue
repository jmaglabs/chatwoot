<script setup>
import { useI18n } from 'vue-i18n';

import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';

// The buttons under the message of the direct; each one opens a link.
const MAX_BUTTONS = 3;
const MAX_TITLE = 20;

const buttons = defineModel({ type: Array, default: () => [] });
const { t } = useI18n();

const change = (index, attributes) => {
  buttons.value = buttons.value.map((button, item) =>
    item === index ? { ...button, ...attributes } : button
  );
};
const add = () => {
  buttons.value = [...buttons.value, { title: '', url: '' }];
};
const remove = index => {
  buttons.value = buttons.value.filter((_, item) => item !== index);
};
</script>

<template>
  <div class="flex flex-col gap-3">
    <div
      v-for="(button, index) in buttons"
      :key="index"
      class="flex flex-col gap-2 p-3 border rounded-xl border-n-weak sm:flex-row sm:items-end"
      data-testid="link-button"
    >
      <Input
        :model-value="button.title"
        :label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.BUTTONS.NAME')"
        :placeholder="
          t('INSTAGRAM_COMMENTS.AUTOMATIONS.BUTTONS.NAME_PLACEHOLDER')
        "
        :maxlength="MAX_TITLE"
        class="sm:w-48"
        @update:model-value="change(index, { title: $event })"
      />
      <div class="flex-1 min-w-0">
        <Input
          :model-value="button.url"
          type="url"
          :label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.BUTTONS.LINK')"
          :placeholder="
            t('INSTAGRAM_COMMENTS.AUTOMATIONS.BUTTONS.LINK_PLACEHOLDER')
          "
          @update:model-value="change(index, { url: $event })"
        />
      </div>
      <Button
        type="button"
        icon="i-lucide-trash-2"
        color="slate"
        variant="ghost"
        class="self-end"
        :aria-label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.BUTTONS.REMOVE')"
        @click="remove(index)"
      />
    </div>
    <Button
      v-if="buttons.length < MAX_BUTTONS"
      type="button"
      icon="i-lucide-plus"
      size="sm"
      color="slate"
      variant="faded"
      class="self-start"
      :label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.BUTTONS.ADD')"
      data-testid="add-link-button"
      @click="add"
    />
  </div>
</template>
