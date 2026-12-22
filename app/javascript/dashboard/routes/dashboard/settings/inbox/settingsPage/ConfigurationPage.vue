<script>
import { mapGetters } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { useWhatsappEmbeddedSignup } from 'dashboard/composables/useWhatsappEmbeddedSignup';
import whatsappChannel from 'dashboard/api/channel/whatsappChannel';
import inboxMixin from 'shared/mixins/inboxMixin';
import SettingsFieldSection from 'dashboard/components-next/Settings/SettingsFieldSection.vue';
import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import SettingsAccordion from 'dashboard/components-next/Settings/SettingsAccordion.vue';
import ImapSettings from '../ImapSettings.vue';
import SmtpSettings from '../SmtpSettings.vue';
import { useVuelidate } from '@vuelidate/core';
import { required } from '@vuelidate/validators';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import TextArea from 'next/textarea/TextArea.vue';
import { sanitizeAllowedDomains } from 'dashboard/helper/URLHelper';
import WhatsappBusinessManagementToken from './WhatsappBusinessManagementToken.vue';
import HmacSecretKey from './components/HmacSecretKey.vue';
import WebhookUrlField from '../components/WebhookUrlField.vue';
import WhatsappSecretField from '../components/WhatsappSecretField.vue';
import WhatsappMetaAppField from '../components/WhatsappMetaAppField.vue';
import InboxHealthAPI from 'dashboard/api/inboxHealth';
import WahaConnection from '../channels/waha/WahaConnection.vue';
import { WHATSAPP_WEB_PROVIDER_NAMES } from 'shared/constants/whatsappWeb';

