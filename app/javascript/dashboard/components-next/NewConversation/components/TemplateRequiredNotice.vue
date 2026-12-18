<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';

const props = defineProps({
  inboxId: {
    type: Number,
    required: true,
  },
  isTwilio: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['leave']);

const { t } = useI18n();
const { checkPermissions } = usePolicy();

const getInbox = useMapGetter('inboxes/getInbox');
const getFilteredWhatsAppTemplates = useMapGetter(
  'inboxes/getFilteredWhatsAppTemplates'
);
const inboxesUiFlags = useMapGetter('inboxes/getUIFlags');

const hasTemplates = computed(() => {
  if (!props.isTwilio) {
    return getFilteredWhatsAppTemplates.value(props.inboxId).length > 0;
  }
  const { content_templates: contentTemplates } = getInbox.value(props.inboxId);
  return Boolean(
    contentTemplates?.templates?.some(({ status }) => status === 'approved')
  );
});

// The list is loaded again when the window opens, so it is only empty once that ends.
const isMissingTemplate = computed(
  () => !hasTemplates.value && !inboxesUiFlags.value.isFetching
);

const canCreateTemplate = computed(() => checkPermissions(['administrator']));
</script>

<template>
  <div
    class="w-full px-4 py-3 text-sm"
    :class="
      isMissingTemplate
        ? 'dark:bg-n-amber-11/15 bg-n-amber-3 text-n-amber-11'
        : 'text-n-slate-11'
    "
  >
    <template v-if="isMissingTemplate">
      {{ t('COMPOSE_NEW_CONVERSATION.FORM.TEMPLATE_NOTICE.EMPTY') }}
      <router-link
        v-if="canCreateTemplate"
        :to="{ name: 'settings_templates' }"
        class="font-medium underline text-n-amber-11"
        @click="emit('leave')"
      >
        {{ t('COMPOSE_NEW_CONVERSATION.FORM.TEMPLATE_NOTICE.CREATE') }}
      </router-link>
      <template v-else>
        {{ t('COMPOSE_NEW_CONVERSATION.FORM.TEMPLATE_NOTICE.ASK_ADMIN') }}
      </template>
    </template>
    <template v-else>
      {{ t('COMPOSE_NEW_CONVERSATION.FORM.TEMPLATE_NOTICE.REQUIRED') }}
    </template>
  </div>
</template>
