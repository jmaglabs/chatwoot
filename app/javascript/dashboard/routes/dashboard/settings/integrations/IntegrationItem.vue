<script setup>
import { computed } from 'vue';
import { useStoreGetters } from 'dashboard/composables/store';
import { useI18n } from 'vue-i18n';
import { frontendURL } from 'dashboard/helper/URLHelper';
import { useBranding } from 'shared/composables/useBranding';

import Button from 'dashboard/components-next/button/Button.vue';
import Label from 'dashboard/components-next/label/Label.vue';

const props = defineProps({
  id: {
    type: [String, Number],
    required: true,
  },
  name: {
    type: String,
    default: '',
  },
  description: {
    type: String,
    default: '',
  },
  enabled: {
    type: Boolean,
    default: false,
  },
  // Pages of this system (not apps from the server list): an icon instead of
  // a logo, their own route and no on/off status.
  icon: {
    type: String,
    default: '',
  },
  to: {
    type: Object,
    default: null,
  },
  // A key of the account (credentials.js): Configurado or Não configurado,
  // in place of the on/off of the apps.
  statusLabel: {
    type: String,
    default: '',
  },
  statusColor: {
    type: String,
    default: 'slate',
  },
});

const getters = useStoreGetters();
const accountId = getters.getCurrentAccountId;

const { t } = useI18n();
const { replaceInstallationName } = useBranding();

const integrationStatus = computed(() => {
  if (props.statusLabel) return props.statusLabel;
  return props.enabled
    ? t('INTEGRATION_APPS.STATUS.ENABLED')
    : t('INTEGRATION_APPS.STATUS.DISABLED');
});

const integrationStatusColor = computed(() => {
  if (props.statusLabel) return props.statusColor;
  return props.enabled ? 'teal' : 'slate';
});

const SVG_LOGOS = ['stripe', 'external_contact_lookup', 'weather_forecast'];
const isSvgLogo = computed(() => SVG_LOGOS.includes(props.id));
const logoExtension = computed(() => (isSvgLogo.value ? 'svg' : 'png'));

const actionURL = computed(
  () =>
    props.to ||
    frontendURL(`accounts/${accountId.value}/settings/integrations/${props.id}`)
);
</script>

<template>
  <div
    class="flex flex-col flex-1 p-4 m-px outline outline-n-container outline-1 bg-n-card rounded-xl min-w-0"
    :data-testid="`integration-card-${id}`"
  >
    <div class="flex items-start justify-between">
      <div
        v-if="icon"
        class="flex items-center justify-center mb-2 border shadow-sm size-12 rounded-md border-n-weak bg-n-alpha-3"
      >
        <span :class="icon" class="size-6 text-n-slate-12" />
      </div>
      <div v-else class="flex h-12 w-12 mb-2">
        <img
          :src="`/dashboard/images/integrations/${id}.${logoExtension}`"
          :alt="name"
          class="rounded-md border border-n-weak shadow-sm block dark:hidden"
          :class="
            isSvgLogo ? 'size-12 p-1.5 bg-white' : 'max-w-full bg-n-alpha-3'
          "
        />
        <img
          :src="`/dashboard/images/integrations/${id}-dark.${logoExtension}`"
          :alt="name"
          class="rounded-md border border-n-weak shadow-sm hidden dark:block"
          :class="
            isSvgLogo ? 'size-12 p-1.5 bg-n-solid-3' : 'max-w-full bg-n-alpha-2'
          "
        />
      </div>
      <Label
        v-if="!icon || statusLabel"
        :label="integrationStatus"
        :color="integrationStatusColor"
        compact
      />
    </div>
    <div class="flex flex-col m-0 flex-1">
      <div
        class="font-medium mb-2 text-n-slate-12 flex justify-between items-center gap-2 min-w-0"
      >
        <span class="text-heading-3 text-n-slate-12 min-w-0 break-words">
          {{ name }}
        </span>
        <router-link :to="actionURL" class="flex-shrink-0">
          <Button
            :label="$t('INTEGRATION_APPS.CONFIGURE')"
            icon="i-woot-settings"
            link
            xs
          />
        </router-link>
      </div>
      <p class="text-n-slate-11 text-body-main">
        {{ replaceInstallationName(description) }}
      </p>
    </div>
  </div>
</template>
