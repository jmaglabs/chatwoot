<script>
import { mapGetters } from 'vuex';
import { shouldBeUrl } from 'shared/helpers/Validators';
import { useAlert } from 'dashboard/composables';
import { useVuelidate } from '@vuelidate/core';
import Avatar from 'next/avatar/Avatar.vue';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import SettingIntroBanner from 'dashboard/components/widgets/SettingIntroBanner.vue';
import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import SettingsFieldSection from 'dashboard/components-next/Settings/SettingsFieldSection.vue';
import SettingsAccordion from 'dashboard/components-next/Settings/SettingsAccordion.vue';
import inboxMixin from 'shared/mixins/inboxMixin';
import FacebookReauthorize from './facebook/Reauthorize.vue';
import InstagramReauthorize from './channels/instagram/Reauthorize.vue';
import TiktokReauthorize from './channels/tiktok/Reauthorize.vue';
import DuplicateInboxBanner from './channels/instagram/DuplicateInboxBanner.vue';
import MicrosoftReauthorize from './channels/microsoft/Reauthorize.vue';
import GoogleReauthorize from './channels/google/Reauthorize.vue';
import WhatsappReauthorize from './channels/whatsapp/Reauthorize.vue';
import WahaStatusField from './channels/waha/WahaStatusField.vue';
import { WHATSAPP_WEB_PROVIDER_NAMES } from 'shared/constants/whatsappWeb';
import InboxHealthAPI from 'dashboard/api/inboxHealth';
import PreChatFormSettings from './PreChatForm/Settings.vue';
import AutoMessages from './components/AutoMessages.vue';
import ConfigurationPage from './settingsPage/ConfigurationPage.vue';
import BandwidthConfiguration from './settingsPage/BandwidthConfiguration.vue';
import InboxReconnectionRequired from './components/InboxReconnectionRequired.vue';
import CrmSendGuardsPage from './settingsPage/CrmSendGuardsPage.vue';
import MessengerProfilePage from './settingsPage/MessengerProfilePage.vue';
import WhatsappVoiceCallsPage from './settingsPage/WhatsappVoiceCallsPage.vue';
import TwilioVoiceSettingsPage from './settingsPage/TwilioVoiceSettingsPage.vue';
import CustomerSatisfactionPage from './settingsPage/CustomerSatisfactionPage.vue';
import CollaboratorsPage from './settingsPage/CollaboratorsPage.vue';
import BotConfiguration from './components/BotConfiguration.vue';
import AccountHealth from './components/AccountHealth.vue';
import TwilioHealth from './components/TwilioHealth.vue';
import WhatsappWebhookCheck from './components/WhatsappWebhookCheck.vue';
import WhatsappManualMigrationDialog from './components/WhatsappManualMigrationDialog.vue';
import WhatsappManualMigrationBanner from './components/WhatsappManualMigrationBanner.vue';
import { FEATURE_FLAGS } from '../../../../featureFlags';
import {
  isAccountModuleOff,
  offInboxChannelModule,
} from 'dashboard/helper/accountModules';
import SenderNameExamplePreview from './components/SenderNameExamplePreview.vue';
import LockToSingleConversationPreview from './components/LockToSingleConversationPreview.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import SpinnerLoader from 'dashboard/components-next/spinner/Spinner.vue';
import ChannelName from './components/ChannelName.vue';
import SocialConnection from './components/SocialConnection.vue';
import {
  getInboxIconByType,
  getInboxIdentifier,
  INBOX_TYPES,
} from 'dashboard/helper/inbox';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { LocalStorage } from 'shared/helpers/localStorage';
import Editor from 'dashboard/components-next/Editor/Editor.vue';
import ColorPicker from 'dashboard/components-next/colorpicker/ColorPicker.vue';
import SelectInput from 'dashboard/components-next/select/Select.vue';
import Widget from 'dashboard/modules/widget-preview/components/Widget.vue';
import AccessToken from 'dashboard/routes/dashboard/settings/profile/AccessToken.vue';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { META_RESTRICTION_STATUS_URL } from 'dashboard/constants/globals';
import { autoReplyDelivery } from './helpers/autoReplyDelivery';
import {
  inboxSyncProblem,
  syncReasonKey,
} from '../../webmail/helpers/syncStatus';

// Tabs merged into another one (21/12/2026): old address -> tab that has it
// now. The old key is also the id of its section, so the page scrolls to it.
// The WhatsApp account health moved to the "Perfil" tab on 22/12/2026.
export const TAB_ALIASES = {
  'business-hours': 'auto-messages',
  'bot-configuration': 'collaborators',
  'whatsapp-health': 'profile',
  'twilio-health': 'configuration',
  'crm-send-guards': 'configuration',
};

