<script setup>
// How a photo fills the screen, and the profiles a story mentions.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

import Input from 'dashboard/components-next/input/Input.vue';
import RadioOptions from '../../instagramComments/automations/RadioOptions.vue';

defineProps({
  hasPhotos: { type: Boolean, required: true },
  usesInstagram: { type: Boolean, required: true },
});
const imageFormat = defineModel('imageFormat', {
  type: String,
  required: true,
});
const mentions = defineModel('mentions', { type: String, required: true });

const { t } = useI18n();

const formats = computed(() => [
  {
    value: 'whole',
    label: t('SOCIAL_STORIES.FORMAT.WHOLE'),
    hint: t('SOCIAL_STORIES.FORMAT.WHOLE_HINT'),
  },
  {
    value: 'fill',
    label: t('SOCIAL_STORIES.FORMAT.FILL'),
    hint: t('SOCIAL_STORIES.FORMAT.FILL_HINT'),
  },
]);
</script>

<template>
  <RadioOptions
    v-if="hasPhotos"
    v-model="imageFormat"
    :label="t('SOCIAL_STORIES.FORMAT.LABEL')"
    :options="formats"
  />
  <Input
    v-if="usesInstagram"
    v-model="mentions"
    :label="t('SOCIAL_STORIES.MENTIONS.LABEL')"
    :placeholder="t('SOCIAL_STORIES.MENTIONS.PLACEHOLDER')"
    :message="t('SOCIAL_STORIES.MENTIONS.HINT')"
    autocapitalize="none"
    spellcheck="false"
    data-testid="mentions"
  />
</template>