export default {
  components: {
    SettingsFieldSection,
    WebhookUrlField,
    WhatsappSecretField,
    WhatsappMetaAppField,
    SettingsToggleSection,
    SettingsAccordion,
    ImapSettings,
    SmtpSettings,
    NextButton,
    Banner,
    TextArea,
    WhatsappBusinessManagementToken,
    HmacSecretKey,
    WahaConnection,
  },
  mixins: [inboxMixin],
  props: {
    inbox: {
      type: Object,
      default: () => ({}),
    },
  },
  setup() {
    const { runEmbeddedSignup } = useWhatsappEmbeddedSignup();
    return { v$: useVuelidate(), runEmbeddedSignup };
  },
  data() {
    return {
      hmacMandatory: false,
      allowMobileWebview: false,
      whatsAppInboxAPIKey: '',
      whatsAppAppSecret: '',
      metaAppId: '',
      appSecretMismatch: null,
      isSavingAppSecret: false,
      isSyncingTemplates: false,
      allowedDomains: '',
      isUpdatingAllowedDomains: false,
      isSettingDefaults: false,
      isReconfiguring: false,
    };
  },
  validations: {
    whatsAppInboxAPIKey: { required },
    whatsAppAppSecret: { required },
  },
  computed: {
    ...mapGetters({
      isOnChatwootCloud: 'globalConfig/isOnChatwootCloud',
    }),
    whatsappWebProviderName() {
      return WHATSAPP_WEB_PROVIDER_NAMES[this.inbox.provider] || 'WAHA';
    },
    isEmbeddedSignupWhatsApp() {
      return this.inbox.provider_config?.source === 'embedded_signup';
    },
    isManualWhatsAppCloud() {
      return (
        this.inbox.provider === 'whatsapp_cloud' &&
        !this.isEmbeddedSignupWhatsApp
      );
    },
    maskedWhatsAppApiKey() {
      const lastDigits = this.inbox.api_key_last_digits;
      return lastDigits ? `••••••••${lastDigits}` : '••••••••';
    },
    appSecretMismatchApp() {
      return this.appLabel(this.appSecretMismatch?.app);
    },
    appSecretMismatchOwner() {
      return this.appLabel(this.appSecretMismatch?.owner);
    },
    isWhatsAppAppSecretMissing() {
      return !this.inbox.app_secret_configured;
    },
    showWhatsAppReconfigure() {
      return this.isEmbeddedSignupWhatsApp;
    },
    // Last time the templates were fetched from WhatsApp (or Twilio).
    templatesLastSyncText() {
      const value =
        this.inbox.message_templates_last_updated ||
        this.inbox.content_templates_last_updated;
      if (!value) return '';
      const locale = (this.$i18n?.locale || '').replace('_', '-') || undefined;
      const date = new Intl.DateTimeFormat(locale, {
        dateStyle: 'medium',
        timeStyle: 'short',
      }).format(new Date(value));
      return this.$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_LAST_SYNC', {
        date,
      });
    },
  },
  watch: {
    inbox() {
      this.setDefaults();
    },
    allowMobileWebview() {
      if (!this.isSettingDefaults) this.handleMobileWebviewFlag();
    },
    hmacMandatory() {
      if (!this.isSettingDefaults && this.isAWebWidgetInbox)
        this.handleHmacFlag();
    },
  },
  mounted() {
    this.setDefaults();
  },
  methods: {
    // Flows of every number are in "Flows do WhatsApp"; this opens it filtered.
    openFlows() {
      this.$router.push({
        name: 'settings_whatsapp_flows',
        params: { accountId: this.$route.params.accountId },
        query: { inbox_id: this.inbox.id },
      });
    },
    setDefaults() {
      this.isSettingDefaults = true;
      this.hmacMandatory = this.inbox.hmac_mandatory || false;
      this.allowMobileWebview = (
        this.inbox.selected_feature_flags || []
      ).includes('allow_mobile_webview');
      this.allowedDomains = this.inbox.allowed_domains || '';
      this.$nextTick(() => {
        this.isSettingDefaults = false;
      });
    },
    handleHmacFlag() {
      this.updateInbox();
    },
    async updateInbox() {
      try {
        const payload = {
          id: this.inbox.id,
          formData: false,
          channel: {
            hmac_mandatory: this.hmacMandatory,
          },
        };
        await this.$store.dispatch('inboxes/updateInbox', payload);
        useAlert(this.$t('INBOX_MGMT.EDIT.API.SUCCESS_MESSAGE'));
      } catch (error) {
        useAlert(this.$t('INBOX_MGMT.EDIT.API.ERROR_MESSAGE'));
      }
    },
    async handleMobileWebviewFlag() {
      try {
        const currentFlags = this.inbox.selected_feature_flags || [];
        const selectedFlags = this.allowMobileWebview
          ? [...currentFlags, 'allow_mobile_webview']
          : currentFlags.filter(f => f !== 'allow_mobile_webview');

        const payload = {
          id: this.inbox.id,
          formData: false,
          channel: {
            selected_feature_flags: selectedFlags,
          },
        };
        await this.$store.dispatch('inboxes/updateInbox', payload);
        useAlert(this.$t('INBOX_MGMT.EDIT.API.SUCCESS_MESSAGE'));
      } catch (error) {
        useAlert(this.$t('INBOX_MGMT.EDIT.API.ERROR_MESSAGE'));
      }
    },
    async updateAllowedDomains() {
      this.isUpdatingAllowedDomains = true;
      const sanitizedAllowedDomains = sanitizeAllowedDomains(
        this.allowedDomains
      );
      try {
        const payload = {
          id: this.inbox.id,
          formData: false,
          channel: {
            allowed_domains: sanitizedAllowedDomains,
          },
        };
        await this.$store.dispatch('inboxes/updateInbox', payload);
        this.allowedDomains = sanitizedAllowedDomains;
        useAlert(this.$t('INBOX_MGMT.EDIT.API.SUCCESS_MESSAGE'));
      } catch (error) {
        useAlert(this.$t('INBOX_MGMT.EDIT.API.ERROR_MESSAGE'));
      } finally {
        this.isUpdatingAllowedDomains = false;
      }
    },
    async updateWhatsAppInboxAPIKey() {
      try {
        const payload = {
          id: this.inbox.id,
          formData: false,
          channel: {},
        };

        payload.channel.provider_config = {
          ...this.inbox.provider_config,
          api_key: this.whatsAppInboxAPIKey,
        };

        await this.$store.dispatch('inboxes/updateInbox', payload);
        this.whatsAppInboxAPIKey = '';
        useAlert(this.$t('INBOX_MGMT.EDIT.API.SUCCESS_MESSAGE'));
      } catch (error) {
        useAlert(this.$t('INBOX_MGMT.EDIT.API.ERROR_MESSAGE'));
      }
    },
    appLabel(app) {
      if (!app?.id) return '';
      return app.name ? `${app.name} (ID ${app.id})` : `ID ${app.id}`;
    },
    // With an App ID the secret is saved only when Meta confirms it belongs to
    // that app; without one it is saved as before (nothing to check against).
    async updateWhatsAppAppSecret() {
      const appId = (this.metaAppId || '').trim();
      if (!appId) {
        await this.saveWhatsAppAppSecretUnchecked();
        return;
      }
      this.isSavingAppSecret = true;
      this.appSecretMismatch = null;
      try {
        const { data } = await InboxHealthAPI.updateMetaApp(this.inbox.id, {
          app_id: appId,
          app_secret: this.whatsAppAppSecret,
        });
        this.whatsAppAppSecret = '';
        this.$refs.metaAppField?.apply?.(data);
        await this.$store.dispatch('inboxes/getItem', this.inbox.id);
        useAlert(
          this.$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_APP_SECRET_CHECKED', {
            app: this.appLabel({ id: data.app_id, name: data.app_name }),
          })
        );
      } catch (error) {
        const body = error?.response?.data || {};
        if (body.error === 'secret_mismatch') {
          this.appSecretMismatch = body;
        } else if (body.error === 'meta_unavailable') {
          useAlert(
            this.$t(
              'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_APP_SECRET_META_UNAVAILABLE'
            )
          );
        } else if (body.error === 'invalid_app_id') {
          useAlert(
            this.$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_META_APP_INVALID')
          );
        } else {
          useAlert(this.$t('INBOX_MGMT.EDIT.API.ERROR_MESSAGE'));
        }
      } finally {
        this.isSavingAppSecret = false;
      }
    },
    // The secret typed belongs to another app of the WhatsApp account: use it.
    async useAppSecretOwner() {
      const ownerId = this.appSecretMismatch?.owner?.id;
      if (!ownerId) return;
      this.metaAppId = ownerId;
      await this.updateWhatsAppAppSecret();
    },
    async saveWhatsAppAppSecretUnchecked() {
      try {
        const payload = {
          id: this.inbox.id,
          formData: false,
          channel: {
            provider_config: {
              ...this.inbox.provider_config,
              app_secret: this.whatsAppAppSecret,
            },
          },
        };

        await this.$store.dispatch('inboxes/updateInbox', payload);
        this.whatsAppAppSecret = '';
        useAlert(this.$t('INBOX_MGMT.EDIT.API.SUCCESS_MESSAGE'));
      } catch (error) {
        useAlert(this.$t('INBOX_MGMT.EDIT.API.ERROR_MESSAGE'));
      }
    },
    async reconfigureWhatsApp() {
      this.isReconfiguring = true;
      try {
        const credentials = await this.runEmbeddedSignup();
        // User dismissed the Meta popup without completing signup.
        if (!credentials) return;

        await whatsappChannel.reauthorizeWhatsApp({
          inboxId: this.inbox.id,
          ...credentials,
        });
        useAlert(
          this.$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_RECONFIGURE_SUCCESS')
        );
      } catch (error) {
        useAlert(
          this.$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_RECONFIGURE_ERROR')
        );
      } finally {
        this.isReconfiguring = false;
      }
    },
    async syncTemplates() {
      this.isSyncingTemplates = true;
      try {
        await this.$store.dispatch('inboxes/syncTemplates', this.inbox.id);
        useAlert(
          this.$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_SUCCESS')
        );
      } catch (error) {
        useAlert(
          this.$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_ERROR', {
            reason: this.templatesSyncErrorReason(error),
          })
        );
      } finally {
        this.isSyncingTemplates = false;
      }
    },
    // Why the sync was refused, in the person's language.
    templatesSyncErrorReason(error) {
      const status = error?.response?.status;
      if (status === 401 || status === 403) {
        return this.$t(
          'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_REASONS.NOT_ALLOWED'
        );
      }
      if (status === 404) {
        return this.$t(
          'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_REASONS.NOT_FOUND'
        );
      }
      if (status === 422) {
        return this.$t(
          'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_REASONS.NOT_WHATSAPP'
        );
      }
      if (!error?.response) {
        return this.$t(
          'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_REASONS.NO_CONNECTION'
        );
      }
      return this.$t(
        'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_REASONS.SERVER'
      );
    },
  },
};
</script>