export default {
  components: {
    Banner,
    WahaStatusField,
    BotConfiguration,
    ChannelName,
    SocialConnection,
    CollaboratorsPage,
    ConfigurationPage,
    BandwidthConfiguration,
    InboxReconnectionRequired,
    CrmSendGuardsPage,
    MessengerProfilePage,
    WhatsappVoiceCallsPage,
    TwilioVoiceSettingsPage,
    CustomerSatisfactionPage,
    FacebookReauthorize,
    PreChatFormSettings,
    SettingIntroBanner,
    SettingsToggleSection,
    SettingsFieldSection,
    SettingsAccordion,
    AutoMessages,
    SenderNameExamplePreview,
    LockToSingleConversationPreview,
    MicrosoftReauthorize,
    GoogleReauthorize,
    NextButton,
    SpinnerLoader,
    InstagramReauthorize,
    TiktokReauthorize,
    WhatsappReauthorize,
    DuplicateInboxBanner,
    Editor,
    Avatar,
    ColorPicker,
    SelectInput,
    AccountHealth,
    TwilioHealth,
    WhatsappWebhookCheck,
    WhatsappManualMigrationDialog,
    WhatsappManualMigrationBanner,
    Widget,
    AccessToken,
    Icon,
  },
  mixins: [inboxMixin],
  setup() {
    return { v$: useVuelidate() };
  },
  data() {
    return {
      avatarFile: null,
      avatarUrl: '',
      emailCollectEnabled: false,
      senderNameType: 'friendly',
      businessName: '',
      locktoSingleConversation: false,
      allowMessagesAfterResolved: true,
      continuityViaEmail: true,
      selectedInboxName: '',
      channelWebsiteUrl: '',
      webhookUrl: '',
      channelWelcomeTitle: '',
      channelWelcomeTagline: '',
      selectedFeatureFlags: [],
      replyTime: '',
      selectedTabIndex: 0,
      // Tab asked for in the URL that is not available yet
      pendingTabKey: '',
      selectedPortalSlug: '',
      showBusinessNameInput: false,
      healthData: null,
      isLoadingHealth: false,
      healthError: null,
      isRegisteringWebhook: false,
      isTransferringWhatsAppToManual: false,
      widgetBubblePosition: 'right',
      widgetBubbleType: 'standard',
      widgetBubbleLauncherTitle: '',
    };
  },
  computed: {
    ...mapGetters({
      accountId: 'getCurrentAccountId',
      getAccount: 'accounts/getAccount',
      isFeatureEnabledonAccount: 'accounts/isFeatureEnabledonAccount',
      isOnChatwootCloud: 'globalConfig/isOnChatwootCloud',
      isMetaMessageSendingDisabled: 'globalConfig/isMetaMessageSendingDisabled',
      uiFlags: 'inboxes/getUIFlags',
      portals: 'portals/allPortals',
    }),
    accountName() {
      return this.getAccount(this.accountId)?.name || '';
    },
    isModuleOn() {
      const account = this.getAccount(this.accountId);
      return flag => !isAccountModuleOff(account, flag);
    },
    aiAgentsOn() {
      return this.isModuleOn(FEATURE_FLAGS.AI_AGENTS);
    },
    // The channel of this inbox was turned off in Super Admin > Recursos:
    // the inbox keeps working, only new inboxes of the channel are refused.
    offChannelModule() {
      return offInboxChannelModule(this.getAccount(this.accountId), this.inbox);
    },
    offChannelWarning() {
      if (!this.offChannelModule) return '';
      return this.$t('ACCOUNT_MODULES.RESOURCE_OFF.INBOX_WARNING', {
        module: this.$t(`ACCOUNT_MODULES.NAMES.${this.offChannelModule}`),
      });
    },
    // The email fetch of this inbox keeps failing. A channel that waits for a
    // new sign in has its own banner.
    emailSyncProblem() {
      const code = inboxSyncProblem(this.inbox);
      return code === 'reauthorization' ? '' : code;
    },
    emailSyncWarning() {
      if (!this.emailSyncProblem) return '';
      return this.$t('INBOX_MGMT.EMAIL_SYNC.FAILING', {
        reason: this.$t(syncReasonKey(this.emailSyncProblem)),
      });
    },
    senderNameHelpText() {
      return this.accountName
        ? this.$t('INBOX_MGMT.EDIT.SENDER_NAME_SECTION.ACCOUNT_NAME_HINT', {
            accountName: this.accountName,
          })
        : this.$t(
            'INBOX_MGMT.EDIT.SENDER_NAME_SECTION.ACCOUNT_NAME_HINT_GENERIC'
          );
    },
    isInboundEmailEnabled() {
      return this.isFeatureEnabledonAccount(
        this.accountId,
        FEATURE_FLAGS.INBOUND_EMAILS
      );
    },
    showContinuityToggle() {
      if (this.isInboundEmailEnabled) return true;
      return this.isOnChatwootCloud;
    },
    isContinuityDisabled() {
      return this.isOnChatwootCloud && !this.isInboundEmailEnabled;
    },
    continuityDescription() {
      if (this.isContinuityDisabled) {
        return this.$t(
          'INBOX_MGMT.SETTINGS_POPUP.ENABLE_CONTINUITY_VIA_EMAIL_DISABLED_TEXT'
        );
      }
      return this.$t(
        'INBOX_MGMT.SETTINGS_POPUP.ENABLE_CONTINUITY_VIA_EMAIL_SUB_TEXT'
      );
    },
    selectedTabKey() {
      return this.tabs[this.selectedTabIndex]?.key;
    },
    // AccountHealth renders the structured provider error; TwilioHealth only needs the message.
    healthErrorMessage() {
      return this.healthError?.message || '';
    },
    shouldShowWhatsAppConfiguration() {
      return this.isAWhatsAppCloudChannel;
    },
    isBandwidthInbox() {
      return this.inbox.channel_type === INBOX_TYPES.SMS;
    },
    shouldShowTwilioHealth() {
      return this.isATwilioChannel;
    },
    whatsAppAPIProviderName() {
      if (this.isAWhatsAppCloudChannel) {
        return this.$t('INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.WHATSAPP_CLOUD');
      }
      if (this.is360DialogWhatsAppChannel) {
        return this.$t('INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.360_DIALOG');
      }
      if (this.isAWahaWhatsAppChannel) {
        return (
          WHATSAPP_WEB_PROVIDER_NAMES[this.whatsAppAPIProvider] ||
          this.$t('INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.WAHA')
        );
      }
      if (this.isATwilioWhatsAppChannel) {
        return this.$t('INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.TWILIO');
      }
      return '';
    },
    // Technical data of the channel (tokens, webhook, codes, mail servers).
    showConnectionSection() {
      return (
        this.isATwilioWhatsAppChannel ||
        this.isBandwidthInbox ||
        this.isALineChannel ||
        this.isAPIInbox ||
        (this.isAnEmailChannel && !this.inbox.provider) ||
        this.shouldShowWhatsAppConfiguration ||
        this.isAWebWidgetInbox
      );
    },
    // Health shown in "Conexão e segurança". The WhatsApp Cloud one is in the
    // "Perfil" tab, with the business profile.
    healthSectionKey() {
      if (this.shouldShowTwilioHealth) return 'twilio-health';
      return '';
    },
    // Business profile and account health of the number (WhatsApp Cloud).
    showProfileTab() {
      return !!this.isAWhatsAppCloudChannel;
    },
    // Conexão e segurança › Verificar webhook.
    showWebhookCheck() {
      return !!this.isAWhatsAppCloudChannel;
    },
    isTwilioVoiceInbox() {
      return this.inbox.channel_type === INBOX_TYPES.TWILIO_VOICE;
    },
    showBotSection() {
      return (
        this.isModuleOn(FEATURE_FLAGS.AI_AGENTS) ||
        this.isModuleOn(FEATURE_FLAGS.AGENT_BOTS)
      );
    },
    // "Conexão e segurança"; only the safety brakes when the channel has no
    // technical data nor health to show (WhatsApp QR Code, Telegram...).
    hasConnectionData() {
      return this.showConnectionSection || !!this.healthSectionKey;
    },
    callsTabKey() {
      if (
        this.isAWhatsAppCloudChannel &&
        this.isModuleOn(FEATURE_FLAGS.WHATSAPP_CALLS)
      ) {
        return 'wa-voice-calls';
      }
      if (this.inbox.channel_type === INBOX_TYPES.TWILIO_VOICE) {
        return 'twilio-voice';
      }
      return '';
    },
    // Few tabs with plain names (pedido 21/12/2026): Geral, [Perfil], Quem
    // atende, Saudação e horários, [Início e menu do Messenger], Pesquisa de satisfação, [Formulário antes
    // do chat], Conexão e segurança, [Ligações]. The tabs that were merged
    // keep their address as a section of the new tab (TAB_ALIASES).
    tabs() {
      const tab = (key, name) => ({ key, name: this.$t(name) });
      const tabs = [
        tab('inbox-settings', 'INBOX_MGMT.TABS.GENERAL'),
        this.showProfileTab && tab('profile', 'INBOX_MGMT.TABS.PROFILE'),
        tab('collaborators', 'INBOX_MGMT.TABS.WHO_ANSWERS'),
        tab('auto-messages', 'INBOX_MGMT.TABS.GREETING_AND_HOURS'),
        this.isAFacebookInbox &&
          tab('messenger-profile', 'INBOX_MGMT.TABS.MESSENGER_PROFILE'),
        tab('csat', 'INBOX_MGMT.TABS.SATISFACTION'),
      ].filter(Boolean);
      if (this.isAWebWidgetInbox) {
        tabs.push(tab('pre-chat-form', 'INBOX_MGMT.TABS.PRE_CHAT'));
      }
      tabs.push(
        tab(
          'configuration',
          this.hasConnectionData
            ? 'INBOX_MGMT.TABS.CONNECTION'
            : 'CRM_SEND_GUARDS.TAB'
        )
      );
      if (this.callsTabKey) {
        tabs.push(tab(this.callsTabKey, 'INBOX_MGMT.TABS.CALLS'));
      }
      return tabs;
    },
    // Sections of the open tab, for the "Nesta aba" links. The id of a
    // section is the key of the tab it used to be, when there was one.
    tabSections() {
      const section = (id, label) => ({
        id,
        label: this.$t(`INBOX_MGMT.TAB_SECTIONS.${label}`),
      });
      if (this.selectedTabKey === 'collaborators') {
        return [
          section('collaborators', 'TEAM'),
          this.showBotSection &&
            section(
              'bot-configuration',
              this.isTwilioVoiceInbox ? 'BOTS_VOICE' : 'BOTS'
            ),
        ].filter(Boolean);
      }
      if (this.selectedTabKey === 'twilio-voice') {
        return [
          section('twilio-number', 'CALL_NUMBER'),
          section('twilio-menu', 'CALL_MENU'),
          section('twilio-ai-voice', 'CALL_AI_VOICE'),
          section('twilio-urls', 'CALL_URLS'),
        ];
      }
      if (this.selectedTabKey === 'auto-messages') {
        const sendsMessages = autoReplyDelivery(this.inbox) !== 'VOICE';
        return [
          sendsMessages && section('greeting', 'GREETING'),
          section('business-hours', 'BUSINESS_HOURS'),
          sendsMessages && section('away', 'AWAY'),
          sendsMessages && this.aiAgentsOn && section('ai', 'AI'),
        ].filter(Boolean);
      }
      if (this.selectedTabKey === 'profile') {
        return [
          section('business-profile', 'BUSINESS_PROFILE'),
          section('account-health', 'HEALTH'),
        ];
      }
      if (this.selectedTabKey === 'configuration') {
        return [
          this.showConnectionSection && section('connection', 'CONNECTION'),
          this.showWebhookCheck && section('webhook-check', 'WEBHOOK_CHECK'),
          this.healthSectionKey && section(this.healthSectionKey, 'HEALTH'),
          section('crm-send-guards', 'SEND_GUARDS'),
        ].filter(Boolean);
      }
      return [];
    },
    // Title and short description on top of the open tab. The safety brakes
    // page has its own title, so a tab with only it shows none.
    tabIntro() {
      const key = this.selectedTabKey;
      if (!key) return null;
      if (key === 'configuration' && !this.hasConnectionData) return null;
      const intro = {
        'inbox-settings': 'GENERAL',
        profile: 'PROFILE',
        collaborators: 'WHO_ANSWERS',
        'auto-messages': 'GREETING_AND_HOURS',
        'messenger-profile': 'MESSENGER_PROFILE',
        csat: 'SATISFACTION',
        'pre-chat-form': 'PRE_CHAT',
        configuration: 'CONNECTION',
        'wa-voice-calls': 'CALLS',
        'twilio-voice': 'CALLS',
      }[key];
      if (!intro) return null;
      return {
        title: this.tabs[this.selectedTabIndex].name,
        description: this.$t(`INBOX_MGMT.TAB_INTRO.${intro}`),
      };
    },
    currentInboxId() {
      return this.$route.params.inboxId;
    },
    inbox() {
      return this.$store.getters['inboxes/getInbox'](this.currentInboxId);
    },
    inboxIcon() {
      const { medium, channel_type: type } = this.inbox;
      return getInboxIconByType(type, medium, 'line');
    },
    bannerMaxWidth() {
      const narrowTabs = [
        'collaborators',
        'auto-messages',
        'messenger-profile',
        'wa-voice-calls',
        'twilio-voice',
      ];
      const wideIfWebWidget = ['configuration', 'inbox-settings'];
      if (narrowTabs.includes(this.selectedTabKey)) return 'max-w-4xl';
      if (wideIfWebWidget.includes(this.selectedTabKey)) {
        return this.isAWebWidgetInbox ? 'max-w-7xl' : 'max-w-4xl';
      }
      return 'max-w-7xl';
    },
    inboxName() {
      return this.inbox.name;
    },
    inboxIdentifier() {
      return getInboxIdentifier(this.inbox);
    },
    canLocktoSingleConversation() {
      return (
        this.isASmsInbox ||
        this.isAWhatsAppChannel ||
        this.isAFacebookInbox ||
        this.isAPIInbox ||
        this.isAnInstagramChannel ||
        this.isALineChannel ||
        this.isATiktokChannel ||
        this.isATelegramChannel
      );
    },
    inboxNameLabel() {
      if (this.isAWebWidgetInbox) {
        return this.$t('INBOX_MGMT.ADD.WEBSITE_NAME.LABEL');
      }
      return this.$t('INBOX_MGMT.ADD.CHANNEL_NAME.LABEL');
    },
    inboxNamePlaceHolder() {
      if (this.isAWebWidgetInbox) {
        return this.$t('INBOX_MGMT.ADD.WEBSITE_NAME.PLACEHOLDER');
      }
      return this.$t('INBOX_MGMT.ADD.CHANNEL_NAME.PLACEHOLDER');
    },
    instagramUnauthorized() {
      return this.isAnInstagramChannel && this.inbox.reauthorization_required;
    },
    showInstagramRestrictionSettingsBanner() {
      return this.isMetaMessageSendingDisabled && this.isAnInstagramChannel;
    },
    metaRestrictionStatusUrl() {
      return META_RESTRICTION_STATUS_URL;
    },
    tiktokUnauthorized() {
      return this.isATiktokChannel && this.inbox.reauthorization_required;
    },
    // Check if a instagram inbox exists with the same instagram_id
    hasDuplicateInstagramInbox() {
      const instagramId = this.inbox.instagram_id;
      const instagramInbox =
        this.$store.getters['inboxes/getInstagramInboxByInstagramId'](
          instagramId
        );

      return this.inbox.channel_type === INBOX_TYPES.FB && instagramInbox;
    },
    microsoftUnauthorized() {
      return this.isAMicrosoftInbox && this.inbox.reauthorization_required;
    },
    facebookUnauthorized() {
      return this.isAFacebookInbox && this.inbox.reauthorization_required;
    },
    googleUnauthorized() {
      const isLegacyInbox = ['imap.gmail.com', 'imap.google.com'].includes(
        this.inbox.imap_address
      );

      return (
        (this.isAGoogleInbox || isLegacyInbox) &&
        this.inbox.reauthorization_required
      );
    },
    isEmbeddedSignupWhatsApp() {
      return this.inbox.provider_config?.source === 'embedded_signup';
    },
    whatsappUnauthorized() {
      return (
        this.isAWhatsAppCloudChannel &&
        this.isEmbeddedSignupWhatsApp &&
        this.inbox.reauthorization_required
      );
    },
    // A manual WhatsApp Cloud inbox whose access token Meta refused (error 190):
    // the fix is pasting a new token in Configuration, not an OAuth reconnect.
    whatsappTokenRejected() {
      return (
        this.isAWhatsAppCloudChannel &&
        !this.isEmbeddedSignupWhatsApp &&
        this.inbox.meta_token_rejected
      );
    },
    whatsappRegistrationIncomplete() {
      if (
        !this.healthData ||
        !this.isAWhatsAppCloudChannel ||
        !this.isEmbeddedSignupWhatsApp
      ) {
        return false;
      }

      return (
        this.healthData.platform_type === 'NOT_APPLICABLE' ||
        this.healthData.throughput?.level === 'NOT_APPLICABLE'
      );
    },
    showWhatsAppManualMigration() {
      return (
        this.isAWhatsAppCloudChannel &&
        this.isEmbeddedSignupWhatsApp &&
        this.healthData?.is_on_biz_app === false &&
        this.healthError?.type !== 'authorization' &&
        this.isFeatureEnabledonAccount(
          this.accountId,
          FEATURE_FLAGS.WHATSAPP_MANUAL_TRANSFER
        )
      );
    },
    widgetBuilderStorageKey() {
      return `${LOCAL_STORAGE_KEYS.WIDGET_BUILDER}${this.inbox.id}`;
    },
  },
  watch: {
    $route(to, from) {
      if (to.name === 'settings_inbox_show') {
        const inboxChanged = to.params.inboxId !== from.params.inboxId;
        if (inboxChanged) {
          this.syncInboxData();
          this.setTabFromRouteParam();
          this.openWhatsAppManualMigrationIfRequested();
        }
      }
    },
    inbox: {
      handler(newInbox, oldInbox) {
        if (newInbox?.id !== oldInbox?.id) {
          this.syncInboxData();
          this.fetchHealthData();
          this.$nextTick(() => {
            this.setTabFromRouteParam();
            this.openWhatsAppManualMigrationIfRequested();
          });
        } else {
          this.selectedFeatureFlags = newInbox?.selected_feature_flags || [];
        }
      },
      immediate: true,
    },
    // Some tabs only appear once the account features load, which shifts the others
    tabs(newTabs, oldTabs) {
      const findIndex = key => newTabs.findIndex(tab => tab.key === key);
      const pendingIndex = findIndex(this.pendingTabKey);
      if (pendingIndex !== -1) {
        this.selectedTabIndex = pendingIndex;
        this.pendingTabKey = '';
        return;
      }
      const currentKey = oldTabs[this.selectedTabIndex]?.key;
      this.selectedTabIndex = Math.max(findIndex(currentKey), 0);
    },
  },
  mounted() {
    this.fetchSharedData();
    this.openWhatsAppManualMigrationIfRequested();
  },
  methods: {
    openWhatsAppManualMigrationDialog() {
      this.$refs.whatsappManualMigrationDialog?.open();
    },
    openWhatsAppManualMigrationIfRequested() {
      if (
        this.showWhatsAppManualMigration &&
        this.$route.query.migration === 'whatsapp_manual'
      ) {
        this.$nextTick(() => {
          this.openWhatsAppManualMigrationDialog();
        });
      }
    },
    async transferWhatsAppToManualSetup(form) {
      this.isTransferringWhatsAppToManual = true;
      try {
        const providerConfig = { ...(this.inbox.provider_config || {}) };
        delete providerConfig.source;
        const payload = {
          id: this.inbox.id,
          formData: false,
          channel: {
            provider_config: {
              ...providerConfig,
              phone_number_id: form.phoneNumberId,
              business_account_id: form.wabaId,
              api_key: form.accessToken,
              app_secret: form.appSecret,
            },
          },
        };
        await this.$store.dispatch('inboxes/updateInbox', payload);
        useAlert(
          this.$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_MANUAL_TRANSFER_SUCCESS')
        );
        this.$refs.whatsappManualMigrationDialog?.close();
      } catch (error) {
        useAlert(
          this.$t('INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_MANUAL_TRANSFER_ERROR')
        );
      } finally {
        this.isTransferringWhatsAppToManual = false;
      }
    },
    async copyWebhookSecret(value) {
      await copyTextToClipboard(value);
      useAlert(
        this.$t(
          'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_SECRET.COPY_SUCCESS'
        )
      );
    },
    async resetWebhookSecret() {
      const response = await this.$store.dispatch(
        'inboxes/resetSecret',
        this.inbox.id
      );
      if (response) {
        useAlert(
          this.$t(
            'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_SECRET.RESET_SUCCESS'
          )
        );
      } else {
        useAlert(
          this.$t(
            'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_SECRET.RESET_ERROR'
          )
        );
      }
    },
    fetchSharedData() {
      this.$store.dispatch('agents/get');
      this.$store.dispatch('teams/get');
      this.$store.dispatch('labels/get');
      this.$store.dispatch('portals/index');
    },
    syncInboxData() {
      if (!this.inbox || !this.inbox.id) return;

      this.avatarUrl = this.inbox.avatar_url;
      this.selectedInboxName = this.inbox.name;
      this.webhookUrl = this.inbox.webhook_url;
      this.emailCollectEnabled = this.inbox.enable_email_collect;
      this.senderNameType = this.inbox.sender_name_type;
      this.businessName = this.inbox.business_name;
      this.allowMessagesAfterResolved =
        this.inbox.allow_messages_after_resolved;
      this.continuityViaEmail = this.inbox.continuity_via_email;
      this.channelWebsiteUrl = this.inbox.website_url;
      this.channelWelcomeTitle = this.inbox.welcome_title;
      this.channelWelcomeTagline = this.inbox.welcome_tagline || '';
      this.selectedFeatureFlags = this.inbox.selected_feature_flags || [];
      this.replyTime = this.inbox.reply_time;
      this.locktoSingleConversation = this.inbox.lock_to_single_conversation;
      this.selectedPortalSlug = this.inbox.help_center
        ? this.inbox.help_center.slug
        : '';

      const savedBubbleSettings = LocalStorage.get(
        this.widgetBuilderStorageKey
      );
      if (savedBubbleSettings) {
        this.widgetBubblePosition = savedBubbleSettings.position || 'right';
        this.widgetBubbleType = savedBubbleSettings.type || 'standard';
        this.widgetBubbleLauncherTitle =
          savedBubbleSettings.launcherTitle || '';
      } else {
        this.widgetBubblePosition = 'right';
        this.widgetBubbleType = 'standard';
        this.widgetBubbleLauncherTitle = '';
      }
    },
    async fetchHealthData() {
      if (!this.inbox) return;

      if (!this.isAWhatsAppCloudChannel && !this.shouldShowTwilioHealth) {
        return;
      }

      try {
        this.isLoadingHealth = true;
        this.healthError = null;
        const response = await InboxHealthAPI.getHealthStatus(this.inbox.id);
        this.healthData = response.data;
      } catch (error) {
        const apiError = error.response?.data?.error;
        this.healthError =
          typeof apiError === 'object'
            ? apiError
            : {
                type: 'generic',
                message: apiError || error.message,
              };
      } finally {
        this.isLoadingHealth = false;
      }
    },
    updateBusinessProfile(profile) {
      this.healthData = { ...this.healthData, business_profile: profile };
    },
    goToWhatsAppConfiguration() {
      this.openTab('configuration', 'connection');
    },
    async registerWebhook() {
      if (!this.inbox) return;

      try {
        this.isRegisteringWebhook = true;
        await InboxHealthAPI.registerWebhook(this.inbox.id);
        useAlert(this.$t('INBOX_MGMT.ACCOUNT_HEALTH.WEBHOOK.REGISTER_SUCCESS'));
        await this.fetchHealthData();
      } catch (error) {
        // Same as the health fetch: the provider's own message is the actionable part.
        useAlert(
          error.response?.data?.error ||
            error.message ||
            this.$t('INBOX_MGMT.ACCOUNT_HEALTH.WEBHOOK.REGISTER_ERROR')
        );
      } finally {
        this.isRegisteringWebhook = false;
      }
    },
    handleFeatureFlag(e) {
      this.selectedFeatureFlags = this.toggleInput(
        this.selectedFeatureFlags,
        e.target.value
      );
    },
    toggleInput(selected, current) {
      if (selected.includes(current)) {
        const newSelectedFlags = selected.filter(flag => flag !== current);
        return newSelectedFlags;
      }
      return [...selected, current];
    },
    openTab(key, section = '') {
      const index = this.tabs.findIndex(tab => tab.key === key);
      if (index === -1) return;
      this.onTabChange(index);
      if (section) this.scrollToSection(section);
    },
    onTabChange(selectedTabIndex) {
      this.pendingTabKey = '';
      this.selectedTabIndex = selectedTabIndex;
      this.updateRouteWithoutRefresh(selectedTabIndex);
    },
    // Waits for the tab to render (some sections load their data first).
    scrollToSection(section, attempt = 0) {
      this.$nextTick(() => {
        const element = document.getElementById(`inbox-section-${section}`);
        if (element) {
          element.scrollIntoView?.({ behavior: 'smooth', block: 'start' });
          return;
        }
        if (attempt < 10) {
          setTimeout(() => this.scrollToSection(section, attempt + 1), 150);
        }
      });
    },
    updateRouteWithoutRefresh(selectedTabIndex) {
      const tab = this.tabs[selectedTabIndex];
      if (!tab) return;

      const { accountId, inboxId } = this.$route.params;
      const baseUrl = `/app/accounts/${accountId}/settings/inboxes/${inboxId}`;

      // Append the tab key only if it's not the default.
      const newUrl =
        tab.key === 'inbox-settings' ? baseUrl : `${baseUrl}/${tab.key}`;
      // Update URL without triggering route watcher
      window.history.replaceState(null, '', newUrl);
    },
    setTabFromRouteParam() {
      const { tab: routeTab } = this.$route.params;
      this.pendingTabKey = '';
      if (!routeTab) {
        this.selectedTabIndex = 0;
        return;
      }
      // Old address of a merged tab: open the tab that has it now, at its section.
      const tabParam = TAB_ALIASES[routeTab] || routeTab;
      const tabIndex = this.tabs.findIndex(tab => tab.key === tabParam);
      if (tabIndex === -1) this.pendingTabKey = tabParam;
      this.selectedTabIndex = tabIndex === -1 ? 0 : tabIndex;
      if (tabParam !== routeTab) {
        if (tabIndex !== -1) this.updateRouteWithoutRefresh(tabIndex);
        this.scrollToSection(routeTab);
      }
    },
    async updateInbox() {
      const bubbleSettings = {
        position: this.widgetBubblePosition,
        type: this.widgetBubbleType,
        launcherTitle: this.widgetBubbleLauncherTitle,
      };
      LocalStorage.set(this.widgetBuilderStorageKey, bubbleSettings);

      try {
        const payload = {
          id: this.currentInboxId,
          name: this.selectedInboxName?.trim(),
          enable_email_collect: this.emailCollectEnabled,
          allow_messages_after_resolved: this.allowMessagesAfterResolved,
          // The greeting is edited in the Saudação e horários tab.
          portal_id: this.selectedPortalSlug
            ? this.portals.find(
                portal => portal.slug === this.selectedPortalSlug
              )?.id || null
            : null,
          lock_to_single_conversation: this.locktoSingleConversation,
          sender_name_type: this.senderNameType,
          business_name: this.businessName || null,
          channel: {
            widget_color: this.inbox.widget_color,
            website_url: this.channelWebsiteUrl,
            webhook_url: this.webhookUrl,
            welcome_title: this.channelWelcomeTitle || '',
            welcome_tagline: this.channelWelcomeTagline || '',
            selectedFeatureFlags: this.selectedFeatureFlags,
            reply_time: this.replyTime || 'in_a_few_minutes',
            continuity_via_email:
              this.isInboundEmailEnabled && this.continuityViaEmail,
          },
        };
        if (this.avatarFile) {
          payload.avatar = this.avatarFile;
        }
        await this.$store.dispatch('inboxes/updateInbox', payload);
        useAlert(this.$t('INBOX_MGMT.EDIT.API.SUCCESS_MESSAGE'));
        this.showBusinessNameInput = false;
      } catch (error) {
        useAlert(error.message || this.$t('INBOX_MGMT.EDIT.API.ERROR_MESSAGE'));
      }
    },
    handleImageUpload({ file, url }) {
      this.avatarFile = file;
      this.avatarUrl = url;
    },
    async handleAvatarDelete() {
      try {
        await this.$store.dispatch(
          'inboxes/deleteInboxAvatar',
          this.currentInboxId
        );
        this.avatarFile = null;
        this.avatarUrl = '';
        useAlert(this.$t('INBOX_MGMT.DELETE.API.AVATAR_SUCCESS_MESSAGE'));
      } catch (error) {
        useAlert(
          error.message
            ? error.message
            : this.$t('INBOX_MGMT.DELETE.API.AVATAR_ERROR_MESSAGE')
        );
      }
    },
    toggleSenderNameType(key) {
      this.senderNameType = key;
    },
    onClickShowBusinessNameInput() {
      this.showBusinessNameInput = true;
      this.$nextTick(() => {
        this.$refs.businessNameInput?.focus();
      });
    },
    hideBusinessNameInput() {
      this.showBusinessNameInput = false;
    },
    toggleLockToSingleConversation(value) {
      this.locktoSingleConversation = value;
    },
  },
  validations: {
    webhookUrl: {
      shouldBeUrl,
    },
    selectedInboxName: {},
  },
};
</script>

