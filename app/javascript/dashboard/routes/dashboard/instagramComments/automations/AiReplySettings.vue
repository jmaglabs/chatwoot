<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';

// How the AI of the account answers the comments of an automation.
defineProps({
  // Without a working AI in the account every comment stays with the team.
  isReady: { type: Boolean, default: false },
});
const instructions = defineModel('instructions', { type: String, default: '' });
const dailyLimit = defineModel('dailyLimit', {
  type: [Number, String],
  default: 50,
});
const humanTopics = defineModel('humanTopics', {
  type: Array,
  default: () => [],
});

const { t } = useI18n();
const topics = computed(() => [
  {
    key: 'complaint',
    label: t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.TOPICS.COMPLAINT'),
  },
  { key: 'price', label: t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.TOPICS.PRICE') },
  {
    key: 'offense',
    label: t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.TOPICS.OFFENSE'),
  },
]);
const toggle = (topic, chosen) => {
  humanTopics.value = chosen
    ? [...humanTopics.value, topic]
    : humanTopics.value.filter(item => item !== topic);
};
</script>

<template>
  <div class="flex flex-col gap-4">
    <p
      v-if="!isReady"
      role="status"
      class="flex items-start gap-2 p-3 mb-0 text-sm rounded-xl bg-n-amber-3 text-n-amber-11"
    >
      <span class="mt-0.5 i-lucide-triangle-alert size-4 shrink-0" />
      {{ t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.NOT_READY') }}
    </p>
    <div class="flex flex-col gap-2">
      <TextArea
        id="instagram-automation-ai"
        v-model="instructions"
        :label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.INSTRUCTIONS')"
        :placeholder="
          t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.INSTRUCTIONS_PLACEHOLDER')
        "
        auto-height
        min-height="6rem"
      />
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.INSTRUCTIONS_HINT') }}
      </p>
    </div>
    <fieldset class="flex flex-col gap-2 p-0 m-0 border-0">
      <legend class="p-0 mb-2 text-sm font-medium text-n-slate-12">
        {{ t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.TOPICS.LABEL') }}
      </legend>
      <label
        v-for="topic in topics"
        :key="topic.key"
        class="flex items-start gap-2 text-sm cursor-pointer text-n-slate-12"
      >
        <Checkbox
          class="mt-0.5 shrink-0"
          :model-value="humanTopics.includes(topic.key)"
          @update:model-value="toggle(topic.key, $event)"
        />
        <span class="min-w-0 break-words">{{ topic.label }}</span>
      </label>
    </fieldset>
    <Input
      v-model="dailyLimit"
      type="number"
      min="1"
      max="500"
      class="max-w-60"
      :label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.DAILY_LIMIT')"
      :message="t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.DAILY_LIMIT_HINT')"
    />
  </div>
</template>
