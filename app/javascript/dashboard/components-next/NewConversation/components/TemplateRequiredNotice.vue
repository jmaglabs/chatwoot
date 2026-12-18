<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import {
  META_TEMPLATE_MANAGER_URL,
  TWILIO_TEMPLATE_MANAGER_URL,
} from 'dashboard/routes/dashboard/settings/templates/templateUtils';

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

const i18nPrefix = 'COMPOSE_NEW_CONVERSATION.FORM.TEMPLATE_NOTICE';
const inbox = computed(() => getInbox.value(props.inboxId));

const hasTemplates = computed(() => {
  if (!props.isTwilio) {
    return getFilteredWhatsAppTemplates.value(props.inboxId).length > 0;
  }
  return Boolean(
    inbox.value.content_templates?.templates?.some(
      ({ status }) => status === 'approved'
    )
  );
});

// The list is loaded again when the window opens, so it is only empty once that ends.
const isMissingTemplate = computed(
  () => !hasTemplates.value && !inboxesUiFlags.value.isFetching
);

const canCreateTemplate = computed(() => checkPermissions(['administrator']));

// Templates are written at the provider and then synced here. 360dialog has no known address.
const creation = computed(() => {
  if (props.isTwilio) {
    return {
      url: TWILIO_TEMPLATE_MANAGER_URL,
      label: t(`${i18nPrefix}.CREATE_IN_TWILIO`),
    };
  }
  return inbox.value.provider === 'whatsapp_cloud'
    ? {
        url: META_TEMPLATE_MANAGER_URL,
        label: t(`${i18nPrefix}.CREATE_IN_META`),
      }
    : null;
});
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
      {{ t(`${i18nPrefix}.EMPTY`) }}
      <span
        v-if="canCreateTemplate"
        class="flex flex-wrap mt-2 gap-x-4 gap-y-2"
      >
        <a
          v-if="creation"
          :href="creation.url"
          target="_blank"
          rel="noopener noreferrer"
          class="font-medium underline text-n-amber-11"
        >
          {{ creation.label }}
        </a>
        <router-link
          :to="{ name: 'settings_templates' }"
          class="font-medium underline text-n-amber-11"
          @click="emit('leave')"
        >
          {{ t(`${i18nPrefix}.SYNC`) }}
        </router-link>
      </span>
      <template v-else>
        {{ t(`${i18nPrefix}.ASK_ADMIN`) }}
      </template>
    </template>
    <template v-else>
      {{ t(`${i18nPrefix}.REQUIRED`) }}
    </template>
  </div>
</template>
