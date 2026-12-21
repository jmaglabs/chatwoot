<script setup>
import { computed } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useI18n, I18nT } from 'vue-i18n';
import Twilio from './Twilio.vue';
import ThreeSixtyDialogWhatsapp from './360DialogWhatsapp.vue';
import CloudWhatsapp from './CloudWhatsapp.vue';
import WhatsappManualSetup from './WhatsappManualSetup.vue';
import WhatsappEmbeddedSignup from './WhatsappEmbeddedSignup.vue';
import WahaWhatsapp from './waha/WahaWhatsapp.vue';
import ChannelSelector from 'dashboard/components/ChannelSelector.vue';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { META_RESTRICTION_STATUS_URL } from 'dashboard/constants/globals';
import { whatsappProviderModule } from 'dashboard/helper/accountModules';
import {
  WHATSAPP_QR_PROVIDERS,
  WHATSAPP_WEB_PROVIDER_NAMES,
} from 'shared/constants/whatsappWeb';

const route = useRoute();
const router = useRouter();
const { t } = useI18n();
const {
  isCloudFeatureEnabled,
  isOnChatwootCloud,
  isMetaInboxCreationDisabled,
  isModuleOn,
} = useAccount();

const PROVIDER_TYPES = {
  WHATSAPP: 'whatsapp',
  TWILIO: 'twilio',
  WHATSAPP_CLOUD: 'whatsapp_cloud',
  WHATSAPP_EMBEDDED: 'whatsapp_embedded',
  WHATSAPP_MANUAL: 'whatsapp_manual',
  THREE_SIXTY_DIALOG: '360dialog',
  WAHA: 'waha',
  EVOLUTION: 'evolution',
  ZAPI: 'zapi',
  UAZAPI: 'uazapi',
  // Steps of the picker: each one lists the providers of its group.
  OFFICIAL: 'official',
  UNOFFICIAL: 'unofficial',
};

// Only a flag reaches the browser: the WAHA URL and key stay in the Super Admin.
const isWahaAvailable = computed(
  () => window.chatwootConfig?.wahaEnabled === 'true'
);
// Evolution API, Uazapi and Z-API set up in the Super Admin (their keys stay there too).
const availableQrProviders = computed(() => {
  const providers = window.chatwootConfig?.whatsappQrProviders;
  return Array.isArray(providers) ? providers : [];
});
const isQrProviderAvailable = provider =>
  availableQrProviders.value.includes(provider);
const isQrProvider = provider => WHATSAPP_QR_PROVIDERS.includes(provider);

const hasWhatsappAppId = computed(() => {
  return (
    window.chatwootConfig?.whatsappAppId &&
    window.chatwootConfig.whatsappAppId !== 'none'
  );
});

const selectedProvider = computed(() => route.query.provider);

// Each provider belongs to a resource of Super Admin > Recursos; an off one
// leaves the picker and its direct link shows a notice instead of the form.
const isProviderOn = provider => isModuleOn(whatsappProviderModule(provider));
const isEmbeddedOn = computed(() => isProviderOn(PROVIDER_TYPES.WHATSAPP));
const isCloudOn = computed(() => isProviderOn(PROVIDER_TYPES.WHATSAPP_CLOUD));

const showProviderSelection = computed(() => !selectedProvider.value);

const showOfficialSelection = computed(
  () => selectedProvider.value === PROVIDER_TYPES.OFFICIAL
);

const showUnofficialSelection = computed(
  () => selectedProvider.value === PROVIDER_TYPES.UNOFFICIAL
);

const showConfiguration = computed(
  () =>
    Boolean(selectedProvider.value) &&
    !showOfficialSelection.value &&
    !showUnofficialSelection.value
);
const isWhatsappEmbeddedSignupDisabled = computed(
  () => isMetaInboxCreationDisabled.value
);

const hasWhatsappEmbeddedSignup = computed(
  () =>
    hasWhatsappAppId.value &&
    (!isOnChatwootCloud.value ||
      isCloudFeatureEnabled(FEATURE_FLAGS.WHATSAPP_EMBEDDED_SIGNUP_FLOW))
);

const shouldShowWhatsappEmbeddedSignup = computed(
  () =>
    selectedProvider.value === PROVIDER_TYPES.WHATSAPP &&
    hasWhatsappEmbeddedSignup.value
);

const shouldUseManualSetup = computed(
  () =>
    isWhatsappEmbeddedSignupDisabled.value ||
    !hasWhatsappEmbeddedSignup.value ||
    !isEmbeddedOn.value
);