<template>
  <div
    v-if="uiFlags.isFetching"
    class="flex items-center justify-center h-full w-full"
  >
    <SpinnerLoader :size="28" class="text-n-blue-9" />
  </div>
  <div
    v-else
    class="grid grid-rows-[auto_1fr] h-full flex-grow flex-shrink pr-0 pl-0 w-full min-w-0 settings"
  >
    <SettingIntroBanner
      :header-image="inbox.avatarUrl"
      :header-title="inboxName"
    >
      <template #meta>
        <ChannelName
          :channel-type="inbox.channel_type"
          :medium="inbox.medium"
          class="shrink-0"
        />
        <template v-if="inboxIdentifier">
          <span aria-hidden="true">·</span>
          <bdi dir="auto" :title="inboxIdentifier" class="truncate">
            {{ inboxIdentifier }}
          </bdi>
        </template>
      </template>
      <template #actions>
        <router-link
          :to="{
            name: 'inbox_dashboard',
            params: { inbox_id: currentInboxId },
          }"
          class="shrink-0"
        >
          <NextButton
            :label="$t('INBOX_MGMT.VIEW_CONVERSATIONS')"
            icon="i-woot-messages"
            slate
            sm
          />
        </router-link>
      </template>
      <woot-tabs
        class="[&_ul]:p-0 top-px relative"
        :index="selectedTabIndex"
        :border="false"
        @change="onTabChange"
      >
        <woot-tabs-item
          v-for="(tab, index) in tabs"
          :key="tab.key"
          :index="index"
          :name="tab.name"
          :show-badge="false"
          is-compact
        />
      </woot-tabs>
    </SettingIntroBanner>
    <section class="w-full overflow-auto py-8">
      <div class="max-w-7xl mx-auto w-full">
        <Banner
          v-if="offChannelModule"
          color="amber"
          class="mx-6 mb-4"
          :class="bannerMaxWidth"
          data-test-id="inbox-channel-resource-off"
        >
          <div class="flex items-start gap-3 text-start">
            <Icon
              icon="i-lucide-triangle-alert"
              class="flex-shrink-0 size-4 mt-0.5"
            />
            <span class="min-w-0 break-words">{{ offChannelWarning }}</span>
          </div>
        </Banner>
        <Banner
          v-if="emailSyncProblem"
          color="amber"
          class="mx-6 mb-4"
          :class="bannerMaxWidth"
          data-test-id="inbox-email-sync-failing"
        >
          <div class="flex items-start gap-3 text-start">
            <Icon
              icon="i-lucide-triangle-alert"
              class="flex-shrink-0 size-4 mt-0.5"
            />
            <span class="min-w-0 break-words">{{ emailSyncWarning }}</span>
          </div>
        </Banner>
        <InboxReconnectionRequired
          v-if="isBandwidthInbox && !inbox.bandwidth_oauth_enabled"
          :description="
            $t('INBOX_MGMT.ADD.SMS.BANDWIDTH.OAUTH.LEGACY_DESCRIPTION')
          "
          :action-label="$t('INBOX_MGMT.ADD.SMS.BANDWIDTH.OAUTH.MIGRATE')"
          class="mx-6 mb-4"
          :class="bannerMaxWidth"
          @reauthorize="openTab('configuration', 'connection')"
        />
        <MicrosoftReauthorize
          v-if="microsoftUnauthorized"
          :inbox="inbox"
          class="mb-4"
          :class="bannerMaxWidth"
        />
        <FacebookReauthorize
          v-if="facebookUnauthorized"
          :inbox="inbox"
          class="mb-4"
          :class="bannerMaxWidth"
        />
        <GoogleReauthorize
          v-if="googleUnauthorized"
          :inbox="inbox"
          class="mb-4"
          :class="bannerMaxWidth"
        />
        <InstagramReauthorize
          v-if="instagramUnauthorized"
          :inbox="inbox"
          class="mb-4"
          :class="bannerMaxWidth"
        />
        <TiktokReauthorize
          v-if="tiktokUnauthorized"
          :inbox="inbox"
          class="mb-4"
          :class="bannerMaxWidth"
        />
        <WhatsappReauthorize
          v-if="whatsappUnauthorized"
          :whatsapp-registration-incomplete="whatsappRegistrationIncomplete"
          :inbox="inbox"
          class="mb-4"
          :class="bannerMaxWidth"
        />
        <InboxReconnectionRequired
          v-if="whatsappTokenRejected"
          :description="
            $t('INBOX_MGMT.WHATSAPP_TOKEN_REJECTED.DESCRIPTION', {
              inbox: inbox.name,
            })
          "
          :action-label="$t('INBOX_MGMT.WHATSAPP_TOKEN_REJECTED.ACTION')"
          class="mx-6 mb-4 flex-wrap"
          :class="bannerMaxWidth"
          data-test-id="whatsapp-token-rejected"
          @reauthorize="goToWhatsAppConfiguration"
        />
        <DuplicateInboxBanner
          v-if="hasDuplicateInstagramInbox"
          :content="$t('INBOX_MGMT.ADD.INSTAGRAM.DUPLICATE_INBOX_BANNER')"
          class="mx-6 mb-4"
          :class="bannerMaxWidth"
        />
        <Banner
          v-if="showInstagramRestrictionSettingsBanner"
          color="amber"
          class="mx-6 mb-4 max-w-4xl"
        >
          <div class="flex items-start gap-3 text-start">
            <Icon
              icon="i-lucide-triangle-alert"
              class="flex-shrink-0 size-4 mt-0.5"
            />
            <span>
              {{ $t('INBOX_MGMT.ADD.INSTAGRAM.SETTINGS_RESTRICTED_WARNING') }}
              <a
                :href="metaRestrictionStatusUrl"
                class="link underline"
                rel="noopener noreferrer nofollow"
                target="_blank"
              >
                {{ $t('INBOX_MGMT.ADD.INSTAGRAM.STATUS_LINK') }}
              </a>
            </span>
          </div>
        </Banner>
        <WhatsappManualMigrationBanner
          v-if="showWhatsAppManualMigration"
          class="mx-6 mb-6"
          :class="bannerMaxWidth"
          @start="openWhatsAppManualMigrationDialog"
        />

        <SocialConnection
          v-if="selectedTabKey === 'inbox-settings' && inbox.reads_comments"
          :key="inbox.id"
          :inbox="inbox"
          class="mx-6 mb-6"
          :class="bannerMaxWidth"
        />
        <header
          v-if="tabIntro"
          class="mx-6 mb-6 flex flex-col gap-1 min-w-0"
          :class="bannerMaxWidth"
          data-test-id="inbox-tab-intro"
        >
          <h2 class="text-heading-1 text-n-slate-12 break-words">
            {{ tabIntro.title }}
          </h2>
          <p class="text-body-main text-n-slate-11 mb-0 break-words">
            {{ tabIntro.description }}
          </p>
          <nav
            v-if="tabSections.length > 1"
            class="flex flex-wrap items-center gap-2 mt-2"
            :aria-label="$t('INBOX_MGMT.TAB_SECTIONS.IN_THIS_TAB')"
            data-test-id="inbox-tab-sections"
          >
            <span class="text-label-small text-n-slate-11">
              {{ $t('INBOX_MGMT.TAB_SECTIONS.IN_THIS_TAB') }}
            </span>
            <NextButton
              v-for="section in tabSections"
              :key="section.id"
              type="button"
              slate
              faded
              xs
              :label="section.label"
              @click="scrollToSection(section.id)"
            />
          </nav>
        </header>

        <div
          v-if="selectedTabKey === 'inbox-settings'"
          class="flex flex-col md:flex-row items-center lg:items-start justify-between gap-5 lg:gap-10 mx-6"
        >
          <div
            class="flex-1 flex flex-col min-w-0"
            :class="{
              'max-w-2xl': isAWebWidgetInbox,
              'max-w-4xl': !isAWebWidgetInbox,
            }"
          >
            <div class="flex flex-col gap-1 items-start mb-4">
              <label class="text-heading-3 text-n-slate-12">
                {{ $t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_AVATAR.LABEL') }}
              </label>
              <Avatar
                :src="avatarUrl"
                :size="64"
                :icon-name="inboxIcon"
                name=""
                allow-upload
                rounded-full
                @upload="handleImageUpload"
                @delete="handleAvatarDelete"
              />
            </div>
            <SettingsFieldSection :label="inboxNameLabel">
              <woot-input
                v-model="selectedInboxName"
                class="[&>input]:!mb-0"
                :class="{ error: v$.selectedInboxName.$error }"
                :placeholder="inboxNamePlaceHolder"
                :error="
                  v$.selectedInboxName.$error
                    ? $t('INBOX_MGMT.ADD.CHANNEL_NAME.ERROR')
                    : ''
                "
                @blur="v$.selectedInboxName.$touch"
              />
            </SettingsFieldSection>
            <SettingsFieldSection
              v-if="isAPIInbox"
              :label="
                $t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_URL.LABEL')
              "
            >
              <woot-input
                v-model="webhookUrl"
                class="[&>input]:!mb-0"
                :class="{ error: v$.webhookUrl.$error }"
                :placeholder="
                  $t(
                    'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_URL.PLACEHOLDER'
                  )
                "
                :error="
                  v$.webhookUrl.$error
                    ? $t(
                        'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_URL.ERROR'
                      )
                    : ''
                "
                @blur="v$.webhookUrl.$touch"
              />
            </SettingsFieldSection>

            <SettingsFieldSection
              v-if="isAPIInbox && inbox.secret"
              :label="
                $t(
                  'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WEBHOOK_SECRET.LABEL'
                )
              "
            >
              <AccessToken
                :value="inbox.secret"
                @on-copy="copyWebhookSecret"
                @on-reset="resetWebhookSecret"
              />
            </SettingsFieldSection>

            <SettingsFieldSection
              v-if="isAWebWidgetInbox"
              :label="$t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_DOMAIN.LABEL')"
            >
              <woot-input
                v-model="channelWebsiteUrl"
                class="[&>input]:!mb-0"
                :placeholder="
                  $t(
                    'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_DOMAIN.PLACEHOLDER'
                  )
                "
              />
            </SettingsFieldSection>

            <SettingsFieldSection
              v-if="isAWhatsAppChannel"
              :label="$t('INBOX_MGMT.ADD.WHATSAPP.PROVIDERS.LABEL')"
            >
              <input
                v-model="whatsAppAPIProviderName"
                type="text"
                disabled
                class="!mb-0"
              />
            </SettingsFieldSection>

            <SettingsFieldSection
              v-if="isAWahaWhatsAppChannel"
              :label="$t('INBOX_MGMT.WAHA.CONNECTION.LABEL')"
            >
              <WahaStatusField
                :inbox-id="inbox.id"
                :phone-number="inbox.phone_number || ''"
              />
            </SettingsFieldSection>

            <SettingsFieldSection
              :label="$t('INBOX_MGMT.HELP_CENTER.LABEL')"
              :help-text="$t('INBOX_MGMT.HELP_CENTER.SUB_TEXT')"
            >
              <SelectInput
                v-model="selectedPortalSlug"
                :placeholder="$t('INBOX_MGMT.HELP_CENTER.PLACEHOLDER')"
                :options="[
                  { value: '', label: $t('INBOX_MGMT.HELP_CENTER.NONE') },
                  ...portals.map(p => ({ value: p.slug, label: p.name })),
                ]"
              />
            </SettingsFieldSection>

            <SettingsFieldSection
              v-if="canLocktoSingleConversation"
              :label="
                $t('INBOX_MGMT.SETTINGS_POPUP.LOCK_TO_SINGLE_CONVERSATION')
              "
              class="[&>div>div]:justify-end [&>div>div]:flex lg:[&>div:first-child]:h-12 [&>div:first-child]:h-16"
            >
              <template #extra>
                <LockToSingleConversationPreview
                  :lock-to-single-conversation="locktoSingleConversation"
                  @update="toggleLockToSingleConversation"
                />
              </template>
            </SettingsFieldSection>

            <SettingsFieldSection
              v-if="isAWebWidgetInbox || isAnEmailChannel"
              :label="$t('INBOX_MGMT.EDIT.SENDER_NAME_SECTION.TITLE')"
              :help-text="senderNameHelpText"
              class="[&>div>div]:justify-end [&>div>div]:flex lg:[&>div:first-child]:h-12 [&>div:first-child]:h-16"
            >
              <NextButton
                v-if="!showBusinessNameInput"
                ghost
                blue
                sm
                :label="
                  $t(
                    'INBOX_MGMT.EDIT.SENDER_NAME_SECTION.BUSINESS_NAME.BUTTON_TEXT'
                  )
                "
                @click="onClickShowBusinessNameInput"
              />

              <div
                v-if="showBusinessNameInput"
                v-on-clickaway="hideBusinessNameInput"
                class="flex justify-end gap-2 w-full"
              >
                <input
                  ref="businessNameInput"
                  v-model="businessName"
                  :placeholder="
                    $t(
                      'INBOX_MGMT.EDIT.SENDER_NAME_SECTION.BUSINESS_NAME.PLACEHOLDER'
                    )
                  "
                  class="!mb-0"
                  type="text"
                />
                <NextButton
                  :label="
                    $t(
                      'INBOX_MGMT.EDIT.SENDER_NAME_SECTION.BUSINESS_NAME.SAVE_BUTTON_TEXT'
                    )
                  "
                  class="flex-shrink-0"
                  @click="updateInbox"
                />
              </div>

              <template #extra>
                <SenderNameExamplePreview
                  :sender-name-type="senderNameType"
                  :business-name="businessName"
                  :account-name="accountName"
                  :is-website-channel="isAWebWidgetInbox"
                  @update="toggleSenderNameType"
                />
              </template>
            </SettingsFieldSection>

            <SettingsAccordion
              v-if="isAWebWidgetInbox"
              :title="$t('INBOX_MGMT.WIDGET_FEATURES')"
              class="mt-6"
            >
              <SettingsFieldSection
                :label="
                  $t(
                    'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WELCOME_TITLE.LABEL'
                  )
                "
              >
                <woot-input
                  v-model="channelWelcomeTitle"
                  class="[&>input]:!mb-0"
                  :placeholder="
                    $t(
                      'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WELCOME_TITLE.PLACEHOLDER'
                    )
                  "
                />
              </SettingsFieldSection>

              <SettingsFieldSection
                :label="
                  $t(
                    'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WELCOME_TAGLINE.LABEL'
                  )
                "
                class="[&>div]:!items-start [&>div>label]:mt-1"
              >
                <Editor
                  v-model="channelWelcomeTagline"
                  :placeholder="
                    $t(
                      'INBOX_MGMT.ADD.WEBSITE_CHANNEL.CHANNEL_WELCOME_TAGLINE.PLACEHOLDER'
                    )
                  "
                  :max-length="255"
                  channel-type="Context::InboxSettings"
                />
              </SettingsFieldSection>

              <SettingsFieldSection
                :label="$t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.WIDGET_COLOR.LABEL')"
              >
                <div class="justify-start">
                  <ColorPicker v-model="inbox.widget_color" />
                </div>
              </SettingsFieldSection>
              <SettingsFieldSection
                :label="
                  $t('INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE')
                "
              >
                <div class="flex items-center gap-6">
                  <div class="flex items-center gap-2">
                    <label class="text-n-slate-11 text-heading-3">
                      {{
                        $t(
                          'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_POSITION_LABEL'
                        )
                      }}
                    </label>
                    <SelectInput
                      v-model="widgetBubblePosition"
                      :options="[
                        {
                          label: $t(
                            'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_POSITION.LEFT'
                          ),
                          value: 'left',
                        },
                        {
                          label: $t(
                            'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_POSITION.RIGHT'
                          ),
                          value: 'right',
                        },
                      ]"
                      class="[&>select]:!p-0 min-w-16 [&>select]:!outline-none"
                    />
                  </div>
                  <div class="h-3 w-px bg-n-weak rounded-lg" />
                  <div class="flex items-center gap-2">
                    <label class="text-n-slate-11 text-heading-3">
                      {{
                        $t(
                          'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_TYPE_LABEL'
                        )
                      }}
                    </label>
                    <SelectInput
                      v-model="widgetBubbleType"
                      :options="[
                        {
                          label: $t(
                            'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_TYPE.STANDARD'
                          ),
                          value: 'standard',
                        },
                        {
                          label: $t(
                            'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_TYPE.EXPANDED_BUBBLE'
                          ),
                          value: 'expanded_bubble',
                        },
                      ]"
                      class="[&>select]:!p-0 min-w-16 [&>select]:!outline-none"
                    />
                  </div>
                </div>
              </SettingsFieldSection>

              <SettingsFieldSection
                :label="
                  $t(
                    'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_LAUNCHER_TITLE.LABEL'
                  )
                "
              >
                <woot-input
                  v-model="widgetBubbleLauncherTitle"
                  :placeholder="
                    $t(
                      'INBOX_MGMT.WIDGET_BUILDER.WIDGET_OPTIONS.WIDGET_BUBBLE_LAUNCHER_TITLE.PLACE_HOLDER'
                    )
                  "
                  class="[&>input]:!mb-0"
                />
              </SettingsFieldSection>
              <SettingsFieldSection
                :label="$t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.REPLY_TIME.TITLE')"
                :help-text="
                  $t('INBOX_MGMT.ADD.WEBSITE_CHANNEL.REPLY_TIME.HELP_TEXT')
                "
              >
                <SelectInput
                  v-model="replyTime"
                  :options="[
                    {
                      value: 'in_a_few_minutes',
                      label: $t(
                        'INBOX_MGMT.ADD.WEBSITE_CHANNEL.REPLY_TIME.IN_A_FEW_MINUTES'
                      ),
                    },
                    {
                      value: 'in_a_few_hours',
                      label: $t(
                        'INBOX_MGMT.ADD.WEBSITE_CHANNEL.REPLY_TIME.IN_A_FEW_HOURS'
                      ),
                    },
                    {
                      value: 'in_a_day',
                      label: $t(
                        'INBOX_MGMT.ADD.WEBSITE_CHANNEL.REPLY_TIME.IN_A_DAY'
                      ),
                    },
                  ]"
                />
              </SettingsFieldSection>

              <SettingsFieldSection
                :label="$t('INBOX_MGMT.FEATURES.LABEL')"
                class="[&>div]:!items-start [&>div>label]:mt-2"
              >
                <div class="flex flex-col gap-1 items-start">
                  <div class="flex gap-2 pt-2 py-0.5">
                    <input
                      v-model="selectedFeatureFlags"
                      type="checkbox"
                      value="attachments"
                      @input="handleFeatureFlag"
                    />
                    <label for="attachments">
                      {{ $t('INBOX_MGMT.FEATURES.DISPLAY_FILE_PICKER') }}
                    </label>
                  </div>
                  <div class="flex gap-2 py-0.5">
                    <input
                      v-model="selectedFeatureFlags"
                      type="checkbox"
                      value="emoji_picker"
                      @input="handleFeatureFlag"
                    />
                    <label for="emoji_picker">
                      {{ $t('INBOX_MGMT.FEATURES.DISPLAY_EMOJI_PICKER') }}
                    </label>
                  </div>
                  <div class="flex gap-2 py-0.5">
                    <input
                      v-model="selectedFeatureFlags"
                      type="checkbox"
                      value="end_conversation"
                      @input="handleFeatureFlag"
                    />
                    <label for="end_conversation">
                      {{ $t('INBOX_MGMT.FEATURES.ALLOW_END_CONVERSATION') }}
                    </label>
                  </div>
                  <div class="flex gap-2 py-0.5">
                    <input
                      v-model="selectedFeatureFlags"
                      type="checkbox"
                      value="use_inbox_avatar_for_bot"
                      @input="handleFeatureFlag"
                    />
                    <label for="use_inbox_avatar_for_bot">
                      {{ $t('INBOX_MGMT.FEATURES.USE_INBOX_AVATAR_FOR_BOT') }}
                    </label>
                  </div>
                </div>
              </SettingsFieldSection>
            </SettingsAccordion>

            <SettingsAccordion
              v-if="isAWebWidgetInbox"
              :title="$t('INBOX_MGMT.CHANNEL_PREFERENCES')"
              class="mt-6"
            >
              <SettingsToggleSection
                v-if="isAWebWidgetInbox"
                v-model="emailCollectEnabled"
                :header="
                  $t('INBOX_MGMT.SETTINGS_POPUP.ENABLE_EMAIL_COLLECT_BOX')
                "
                :description="
                  $t(
                    'INBOX_MGMT.SETTINGS_POPUP.ENABLE_EMAIL_COLLECT_BOX_SUB_TEXT'
                  )
                "
              />

              <SettingsToggleSection
                v-if="isAWebWidgetInbox"
                v-model="allowMessagesAfterResolved"
                :header="
                  $t('INBOX_MGMT.SETTINGS_POPUP.ALLOW_MESSAGES_AFTER_RESOLVED')
                "
                :description="
                  $t(
                    'INBOX_MGMT.SETTINGS_POPUP.ALLOW_MESSAGES_AFTER_RESOLVED_SUB_TEXT'
                  )
                "
              />

              <SettingsToggleSection
                v-if="isAWebWidgetInbox && showContinuityToggle"
                v-model="continuityViaEmail"
                :header="
                  $t('INBOX_MGMT.SETTINGS_POPUP.ENABLE_CONTINUITY_VIA_EMAIL')
                "
                :description="continuityDescription"
                :hide-toggle="isContinuityDisabled"
                :class="
                  isContinuityDisabled ? 'cursor-not-allowed opacity-50' : ''
                "
              />
            </SettingsAccordion>

            <div class="w-full flex justify-end items-center py-4 mt-2">
              <NextButton
                v-if="isAPIInbox"
                type="submit"
                :disabled="v$.webhookUrl.$invalid"
                :label="$t('INBOX_MGMT.SETTINGS_POPUP.UPDATE')"
                :is-loading="uiFlags.isUpdating"
                @click="updateInbox"
              />
              <NextButton
                v-else
                type="submit"
                :disabled="v$.$invalid"
                :label="$t('INBOX_MGMT.SETTINGS_POPUP.UPDATE')"
                :is-loading="uiFlags.isUpdating"
                @click="updateInbox"
              />
            </div>
          </div>

          <div
            v-if="isAWebWidgetInbox"
            class="flex-1 sticky top-4 self-start max-w-lg flex-shrink-0 w-full min-w-0"
          >
            <div
              class="flex flex-col outline -outline-offset-1 outline-1 outline-n-weak w-full px-3 pt-3 pb-8 bg-n-surface-1 rounded-2xl min-h-[45rem] overflow-hidden"
            >
              <Widget
                :welcome-heading="channelWelcomeTitle"
                :welcome-tagline="channelWelcomeTagline"
                :website-name="selectedInboxName"
                :logo="avatarUrl"
                is-online
                :reply-time="replyTime"
                :color="inbox.widget_color"
                :widget-bubble-position="widgetBubblePosition"
                :widget-bubble-launcher-title="widgetBubbleLauncherTitle"
                :widget-bubble-type="widgetBubbleType"
                :web-widget-script="inbox.web_widget_script"
              />
            </div>
          </div>
        </div>

        <div
          v-if="selectedTabKey === 'collaborators'"
          class="flex flex-col gap-10"
        >
          <section
            id="inbox-section-collaborators"
            class="flex flex-col gap-4 mx-6 max-w-4xl scroll-mt-4"
          >
            <div class="flex flex-col gap-1">
              <h3 class="text-heading-2 text-n-slate-12">
                {{ $t('INBOX_MGMT.TAB_SECTIONS.TEAM') }}
              </h3>
              <p class="text-body-main text-n-slate-11 mb-0">
                {{ $t('INBOX_MGMT.TAB_SECTIONS.TEAM_HELP') }}
              </p>
            </div>
            <CollaboratorsPage :inbox="inbox" />
          </section>
          <section
            v-if="showBotSection"
            id="inbox-section-bot-configuration"
            class="flex flex-col gap-4 scroll-mt-4"
          >
            <div class="flex flex-col gap-1 mx-6 max-w-4xl">
              <h3 class="text-heading-2 text-n-slate-12">
                {{
                  $t(
                    isTwilioVoiceInbox
                      ? 'INBOX_MGMT.TAB_SECTIONS.BOTS_VOICE'
                      : 'INBOX_MGMT.TAB_SECTIONS.BOTS'
                  )
                }}
              </h3>
              <p class="text-body-main text-n-slate-11 mb-0">
                {{
                  $t(
                    isTwilioVoiceInbox
                      ? 'INBOX_MGMT.TAB_SECTIONS.BOTS_VOICE_HELP'
                      : 'INBOX_MGMT.TAB_SECTIONS.BOTS_HELP'
                  )
                }}
              </p>
            </div>
            <BotConfiguration :inbox="inbox" />
          </section>
        </div>
        <div v-if="selectedTabKey === 'profile'" class="flex flex-col gap-10">
          <section id="inbox-section-whatsapp-health" class="scroll-mt-4">
            <AccountHealth
              :inbox-id="inbox.id"
              :health-data="healthData"
              :health-error="healthError"
              :is-embedded-signup="isEmbeddedSignupWhatsApp"
              @go-to-configuration="goToWhatsAppConfiguration"
              @business-profile-updated="updateBusinessProfile"
            />
          </section>
        </div>
        <div
          v-if="selectedTabKey === 'configuration'"
          class="flex flex-col gap-10"
        >
          <section
            v-if="showConnectionSection"
            id="inbox-section-connection"
            class="flex flex-col gap-4 mx-6 scroll-mt-4"
            :class="isAWebWidgetInbox ? 'max-w-7xl' : 'max-w-4xl'"
          >
            <div class="flex flex-col gap-1">
              <h3 class="text-heading-2 text-n-slate-12">
                {{ $t('INBOX_MGMT.TAB_SECTIONS.CONNECTION') }}
              </h3>
              <p class="text-body-main text-n-slate-11 mb-0">
                {{ $t('INBOX_MGMT.TAB_SECTIONS.CONNECTION_HELP') }}
              </p>
            </div>
            <BandwidthConfiguration
              v-if="isBandwidthInbox"
              :key="inbox.id"
              :inbox="inbox"
            />
            <ConfigurationPage v-else :inbox="inbox" />
          </section>
          <section
            v-if="showWebhookCheck"
            id="inbox-section-webhook-check"
            class="mx-6 max-w-4xl scroll-mt-4"
          >
            <WhatsappWebhookCheck :key="inbox.id" :inbox-id="inbox.id" />
          </section>
          <section
            v-if="healthSectionKey === 'twilio-health'"
            id="inbox-section-twilio-health"
            class="scroll-mt-4"
          >
            <TwilioHealth
              :health-data="healthData"
              :is-loading="isLoadingHealth"
              :error="healthErrorMessage"
              :is-registering-webhook="isRegisteringWebhook"
              @register-webhook="registerWebhook"
            />
          </section>
          <section
            id="inbox-section-crm-send-guards"
            class="mx-6 max-w-4xl scroll-mt-4"
          >
            <CrmSendGuardsPage :key="inbox.id" :inbox="inbox" />
          </section>
        </div>
        <div v-if="selectedTabKey === 'wa-voice-calls'" class="mx-6 max-w-4xl">
          <WhatsappVoiceCallsPage
            :key="inbox.id"
            :inbox="inbox"
            @go-to-configuration="goToWhatsAppConfiguration"
          />
        </div>
        <div v-if="selectedTabKey === 'twilio-voice'" class="mx-6 max-w-4xl">
          <TwilioVoiceSettingsPage
            :key="inbox.id"
            :inbox="inbox"
            @open-who-answers="openTab('collaborators', 'bot-configuration')"
          />
        </div>
        <div v-if="selectedTabKey === 'csat'">
          <CustomerSatisfactionPage :inbox="inbox" />
        </div>
        <div v-if="selectedTabKey === 'pre-chat-form'">
          <PreChatFormSettings :inbox="inbox" />
        </div>
        <div v-if="selectedTabKey === 'auto-messages'">
          <AutoMessages
            :inbox="inbox"
            :show-ai="aiAgentsOn"
            class="max-w-4xl"
          />
        </div>
        <div
          v-if="selectedTabKey === 'messenger-profile'"
          class="mx-6 max-w-4xl"
        >
          <MessengerProfilePage
            :key="inbox.id"
            :inbox="inbox"
            @open-who-answers="openTab('collaborators', 'bot-configuration')"
          />
        </div>
        <WhatsappManualMigrationDialog
          v-if="showWhatsAppManualMigration"
          ref="whatsappManualMigrationDialog"
          :inbox="inbox"
          :is-loading="isTransferringWhatsAppToManual"
          @reconnect="transferWhatsAppToManualSetup"
        />
      </div>
    </section>
  </div>
</template>