<template>
  <div v-if="isATwilioChannel">
    <SettingsFieldSection
      :label="$t('INBOX_MGMT.ADD.TWILIO.API_CALLBACK.TITLE')"
      :help-text="$t('INBOX_MGMT.ADD.TWILIO.API_CALLBACK.SUBTITLE')"
    >
      <woot-code :script="inbox.callback_webhook_url" lang="html" />
    </SettingsFieldSection>
    <SettingsFieldSection
      v-if="isATwilioWhatsAppChannel"
      :label="$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_TITLE')"
      :help-text="
        $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_SUBHEADER')
      "
    >
      <NextButton :disabled="isSyncingTemplates" @click="syncTemplates">
        {{ $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_BUTTON') }}
      </NextButton>
      <p
        v-if="templatesLastSyncText"
        class="mt-2 mb-0 text-xs text-n-slate-11"
        data-test-id="templates-last-sync"
      >
        {{ templatesLastSyncText }}
      </p>
    </SettingsFieldSection>
  </div>

  <div v-else-if="isALineChannel">
    <SettingsFieldSection
      :label="$t('INBOX_MGMT.ADD.LINE_CHANNEL.API_CALLBACK.TITLE')"
      :help-text="$t('INBOX_MGMT.ADD.LINE_CHANNEL.API_CALLBACK.SUBTITLE')"
    >
      <woot-code :script="inbox.callback_webhook_url" lang="html" />
    </SettingsFieldSection>
  </div>
  <div v-else-if="isAWebWidgetInbox">
    <div class="space-y-4">
      <SettingsToggleSection
        :header="$t('INBOX_MGMT.SETTINGS_POPUP.ALLOWED_DOMAINS.TITLE')"
        :description="
          $t('INBOX_MGMT.SETTINGS_POPUP.ALLOWED_DOMAINS.DESCRIPTION')
        "
        hide-toggle
      >
        <template #editor>
          <TextArea
            v-model="allowedDomains"
            :placeholder="
              $t('INBOX_MGMT.SETTINGS_POPUP.ALLOWED_DOMAINS.PLACEHOLDER')
            "
            auto-height
            resize
            class="w-full [&>div]:!bg-transparent [&>div]:!border-none [&>div]:!border-0 [&>div]:px-0 [&>div]:pb-0 [&>div]:pt-0"
          />
          <div class="mt-3 flex justify-end">
            <NextButton
              :label="$t('INBOX_MGMT.SETTINGS_POPUP.UPDATE')"
              :is-loading="isUpdatingAllowedDomains"
              @click="updateAllowedDomains"
            />
          </div>
        </template>
      </SettingsToggleSection>
      <SettingsToggleSection
        v-model="allowMobileWebview"
        :header="$t('INBOX_MGMT.SETTINGS_POPUP.ALLOW_MOBILE_WEBVIEW.LABEL')"
        :description="
          $t('INBOX_MGMT.SETTINGS_POPUP.ALLOW_MOBILE_WEBVIEW.SUBTITLE')
        "
      />
    </div>

    <SettingsAccordion
      :title="$t('INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.TITLE')"
      class="mt-6"
    >
      <SettingsToggleSection
        :header="$t('INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.TITLE')"
        :description="
          $t('INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.DESCRIPTION')
        "
        hide-toggle
      >
        <template #editor>
          <p class="mb-1 text-sm font-medium text-n-slate-12">
            {{ $t('INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.SECRET_KEY') }}
          </p>
          <HmacSecretKey :inbox="inbox" />
          <p class="mt-1.5 text-label-small text-n-slate-11">
            {{ $t('INBOX_MGMT.SETTINGS_POPUP.HMAC_DESCRIPTION') }}
            <a
              target="_blank"
              rel="noopener noreferrer"
              href="https://www.chatwoot.com/docs/product/channels/live-chat/sdk/identity-validation/"
              class="text-n-blue-11 hover:underline text-label-small"
            >
              {{
                $t('INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.VIEW_DOCS')
              }}
            </a>
          </p>
        </template>
      </SettingsToggleSection>

      <SettingsToggleSection
        v-model="hmacMandatory"
        :header="
          $t('INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.REQUIRE_LABEL')
        "
        :description="
          $t(
            'INBOX_MGMT.SETTINGS_POPUP.IDENTITY_VALIDATION.REQUIRE_DESCRIPTION'
          )
        "
      />
    </SettingsAccordion>
  </div>
  <div v-else-if="isAPIInbox">
    <SettingsFieldSection
      :label="$t('INBOX_MGMT.SETTINGS_POPUP.INBOX_IDENTIFIER')"
      :help-text="$t('INBOX_MGMT.SETTINGS_POPUP.INBOX_IDENTIFIER_SUB_TEXT')"
    >
      <woot-code :script="inbox.inbox_identifier" />
    </SettingsFieldSection>

    <SettingsFieldSection
      :label="$t('INBOX_MGMT.SETTINGS_POPUP.HMAC_VERIFICATION')"
      :help-text="$t('INBOX_MGMT.SETTINGS_POPUP.HMAC_DESCRIPTION')"
    >
      <HmacSecretKey :inbox="inbox" />
    </SettingsFieldSection>
    <SettingsFieldSection
      :label="$t('INBOX_MGMT.SETTINGS_POPUP.HMAC_MANDATORY_VERIFICATION')"
      :help-text="$t('INBOX_MGMT.SETTINGS_POPUP.HMAC_MANDATORY_DESCRIPTION')"
    >
      <div class="flex gap-2 items-center">
        <input
          id="hmacMandatory"
          v-model="hmacMandatory"
          type="checkbox"
          @change="handleHmacFlag"
        />
        <label for="hmacMandatory" class="text-body-main text-n-slate-12">
          {{ $t('INBOX_MGMT.EDIT.ENABLE_HMAC.LABEL') }}
        </label>
      </div>
    </SettingsFieldSection>
  </div>
  <div v-else-if="isAnEmailChannel">
    <!-- Forward-to-email is hidden on purpose: this install receives mail only through IMAP. -->
    <ImapSettings :inbox="inbox" />
    <SmtpSettings :inbox="inbox" />
  </div>
  <div v-else-if="isAWahaWhatsAppChannel">
    <SettingsFieldSection
      :label="
        $t('INBOX_MGMT.WAHA.SETTINGS_TITLE', {
          provider: whatsappWebProviderName,
        })
      "
      :help-text="$t('INBOX_MGMT.WAHA.SETTINGS_DESCRIPTION')"
    >
      <WahaConnection :inbox-id="inbox.id" :phone-number="inbox.phone_number" />
    </SettingsFieldSection>
  </div>
  <div v-else-if="isAWhatsAppChannel && !isATwilioChannel">
    <div v-if="inbox.provider_config">
      <!-- One URL and one verify token for every number. The token is set in Super Admin and shown here on demand. -->
      <SettingsFieldSection
        v-if="isAWhatsAppCloudChannel && inbox.callback_webhook_url"
        :label="$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_WEBHOOK_URL_TITLE')"
        :help-text="
          $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_WEBHOOK_URL_SUBHEADER')
        "
      >
        <WebhookUrlField :url="inbox.callback_webhook_url" />
      </SettingsFieldSection>
      <SettingsFieldSection
        v-if="isAWhatsAppCloudChannel && inbox.callback_webhook_url"
        :label="$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_WEBHOOK_TOKEN_TITLE')"
        :help-text="
          $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_WEBHOOK_TOKEN_SUBHEADER')
        "
      >
        <WhatsappSecretField
          v-if="inbox.webhook_verify_token_configured"
          :inbox-id="inbox.id"
          field="webhook_verify_token"
        />
        <Banner v-else color="amber" data-test-id="webhook-token-missing">
          {{ $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_WEBHOOK_TOKEN_MISSING') }}
        </Banner>
      </SettingsFieldSection>
      <!-- Embedded Signup Section -->
      <template v-if="isEmbeddedSignupWhatsApp">
        <SettingsFieldSection
          v-if="showWhatsAppReconfigure"
          :label="
            $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_EMBEDDED_SIGNUP_TITLE')
          "
          :help-text="
            $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_EMBEDDED_SIGNUP_DESCRIPTION')
          "
        >
          <NextButton
            :is-loading="isReconfiguring"
            :disabled="isReconfiguring"
            @click="reconfigureWhatsApp"
          >
            {{ $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_RECONFIGURE_BUTTON') }}
          </NextButton>
        </SettingsFieldSection>
      </template>

      <!-- Manual Setup Section -->
      <template v-else-if="!isEmbeddedSignupWhatsApp">
        <SettingsFieldSection
          :label="$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_SECTION_TITLE')"
          :help-text="
            $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_SECTION_SUBHEADER')
          "
        >
          <!-- Masked: the inbox API sends only the last digits; the eye or Copy fetches the full token on demand. -->
          <WhatsappSecretField
            :inbox-id="inbox.id"
            field="api_key"
            :mask="maskedWhatsAppApiKey"
          />
        </SettingsFieldSection>
        <SettingsFieldSection
          :label="$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_SECTION_UPDATE_TITLE')"
          :help-text="
            $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_SECTION_UPDATE_SUBHEADER')
          "
        >
          <div
            class="flex flex-1 justify-between items-center whatsapp-settings--content"
          >
            <woot-input
              v-model="whatsAppInboxAPIKey"
              type="password"
              autocomplete="new-password"
              data-test-id="whatsapp-api-key-input"
              class="flex-1 mr-2 [&>input]:!mb-0"
              :placeholder="
                $t(
                  'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_SECTION_UPDATE_PLACEHOLDER'
                )
              "
            />
            <NextButton
              :disabled="v$.whatsAppInboxAPIKey.$invalid"
              @click="updateWhatsAppInboxAPIKey"
            >
              {{
                $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_SECTION_UPDATE_BUTTON')
              }}
            </NextButton>
          </div>
        </SettingsFieldSection>
        <SettingsFieldSection
          v-if="isManualWhatsAppCloud"
          :label="$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_META_APP_TITLE')"
          :help-text="
            $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_META_APP_SUBHEADER')
          "
        >
          <WhatsappMetaAppField
            ref="metaAppField"
            :key="inbox.id"
            v-model="metaAppId"
            :inbox-id="inbox.id"
          />
        </SettingsFieldSection>
        <SettingsFieldSection
          v-if="isManualWhatsAppCloud"
          :label="$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_APP_SECRET_TITLE')"
          :help-text="
            $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_APP_SECRET_SUBHEADER')
          "
        >
          <Banner
            v-if="isWhatsAppAppSecretMissing"
            color="amber"
            class="mb-3"
            data-test-id="app-secret-missing"
          >
            {{ $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_APP_SECRET_MISSING') }}
          </Banner>
          <WhatsappSecretField
            v-else
            class="mb-3"
            :inbox-id="inbox.id"
            field="app_secret"
          />
          <div
            class="flex flex-1 justify-between items-center whatsapp-settings--content"
          >
            <woot-input
              v-model="whatsAppAppSecret"
              type="password"
              autocomplete="new-password"
              data-test-id="whatsapp-app-secret-input"
              class="flex-1 mr-2 [&>input]:!mb-0"
              :placeholder="
                $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_APP_SECRET_PLACEHOLDER')
              "
            />
            <NextButton
              :disabled="v$.whatsAppAppSecret.$invalid || isSavingAppSecret"
              :is-loading="isSavingAppSecret"
              data-testid="whatsapp-app-secret-save"
              @click="updateWhatsAppAppSecret"
            >
              {{
                $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_SECTION_UPDATE_BUTTON')
              }}
            </NextButton>
          </div>
          <p
            v-if="!metaAppId"
            class="mt-2 mb-0 text-label-small text-n-slate-11 break-words"
            data-test-id="app-secret-needs-app-id"
          >
            {{
              $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_APP_SECRET_NEEDS_APP_ID')
            }}
          </p>
          <Banner
            v-if="appSecretMismatch"
            color="ruby"
            class="mt-3"
            data-test-id="app-secret-mismatch"
          >
            <div class="flex flex-col gap-2 min-w-0">
              <span class="break-words">
                {{
                  $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_APP_SECRET_MISMATCH', {
                    app: appSecretMismatchApp,
                  })
                }}
              </span>
              <template v-if="appSecretMismatchOwner">
                <span class="break-words">
                  {{
                    $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_APP_SECRET_OWNER', {
                      owner: appSecretMismatchOwner,
                    })
                  }}
                </span>
                <NextButton
                  sm
                  faded
                  ruby
                  class="self-start max-w-full !h-auto min-h-8 py-1.5"
                  data-testid="app-secret-use-owner"
                  :disabled="isSavingAppSecret"
                  @click="useAppSecretOwner"
                >
                  <span class="whitespace-normal text-start break-words">
                    {{
                      $t(
                        'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_APP_SECRET_USE_OWNER',
                        { owner: appSecretMismatchOwner }
                      )
                    }}
                  </span>
                </NextButton>
              </template>
            </div>
          </Banner>
        </SettingsFieldSection>
      </template>
      <WhatsappBusinessManagementToken
        v-if="
          isOnChatwootCloud &&
          inbox.provider === 'whatsapp_cloud' &&
          isEmbeddedSignupWhatsApp
        "
        :inbox="inbox"
      />
      <SettingsFieldSection
        :label="$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_TITLE')"
        :help-text="
          $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_SUBHEADER')
        "
      >
        <NextButton :disabled="isSyncingTemplates" @click="syncTemplates">
          {{ $t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_BUTTON') }}
        </NextButton>
        <p
          v-if="templatesLastSyncText"
          class="mt-2 mb-0 text-xs text-n-slate-11"
          data-test-id="templates-last-sync"
        >
          {{ templatesLastSyncText }}
        </p>
      </SettingsFieldSection>
      <SettingsFieldSection
        v-if="inbox.provider === 'whatsapp_cloud'"
        :label="$t('WHATSAPP_FLOWS.PAGE.TITLE')"
        :help-text="$t('WHATSAPP_FLOWS.PAGE.INBOX_LINK_HINT')"
      >
        <NextButton
          faded
          icon="i-lucide-workflow"
          data-test-id="inbox-flows-link"
          @click="openFlows"
        >
          {{ $t('WHATSAPP_FLOWS.PAGE.INBOX_LINK') }}
        </NextButton>
      </SettingsFieldSection>
    </div>
  </div>
</template>

<style lang="scss" scoped>
.whatsapp-settings--content {
  :deep(input) {
    margin-bottom: 0;
  }
}
</style>