const providerGroupOn = {
  [PROVIDER_TYPES.OFFICIAL]: () => isEmbeddedOn.value || isCloudOn.value,
  [PROVIDER_TYPES.TWILIO]: () => isProviderOn(PROVIDER_TYPES.TWILIO),
  [PROVIDER_TYPES.UNOFFICIAL]: () => isProviderOn(PROVIDER_TYPES.WAHA),
};

const allProviders = computed(() => [
  {
    key: PROVIDER_TYPES.OFFICIAL,
    title: t('INBOX_MGMT.ADD.WHATSAPP.PICKER.OFFICIAL'),
    description: t('INBOX_MGMT.ADD.WHATSAPP.PICKER.OFFICIAL_DESC'),
    icon: 'i-woot-whatsapp',
  },
  {
    key: PROVIDER_TYPES.TWILIO,
    title: t('INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.TWILIO'),
    description: t('INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.TWILIO_DESC'),
    icon: 'i-woot-twilio',
  },
  {
    key: PROVIDER_TYPES.UNOFFICIAL,
    title: t('INBOX_MGMT.ADD.WHATSAPP.PICKER.UNOFFICIAL'),
    description: t('INBOX_MGMT.ADD.WHATSAPP.PICKER.UNOFFICIAL_DESC'),
    icon: 'i-lucide-qr-code',
  },
]);

const availableProviders = computed(() =>
  allProviders.value.filter(provider => providerGroupOn[provider.key]())
);

// Embedded signup is offered only when the Meta app is set in the Super Admin;
// otherwise its card stays visible but disabled, so admins know it exists.
const officialProviderCards = computed(() => [
  {
    key: PROVIDER_TYPES.WHATSAPP,
    title: t('INBOX_MGMT.ADD.WHATSAPP.PICKER.EMBEDDED'),
    description: shouldUseManualSetup.value
      ? t('INBOX_MGMT.ADD.WHATSAPP.PICKER.EMBEDDED_DISABLED')
      : t('INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.WHATSAPP_CLOUD_DESC'),
    icon: 'i-woot-whatsapp',
    disabled: shouldUseManualSetup.value,
    badge: shouldUseManualSetup.value
      ? t('INBOX_MGMT.ADD.WHATSAPP.PICKER.DISABLED')
      : '',
  },
  {
    key: PROVIDER_TYPES.WHATSAPP_MANUAL,
    title: t('INBOX_MGMT.ADD.WHATSAPP.PICKER.MANUAL'),
    description: t(
      'INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.WHATSAPP_CLOUD_MANUAL_SETUP_DESC'
    ),
    icon: 'i-lucide-key-round',
  },
]);

const officialProviders = computed(() =>
  officialProviderCards.value.filter(provider => isProviderOn(provider.key))
);

const unofficialProviderCards = computed(() => [
  {
    key: PROVIDER_TYPES.WAHA,
    title: t('INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.WAHA'),
    description: isWahaAvailable.value
      ? t('INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.WAHA_DESC')
      : t('INBOX_MGMT.ADD.WHATSAPP.PICKER.WAHA_NOT_CONFIGURED'),
    icon: 'i-woot-whatsapp',
    disabled: !isWahaAvailable.value,
    badge: isWahaAvailable.value
      ? ''
      : t('INBOX_MGMT.ADD.WHATSAPP.PICKER.NOT_CONFIGURED'),
    badgeColor: 'amber',
  },
  // Shown even when not set up, so admins know they exist.
  ...[
    { key: PROVIDER_TYPES.EVOLUTION, label: 'EVOLUTION_API' },
    { key: PROVIDER_TYPES.ZAPI, label: 'Z_API' },
    { key: PROVIDER_TYPES.UAZAPI, label: 'UAZAPI' },
  ].map(({ key, label }) => {
    const available = isQrProviderAvailable(key);
    return {
      key,
      title: t(`INBOX_MGMT.ADD.WHATSAPP.PICKER.${label}`),
      description: available
        ? t(`INBOX_MGMT.ADD.WHATSAPP.PICKER.${label}_DESC`)
        : t('INBOX_MGMT.ADD.WHATSAPP.PICKER.QR_NOT_CONFIGURED', {
            provider: WHATSAPP_WEB_PROVIDER_NAMES[key],
          }),
      icon: 'i-lucide-message-circle-more',
      disabled: !available,
      badge: available
        ? ''
        : t('INBOX_MGMT.ADD.WHATSAPP.PICKER.NOT_CONFIGURED'),
      badgeColor: 'amber',
    };
  }),
]);

const unofficialProviders = computed(() =>
  unofficialProviderCards.value.filter(provider => isProviderOn(provider.key))
);

