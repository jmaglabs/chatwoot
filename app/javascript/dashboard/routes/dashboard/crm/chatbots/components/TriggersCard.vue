<script setup>
import { ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import { KEYWORD_MATCHES, LIMITS, TRIGGER_TYPES } from '../helpers/constants';

// When the chatbot starts: a keyword, a story on Instagram, the first contact
// or any message.
// Keywords are typed separated by commas.
const props = defineProps({
  triggers: { type: Array, default: () => [] },
});
const emit = defineEmits(['update:triggers']);
const { t } = useI18n();

const splitWords = text =>
  text
    .split(',')
    .map(word => word.trim())
    .filter(Boolean);

// What is typed in each keyword box, kept while it still says the same words.
const typed = ref([]);
watch(
  () => props.triggers,
  triggers => {
    typed.value = triggers.map((trigger, index) => {
      const words = trigger.keywords || [];
      const current = typed.value[index];
      const same =
        current !== undefined &&
        JSON.stringify(splitWords(current)) === JSON.stringify(words);
      return same ? current : words.join(', ');
    });
  },
  { immediate: true, deep: true }
);

const typeOptions = TRIGGER_TYPES.map(value => ({
  value,
  label: t(`CRM_CHATBOTS.TRIGGERS.TYPES.${value}`),
}));
const matchOptions = KEYWORD_MATCHES.map(value => ({
  value,
  label: t(`CRM_CHATBOTS.TRIGGERS.MATCHES.${value}`),
}));

const change = (index, trigger) => {
  const triggers = [...props.triggers];
  triggers[index] = trigger;
  emit('update:triggers', triggers);
};

const setType = (index, type) =>
  change(
    index,
    type === 'keyword' ? { type, match: 'contains', keywords: [] } : { type }
  );

const setKeywords = (index, text) => {
  typed.value[index] = text;
  change(index, {
    ...props.triggers[index],
    keywords: splitWords(text).slice(0, LIMITS.KEYWORDS_MAX),
  });
};

const add = () =>
  emit('update:triggers', [
    ...props.triggers,
    { type: 'keyword', match: 'contains', keywords: [] },
  ]);

const remove = index =>
  emit(
    'update:triggers',
    props.triggers.filter((_, item) => item !== index)
  );
</script>

<template>
  <section
    class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak bg-n-solid-1"
    data-test="triggers"
  >
    <h2
      class="flex items-center gap-2 mb-0 text-sm font-medium text-n-slate-12"
    >
      <Icon icon="i-lucide-play" class="size-4 text-n-slate-11" />
      {{ t('CRM_CHATBOTS.TRIGGERS.TITLE') }}
    </h2>
    <div
      v-for="(trigger, index) in triggers"
      :key="index"
      class="flex flex-wrap items-start gap-2"
      data-test="trigger"
    >
      <Select
        :model-value="trigger.type"
        :options="typeOptions"
        :aria-label="t('CRM_CHATBOTS.TRIGGERS.TITLE')"
        @update:model-value="setType(index, $event)"
      />
      <template v-if="trigger.type === 'keyword'">
        <Select
          :model-value="trigger.match || 'contains'"
          :options="matchOptions"
          :aria-label="t('CRM_CHATBOTS.TRIGGERS.MATCH')"
          @update:model-value="change(index, { ...trigger, match: $event })"
        />
        <Input
          :model-value="typed[index]"
          :placeholder="t('CRM_CHATBOTS.TRIGGERS.KEYWORDS_PLACEHOLDER')"
          class="flex-1 min-w-[12rem]"
          data-test="trigger-keywords"
          @update:model-value="setKeywords(index, $event)"
        />
      </template>
      <Button
        icon="i-lucide-x"
        size="sm"
        color="slate"
        variant="ghost"
        type="button"
        :aria-label="t('CRM_CHATBOTS.REMOVE')"
        :title="t('CRM_CHATBOTS.REMOVE')"
        @click="remove(index)"
      />
    </div>
    <Button
      v-if="triggers.length < LIMITS.MAX_TRIGGERS"
      :label="t('CRM_CHATBOTS.TRIGGERS.ADD')"
      icon="i-lucide-plus"
      size="sm"
      color="slate"
      variant="faded"
      type="button"
      class="self-start"
      data-test="add-trigger"
      @click="add"
    />
  </section>
</template>
