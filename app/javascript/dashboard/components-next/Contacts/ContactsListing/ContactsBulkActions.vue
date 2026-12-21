<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { usePolicy } from 'dashboard/composables/usePolicy';

import Button from 'dashboard/components-next/button/Button.vue';
import BulkLabelPicker from 'dashboard/components-next/listing/BulkLabelPicker.vue';
import RowMenu from 'dashboard/components-next/listing/RowMenu.vue';

// What can be done with the marked contacts. Emits run({ action, labels }).
defineProps({
  disabled: { type: Boolean, default: false },
});

const emit = defineEmits(['run']);

const { t } = useI18n();
const { can } = usePolicy();
const canEdit = computed(() => can('contact_edit'));

const moreActions = computed(() => [
  ...(can('contact_export')
    ? [
        {
          key: 'export',
          label: t('LISTING.BULK.EXPORT'),
          icon: 'i-lucide-download',
        },
      ]
    : []),
  ...(canEdit.value
    ? [
        { key: 'block', label: t('LISTING.BULK.BLOCK'), icon: 'i-lucide-ban' },
        {
          key: 'unblock',
          label: t('LISTING.BULK.UNBLOCK'),
          icon: 'i-lucide-circle-check',
        },
        {
          key: 'ai_block',
          label: t('LISTING.BULK.AI_BLOCK'),
          icon: 'i-lucide-bot-off',
        },
        {
          key: 'ai_unblock',
          label: t('LISTING.BULK.AI_UNBLOCK'),
          icon: 'i-lucide-bot',
        },
      ]
    : []),
]);
</script>

<template>
  <BulkLabelPicker
    v-if="canEdit"
    :label="t('LISTING.BULK.ADD_LABELS')"
    icon="i-lucide-tag"
    contact-labels-only
    :disabled="disabled"
    @apply="emit('run', { action: 'add_labels', labels: $event })"
  />
  <BulkLabelPicker
    v-if="canEdit"
    :label="t('LISTING.BULK.REMOVE_LABELS')"
    icon="i-lucide-tags"
    :disabled="disabled"
    @apply="emit('run', { action: 'remove_labels', labels: $event })"
  />
  <RowMenu
    v-if="moreActions.length"
    :items="moreActions"
    :label="t('LISTING.BULK.MORE')"
    show-label
    :disabled="disabled"
    @select="emit('run', { action: $event })"
  />
  <Button
    v-if="can('contact_delete')"
    :label="t('LISTING.BULK.DELETE')"
    icon="i-lucide-trash-2"
    variant="faded"
    color="ruby"
    size="sm"
    type="button"
    :disabled="disabled"
    @click="emit('run', { action: 'delete' })"
  />
</template>