// Group steps check their own cards; a configuration step checks its provider.
const offProviderModule = computed(() => {
  const provider = selectedProvider.value;
  if (!provider) return null;
  if (provider in providerGroupOn) {
    return providerGroupOn[provider]()
      ? null
      : whatsappProviderModule(provider);
  }
  const flag = whatsappProviderModule(provider);
  return isModuleOn(flag) ? null : flag;
});
const offProviderName = computed(() =>
  offProviderModule.value
    ? t(`ACCOUNT_MODULES.NAMES.${offProviderModule.value}`)
    : ''
);

const selectProvider = providerValue => {
  // Without embedded signup there is nothing to choose: go straight to the manual setup.
  const officialTarget =
    shouldUseManualSetup.value && isCloudOn.value
      ? PROVIDER_TYPES.WHATSAPP_MANUAL
      : providerValue;
  const targetProvider = [
    PROVIDER_TYPES.WHATSAPP,
    PROVIDER_TYPES.OFFICIAL,
  ].includes(providerValue)
    ? officialTarget
    : providerValue;

  router.push({
    name: route.name,
    params: route.params,
    query: { provider: targetProvider },
  });
};

const shouldShowCloudWhatsapp = provider => {
  return (
    provider === PROVIDER_TYPES.WHATSAPP_MANUAL ||
    (provider === PROVIDER_TYPES.WHATSAPP &&
      !shouldShowWhatsappEmbeddedSignup.value)
  );
};

const isManualSetup = computed(
  () =>
    showConfiguration.value && shouldShowCloudWhatsapp(selectedProvider.value)
);

const backToProviders = () => {
  router.push({ name: route.name, params: route.params, query: {} });
};

const handleManualLinkClick = () => {
  selectProvider(PROVIDER_TYPES.WHATSAPP_MANUAL);
};
</script>

