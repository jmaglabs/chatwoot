<script>
import PageHeader from '../../SettingsSubPageHeader.vue';
import BandwidthSms from './BandwidthSms.vue';
import Twilio from './Twilio.vue';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import { useAccountModules } from 'dashboard/composables/useAccountModules';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

// Twilio SMS belongs to the Twilio resource, Bandwidth to the SMS resource
// (Super Admin > Recursos); a provider that is off leaves the list.
export default {
  components: {
    PageHeader,
    Twilio,
    BandwidthSms,
    Banner,
  },
  setup() {
    const { isModuleOn } = useAccountModules();
    return { isModuleOn };
  },
  data() {
    return {
      provider: 'twilio',
    };
  },
  computed: {
    providers() {
      return [
        {
          value: 'twilio',
          label: this.$t('INBOX_MGMT.ADD.SMS.PROVIDERS.TWILIO'),
          on: this.isModuleOn(FEATURE_FLAGS.CHANNEL_TWILIO),
        },
        {
          value: '360dialog',
          label: this.$t('INBOX_MGMT.ADD.SMS.PROVIDERS.BANDWIDTH'),
          on: this.isModuleOn(FEATURE_FLAGS.CHANNEL_SMS),
        },
      ].filter(provider => provider.on);
    },
    selectedProvider() {
      const values = this.providers.map(provider => provider.value);
      return values.includes(this.provider) ? this.provider : values[0];
    },
    offMessage() {
      return this.$t('ACCOUNT_MODULES.RESOURCE_OFF.CREATE', {
        module: this.$t('ACCOUNT_MODULES.NAMES.channel_sms'),
      });
    },
  },
};
</script>

<template>
  <div class="h-full w-full p-6 col-span-6">
    <PageHeader
      :header-title="$t('INBOX_MGMT.ADD.SMS.TITLE')"
      :header-content="$t('INBOX_MGMT.ADD.SMS.DESC')"
    />
    <Banner
      v-if="!providers.length"
      color="amber"
      class="w-full"
      data-test-id="sms-provider-off"
    >
      <span class="min-w-0 break-words">{{ offMessage }}</span>
    </Banner>
    <template v-else>
      <div class="flex-shrink-0 flex-grow-0">
        <label>
          {{ $t('INBOX_MGMT.ADD.SMS.PROVIDERS.LABEL') }}
          <select
            :value="selectedProvider"
            @change="provider = $event.target.value"
          >
            <option
              v-for="option in providers"
              :key="option.value"
              :value="option.value"
            >
              {{ option.label }}
            </option>
          </select>
        </label>
      </div>
      <Twilio v-if="selectedProvider === 'twilio'" type="sms" />
      <BandwidthSms v-else />
    </template>
  </div>
</template>
