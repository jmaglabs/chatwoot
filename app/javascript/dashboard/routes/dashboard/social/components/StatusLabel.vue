<script setup>
// Where a post made here is, as a whole or on one network.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Label from 'dashboard/components-next/label/Label.vue';

const props = defineProps({
  status: { type: String, required: true },
  kind: { type: String, default: 'post' }, // or story
});

const COLORS = {
  scheduled: 'blue',
  publishing: 'amber',
  published: 'teal',
  failed: 'ruby',
  unconfirmed: 'amber',
};

const { t } = useI18n();
const label = computed(() => {
  if (props.kind === 'story') {
    if (props.status === 'scheduled')
      return t('SOCIAL_STORIES.STATUS.SCHEDULED');
    if (props.status === 'published')
      return t('SOCIAL_STORIES.STATUS.PUBLISHED');
  }
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(`SOCIAL_MEDIA.PUBLICATION.STATUS.${props.status.toUpperCase()}`);
});
</script>

<template>
  <Label compact :color="COLORS[status]" :label="label" />
</template>