<template>
  <div class="col-span-6 w-full h-full min-h-0 overflow-y-auto p-6">
    <div v-if="offProviderModule || !availableProviders.length">
      <Banner
        color="amber"
        class="w-full mb-4"
        data-test-id="whatsapp-provider-off"
      >
        <div class="flex items-start gap-3 text-start">
          <Icon
            icon="i-lucide-triangle-alert"
            class="flex-shrink-0 size-4 mt-0.5"
          />
          <span class="min-w-0 break-words">
            {{
              offProviderModule
                ? $t('ACCOUNT_MODULES.RESOURCE_OFF.CREATE', {
                    module: offProviderName,
                  })
                : $t('ACCOUNT_MODULES.RESOURCE_OFF.NO_PROVIDER')
            }}
          </span>
        </div>
      </Banner>
      <button
        v-if="offProviderModule && availableProviders.length"
        type="button"
        class="flex items-center gap-1 text-sm text-n-slate-11 hover:text-n-slate-12"
        @click="backToProviders"
      >
        <Icon icon="i-lucide-arrow-left" class="size-4" />
        {{ $t('INBOX_MGMT.ADD.WHATSAPP.PICKER.BACK') }}
      </button>
    </div>

    <div v-else-if="isManualSetup">
      <Banner
        v-if="
          isWhatsappEmbeddedSignupDisabled &&
          selectedProvider === PROVIDER_TYPES.WHATSAPP_MANUAL
        "
        color="amber"
        class="w-full mb-6"
      >
        <div class="flex items-start gap-3 text-start">
          <Icon
            icon="i-lucide-triangle-alert"
            class="flex-shrink-0 size-4 mt-0.5"
          />
          <span>
            {{ $t('INBOX_MGMT.ADD.WHATSAPP.API.MANUAL_RESTRICTION_WARNING') }}
            <a
              :href="META_RESTRICTION_STATUS_URL"
              class="link underline"
              rel="noopener noreferrer nofollow"
              target="_blank"
            >
              {{ $t('INBOX_MGMT.ADD.WHATSAPP.API.STATUS_LINK') }}
            </a>
          </span>
        </div>
      </Banner>
      <WhatsappManualSetup />
    </div>

    <div v-else-if="showProviderSelection">
      <div class="mb-10 text-left">
        <h1 class="mb-2 text-lg font-medium text-n-slate-12">
          {{ $t('INBOX_MGMT.ADD.WHATSAPP.SELECT_PROVIDER.TITLE') }}
        </h1>
        <p class="text-sm leading-relaxed text-n-slate-11">
          {{ $t('INBOX_MGMT.ADD.WHATSAPP.PICKER.DESCRIPTION') }}
        </p>
      </div>

      <div
        data-test-id="whatsapp-provider-grid"
        class="grid grid-cols-1 gap-6 sm:grid-cols-2 xl:grid-cols-3"
      >
        <ChannelSelector
          v-for="provider in availableProviders"
          :key="provider.key"
          :data-provider="provider.key"
          :title="provider.title"
          :description="provider.description"
          :icon="provider.icon"
          @click="selectProvider(provider.key)"
        />
      </div>
    </div>

    <div v-else-if="showOfficialSelection || showUnofficialSelection">
      <button
        type="button"
        class="flex items-center gap-1 mb-4 text-sm text-n-slate-11 hover:text-n-slate-12"
        @click="backToProviders"
      >
        <Icon icon="i-lucide-arrow-left" class="size-4" />
        {{ $t('INBOX_MGMT.ADD.WHATSAPP.PICKER.BACK') }}
      </button>
      <div class="mb-10 text-left">
        <h1 class="mb-2 text-lg font-medium text-n-slate-12">
          {{
            showOfficialSelection
              ? $t('INBOX_MGMT.ADD.WHATSAPP.PICKER.OFFICIAL_TITLE')
              : $t('INBOX_MGMT.ADD.WHATSAPP.PICKER.UNOFFICIAL_TITLE')
          }}
        </h1>
        <p class="text-sm leading-relaxed text-n-slate-11">
          {{
            showOfficialSelection
              ? $t('INBOX_MGMT.ADD.WHATSAPP.PICKER.OFFICIAL_DESCRIPTION')
              : $t('INBOX_MGMT.ADD.WHATSAPP.PICKER.UNOFFICIAL_DESCRIPTION')
          }}
        </p>
      </div>

      <div
        data-test-id="whatsapp-provider-grid"
        class="grid grid-cols-1 gap-6 sm:grid-cols-2"
        :class="{ 'xl:grid-cols-4': showUnofficialSelection }"
      >
        <ChannelSelector
          v-for="provider in showOfficialSelection
            ? officialProviders
            : unofficialProviders"
          :key="provider.key"
          :data-provider="provider.key"
          :title="provider.title"
          :description="provider.description"
          :icon="provider.icon"
          :badge="provider.badge"
          :badge-color="provider.badgeColor"
          :disabled="provider.disabled"
          @click="provider.disabled || selectProvider(provider.key)"
        />
      </div>
    </div>

    <div v-else-if="showConfiguration">
      <div class="px-6 py-5 rounded-2xl border border-n-weak">
        <div v-if="shouldShowWhatsappEmbeddedSignup">
          <WhatsappEmbeddedSignup
            :is-disabled="isWhatsappEmbeddedSignupDisabled"
            :show-restriction-alert="isWhatsappEmbeddedSignupDisabled"
            :restriction-status-url="META_RESTRICTION_STATUS_URL"
          />

          <!-- Manual setup fallback option -->
          <div class="pt-6 mt-6 border-t border-n-weak">
            <I18nT
              keypath="INBOX_MGMT.ADD.WHATSAPP.EMBEDDED_SIGNUP.MANUAL_FALLBACK"
              tag="p"
              class="text-sm text-n-slate-11"
            >
              <template #link>
                <a
                  href="#"
                  class="underline text-n-brand"
                  @click.prevent="handleManualLinkClick"
                >
                  {{
                    $t(
                      'INBOX_MGMT.ADD.WHATSAPP.EMBEDDED_SIGNUP.MANUAL_LINK_TEXT'
                    )
                  }}
                </a>
              </template>
            </I18nT>
          </div>
        </div>

        <!-- Other providers -->
        <Twilio
          v-else-if="selectedProvider === PROVIDER_TYPES.TWILIO"
          type="whatsapp"
        />
        <ThreeSixtyDialogWhatsapp
          v-else-if="selectedProvider === PROVIDER_TYPES.THREE_SIXTY_DIALOG"
        />
        <WahaWhatsapp
          v-else-if="
            selectedProvider === PROVIDER_TYPES.WAHA && isWahaAvailable
          "
        />
        <WahaWhatsapp
          v-else-if="
            isQrProvider(selectedProvider) &&
            isQrProviderAvailable(selectedProvider)
          "
          :key="selectedProvider"
          :provider="selectedProvider"
        />
        <Banner
          v-else-if="isQrProvider(selectedProvider)"
          color="amber"
          class="w-full"
          data-test-id="whatsapp-qr-not-configured"
        >
          {{
            $t('INBOX_MGMT.ADD.WHATSAPP.PICKER.QR_NOT_CONFIGURED', {
              provider: WHATSAPP_WEB_PROVIDER_NAMES[selectedProvider],
            })
          }}
        </Banner>
        <CloudWhatsapp v-else />
      </div>
    </div>
  </div>
</template>
