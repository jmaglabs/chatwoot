<script>
import { ref } from 'vue';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useKeyboardEvents } from 'dashboard/composables/useKeyboardEvents';
import { useAccountModules } from 'dashboard/composables/useAccountModules';
import FileUpload from 'vue-upload-component';
import * as ActiveStorage from 'activestorage';
import inboxMixin from 'shared/mixins/inboxMixin';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { getAllowedFileTypesByChannel } from '@chatwoot/utils';
import RequestContactInfoButton from '../RequestContactInfoButton.vue';
import ShareMenuItems from '../conversation/SharedAttachments/ShareMenuItems.vue';
import { shareKindsFor } from '../conversation/SharedAttachments/helpers';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { SYSTEMS, userSystems } from 'dashboard/helper/systems';
import {
  enabledPaymentMethods,
  paymentButtonLabel,
} from 'dashboard/helper/paymentRequestSettings';
import { mapGetters } from 'vuex';
import NextButton from 'dashboard/components-next/button/Button.vue';

export default {
  name: 'ReplyBottomPanel',
  components: {
    NextButton,
    FileUpload,
    RequestContactInfoButton,
    ShareMenuItems,
  },
  mixins: [inboxMixin],
  props: {
    isNote: {
      type: Boolean,
      default: false,
    },
    onSend: {
      type: Function,
      default: () => {},
    },
    sendButtonText: {
      type: String,
      default: '',
    },
    recordingAudioDurationText: {
      type: String,
      default: '00:00',
    },
    // inbox prop is used in /mixins/inboxMixin,
    // remove this props when refactoring to composable if not needed
    // eslint-disable-next-line vue/no-unused-properties
    inbox: {
      type: Object,
      default: () => ({}),
    },
    showFileUpload: {
      type: Boolean,
      default: false,
    },
    showAudioRecorder: {
      type: Boolean,
      default: false,
    },
    onFileUpload: {
      type: Function,
      default: () => {},
    },
    toggleEmojiPicker: {
      type: Function,
      default: () => {},
    },
    toggleAudioRecorder: {
      type: Function,
      default: () => {},
    },
    toggleAudioRecorderPlayPause: {
      type: Function,
      default: () => {},
    },
    isRecordingAudio: {
      type: Boolean,
      default: false,
    },
    recordingAudioState: {
      type: String,
      default: '',
    },
    isSendDisabled: {
      type: Boolean,
      default: false,
    },
    isOnPrivateNote: {
      type: Boolean,
      default: false,
    },
    enableMultipleFileUpload: {
      type: Boolean,
      default: true,
    },
    enableWhatsAppTemplates: {
      type: Boolean,
      default: false,
    },
    enableContentTemplates: {
      type: Boolean,
      default: false,
    },
    // eslint-disable-next-line vue/no-unused-properties
    message: {
      type: String,
      default: '',
    },
    newConversationModalActive: {
      type: Boolean,
      default: false,
    },
    portalSlug: {
      type: String,
      required: true,
    },
    conversationType: {
      type: String,
      default: '',
    },
    isEditorDisabled: {
      type: Boolean,
      default: false,
    },
    // Phone reply box: the tools go into a "+" menu and the send button is
    // only an arrow, so the box is one line beside the text field.
    compact: {
      type: Boolean,
      default: false,
    },
  },
  emits: [
    'insertQuickReply',
    'toggleInsertArticle',
    'selectWhatsappTemplate',
    'selectContentTemplate',
    'requestContactInfoTemplate',
    'selectWhatsappFlow',
    'requestPayment',
    'shortenLink',
    'shareLocation',
    'shareContact',
  ],
  setup(props) {
    const { setSignatureFlagForInbox, fetchSignatureFlagFromUISettings } =
      useUISettings();
    const { isModuleOn } = useAccountModules();

    const uploadRef = ref(false);
    const isToolsMenuOpen = ref(false);
    const isAttachMenuOpen = ref(false);

    const keyboardEvents = {
      '$mod+Alt+KeyA': {
        action: () => {
          // Skip if editor is disabled (e.g., WhatsApp 24-hour window expired)
          if (props.isEditorDisabled) return;

          // TODO: This is really hacky, we need to replace the file picker component with
          // a custom one, where the logic and the component markup is isolated.
          // Once we have the custom component, we can remove the hacky logic below.

          const uploadTriggerButton = document.querySelector(
            '#conversationAttachment'
          );
          if (uploadTriggerButton) uploadTriggerButton.click();
        },
        allowOnFocusedInput: true,
      },
    };

    useKeyboardEvents(keyboardEvents);

    return {
      setSignatureFlagForInbox,
      fetchSignatureFlagFromUISettings,
      uploadRef,
      isToolsMenuOpen,
      isAttachMenuOpen,
      isModuleOn,
      FEATURE_FLAGS,
    };
  },
  computed: {
    ...mapGetters({
      accountId: 'getCurrentAccountId',
      isFeatureEnabledonAccount: 'accounts/isFeatureEnabledonAccount',
      getAccount: 'accounts/getAccount',
      currentUser: 'getCurrentUser',
    }),
    accountSettings() {
      return this.getAccount(this.accountId)?.settings;
    },
    // Name and payment methods come from Configurações > Solicitação de
    // pagamento; with every method off there is nothing to request.
    showPaymentRequest() {
      return (
        !this.isOnPrivateNote &&
        !this.isEditorDisabled &&
        enabledPaymentMethods(this.accountSettings).length > 0
      );
    },
    paymentRequestLabel() {
      return (
        paymentButtonLabel(this.accountSettings) ||
        this.$t('PAYMENT_REQUEST.BUTTON')
      );
    },
    // For who has the Short links system, where the installation has it. The
    // link goes into the text, so not while an audio is being recorded.
    showShortenLink() {
      return (
        !this.isEditorDisabled &&
        !this.isRecordingAudio &&
        userSystems(this.currentUser, this.accountId).includes(SYSTEMS.LINKS)
      );
    },
    wrapClass() {
      return {
        'is-note-mode': this.isNote,
      };
    },
    showAttachButton() {
      if (this.isEditorDisabled) return false;
      return this.showFileUpload || this.isNote;
    },
    // Location and contact, in the inboxes that send them as such.
    showShareItems() {
      return !this.isNote && shareKindsFor(this.inbox).length > 0;
    },
    uploadProps() {
      return {
        inputId: 'conversationAttachment',
        size: 4096 * 4096,
        accept: this.allowedFileTypes,
        multiple: this.enableMultipleFileUpload,
        drop: this.enableDragAndDrop,
        dropDirectory: false,
        data: {
          direct_upload_url: '/rails/active_storage/direct_uploads',
          direct_upload: true,
        },
      };
    },
    showAudioRecorderButton() {
      if (this.isEditorDisabled) return false;
      if (this.isALineChannel || this.isATiktokChannel) {
        return false;
      }
      // Disable audio recorder for safari browser as recording is not supported
      // const isSafari = /^((?!chrome|android|crios|fxios).)*safari/i.test(
      //   navigator.userAgent
      // );

      return (
        this.isFeatureEnabledonAccount(
          this.accountId,
          FEATURE_FLAGS.VOICE_RECORDER
        ) && this.showAudioRecorder
        // !isSafari
      );
    },
    showAudioPlayStopButton() {
      if (this.isEditorDisabled) return false;
      return this.showAudioRecorder && this.isRecordingAudio;
    },
    isInstagramDM() {
      return this.conversationType === 'instagram_direct_message';
    },
    allowedFileTypes() {
      if (this.isOnPrivateNote) {
        return getAllowedFileTypesByChannel();
      }

      let channelType = this.channelType || this.inbox?.channel_type;
      if (this.isAnInstagramChannel || this.isInstagramDM) {
        channelType = INBOX_TYPES.INSTAGRAM;
      }

      return getAllowedFileTypesByChannel({
        channelType,
        medium: this.inbox?.medium,
      });
    },
    enableDragAndDrop() {
      return !this.newConversationModalActive;
    },
    audioRecorderPlayStopIcon() {
      switch (this.recordingAudioState) {
        // playing paused recording stopped inactive destroyed
        case 'playing':
          return 'i-ph-pause';
        case 'paused':
          return 'i-ph-play';
        case 'stopped':
          return 'i-ph-play';
        default:
          return 'i-ph-stop';
      }
    },
    showMessageSignatureButton() {
      if (this.isEditorDisabled) return false;
      return !this.isOnPrivateNote;
    },
    sendWithSignature() {
      // channelType is sourced from inboxMixin
      return this.fetchSignatureFlagFromUISettings(this.channelType);
    },
    signatureToggleTooltip() {
      return this.sendWithSignature
        ? this.$t('CONVERSATION.FOOTER.DISABLE_SIGN_TOOLTIP')
        : this.$t('CONVERSATION.FOOTER.ENABLE_SIGN_TOOLTIP');
    },
    enableInsertArticleInReply() {
      return this.portalSlug;
    },
  },
  mounted() {
    ActiveStorage.start();
  },
  methods: {
    toggleMessageSignature() {
      this.setSignatureFlagForInbox(this.channelType, !this.sendWithSignature);
    },
    toggleInsertArticle() {
      this.$emit('toggleInsertArticle');
    },
    closeToolsMenu() {
      this.isToolsMenuOpen = false;
    },
    closeAttachMenu() {
      this.isAttachMenuOpen = false;
    },
    // A row of a menu runs its action and closes the menu.
    runTool(action) {
      this.closeToolsMenu();
      this.closeAttachMenu();
      action();
    },
    onAttachRowClick() {
      // The label of the upload opens the file picker by itself; the menu
      // only closes after the click reached it.
      this.$nextTick(() => {
        this.closeToolsMenu();
        this.closeAttachMenu();
      });
    },
  },
};
</script>

<template>
  <div
    class="flex items-end justify-between"
    :class="[
      wrapClass,
      compact ? 'reply-bottom-panel--compact gap-1' : 'gap-2 p-3',
    ]"
  >
    <div
      v-if="compact"
      v-on-clickaway="closeToolsMenu"
      class="compact-start relative flex items-center gap-1"
    >
      <NextButton
        icon="i-lucide-plus"
        slate
        faded
        sm
        class="!rounded-full transition-transform"
        :class="{ 'rotate-45': isToolsMenuOpen }"
        :aria-label="$t('CONVERSATION.REPLYBOX.MORE_TOOLS.BUTTON')"
        :aria-expanded="isToolsMenuOpen"
        aria-haspopup="menu"
        data-testid="reply-tools-button"
        @click="isToolsMenuOpen = !isToolsMenuOpen"
      />
      <NextButton
        v-if="showAudioPlayStopButton"
        :icon="audioRecorderPlayStopIcon"
        slate
        faded
        sm
        :label="recordingAudioDurationText"
        @click="toggleAudioRecorderPlayPause"
      />
      <NextButton
        v-if="showAudioRecorderButton && isRecordingAudio"
        v-tooltip.top-end="$t('CONVERSATION.REPLYBOX.TIP_AUDIORECORDER_ICON')"
        icon="i-ph-microphone-slash"
        slate
        faded
        sm
        :aria-label="$t('CONVERSATION.REPLYBOX.TIP_AUDIORECORDER_ICON')"
        @click="toggleAudioRecorder"
      />
      <!-- v-show: the upload stays mounted for drag and drop and the
      attachment shortcut while the menu is closed. -->
      <div
        v-show="isToolsMenuOpen"
        role="menu"
        data-testid="reply-tools-menu"
        class="absolute bottom-full mb-2 ltr:left-0 rtl:right-0 z-50 flex flex-col w-max min-w-[13rem] max-w-[calc(100vw-2rem)] max-h-[min(60vh,24rem)] overflow-y-auto p-1 rounded-xl border border-n-weak bg-n-alpha-3 backdrop-blur-[100px] shadow-lg"
      >
        <button
          v-if="!isEditorDisabled"
          type="button"
          role="menuitem"
          class="reply-tools-menu-item"
          @click="runTool(toggleEmojiPicker)"
        >
          <span
            class="i-ph-smiley-sticker size-4 shrink-0"
            aria-hidden="true"
          />
          {{ $t('CONVERSATION.REPLYBOX.MORE_TOOLS.EMOJI') }}
        </button>
        <FileUpload
          v-if="showAttachButton"
          ref="uploadRef"
          class="reply-tools-menu-item"
          v-bind="uploadProps"
          @input-file="onFileUpload"
          @click="onAttachRowClick"
        >
          <span class="i-ph-paperclip size-4 shrink-0" aria-hidden="true" />
          {{ $t('CONVERSATION.REPLYBOX.TIP_ATTACH_ICON') }}
        </FileUpload>
        <ShareMenuItems
          v-if="showShareItems"
          :inbox="inbox"
          :disabled="isEditorDisabled"
          @location="runTool(() => $emit('shareLocation'))"
          @contact="runTool(() => $emit('shareContact'))"
        />
        <button
          v-if="showAudioRecorderButton && !isRecordingAudio"
          type="button"
          role="menuitem"
          class="reply-tools-menu-item"
          @click="runTool(toggleAudioRecorder)"
        >
          <span class="i-ph-microphone size-4 shrink-0" aria-hidden="true" />
          {{ $t('CONVERSATION.REPLYBOX.TIP_AUDIORECORDER_ICON') }}
        </button>
        <button
          v-if="!isEditorDisabled"
          type="button"
          role="menuitem"
          class="reply-tools-menu-item"
          data-testid="reply-tools-quick-replies"
          @click="runTool(() => $emit('insertQuickReply'))"
        >
          <span
            class="i-lucide-message-square-text size-4 shrink-0"
            aria-hidden="true"
          />
          {{ $t('CONVERSATION.REPLYBOX.MORE_TOOLS.QUICK_REPLIES') }}
        </button>
        <button
          v-if="showMessageSignatureButton"
          type="button"
          role="menuitem"
          class="reply-tools-menu-item"
          @click="runTool(toggleMessageSignature)"
        >
          <span class="i-ph-signature size-4 shrink-0" aria-hidden="true" />
          {{ signatureToggleTooltip }}
        </button>
        <button
          v-if="enableWhatsAppTemplates"
          type="button"
          role="menuitem"
          class="reply-tools-menu-item"
          @click="runTool(() => $emit('selectWhatsappTemplate'))"
        >
          <span class="i-ph-whatsapp-logo size-4 shrink-0" aria-hidden="true" />
          {{ $t('CONVERSATION.FOOTER.WHATSAPP_TEMPLATES') }}
        </button>
        <RequestContactInfoButton
          v-if="!isOnPrivateNote"
          as-menu-item
          @request-template="runTool(() => $emit('requestContactInfoTemplate'))"
        />
        <button
          v-if="
            isAWhatsAppCloudChannel &&
            !isOnPrivateNote &&
            isModuleOn(FEATURE_FLAGS.WHATSAPP_FLOWS)
          "
          type="button"
          role="menuitem"
          class="reply-tools-menu-item"
          data-test-id="send-whatsapp-flow"
          @click="runTool(() => $emit('selectWhatsappFlow'))"
        >
          <span
            class="i-lucide-clipboard-list size-4 shrink-0"
            aria-hidden="true"
          />
          {{ $t('WHATSAPP_FLOWS.SEND.BUTTON') }}
        </button>
        <button
          v-if="showPaymentRequest"
          type="button"
          role="menuitem"
          class="reply-tools-menu-item"
          data-test-id="request-payment"
          @click="runTool(() => $emit('requestPayment'))"
        >
          <span class="i-lucide-receipt size-4 shrink-0" aria-hidden="true" />
          <span class="min-w-0 break-words">{{ paymentRequestLabel }}</span>
        </button>
        <button
          v-if="showShortenLink"
          type="button"
          role="menuitem"
          class="reply-tools-menu-item"
          data-test-id="shorten-link"
          @click="runTool(() => $emit('shortenLink'))"
        >
          <span class="i-lucide-link size-4 shrink-0" aria-hidden="true" />
          {{ $t('SHORT_LINKS.REPLY.BUTTON') }}
        </button>
        <button
          v-if="enableContentTemplates"
          type="button"
          role="menuitem"
          class="reply-tools-menu-item"
          @click="runTool(() => $emit('selectContentTemplate'))"
        >
          <span class="i-ph-whatsapp-logo size-4 shrink-0" aria-hidden="true" />
          {{ $t('CONVERSATION.REPLYBOX.MORE_TOOLS.CONTENT_TEMPLATES') }}
        </button>
        <button
          v-if="enableInsertArticleInReply"
          type="button"
          role="menuitem"
          class="reply-tools-menu-item"
          @click="runTool(toggleInsertArticle)"
        >
          <span
            class="i-ph-article-ny-times size-4 shrink-0"
            aria-hidden="true"
          />
          {{ $t('HELP_CENTER.ARTICLE_SEARCH.OPEN_ARTICLE_SEARCH') }}
        </button>
      </div>
      <transition name="modal-fade">
        <div
          v-show="uploadRef && uploadRef.dropActive"
          class="flex fixed top-0 right-0 bottom-0 left-0 z-20 flex-col gap-2 justify-center items-center w-full h-full text-n-slate-12 bg-modal-backdrop-light dark:bg-modal-backdrop-dark"
        >
          <fluent-icon icon="cloud-backup" size="40" />
          <h4 class="text-2xl break-words text-n-slate-12">
            {{ $t('CONVERSATION.REPLYBOX.DRAG_DROP') }}
          </h4>
        </div>
      </transition>
    </div>
    <div v-else class="left-wrap">
      <NextButton
        v-if="!isEditorDisabled"
        v-tooltip.top-end="$t('CONVERSATION.REPLYBOX.TIP_EMOJI_ICON')"
        icon="i-ph-smiley-sticker"
        slate
        faded
        sm
        @click="toggleEmojiPicker"
      />
      <div
        v-if="showShareItems"
        v-on-clickaway="closeAttachMenu"
        class="relative"
        @keydown.esc="closeAttachMenu"
      >
        <NextButton
          v-tooltip.top-end="$t('SHARE_IN_CHAT.MENU')"
          icon="i-ph-paperclip"
          slate
          faded
          sm
          :aria-label="$t('SHARE_IN_CHAT.MENU')"
          :aria-expanded="isAttachMenuOpen"
          aria-haspopup="menu"
          data-testid="attach-menu-button"
          @click="isAttachMenuOpen = !isAttachMenuOpen"
        />
        <!-- v-show: the upload stays mounted for drag and drop and the
        attachment shortcut while the menu is closed. -->
        <div
          v-show="isAttachMenuOpen"
          role="menu"
          data-testid="attach-menu"
          class="absolute bottom-full mb-2 ltr:left-0 rtl:right-0 z-50 flex flex-col w-max min-w-[11rem] max-w-[calc(100vw-2rem)] p-1 rounded-xl border border-n-weak bg-n-alpha-3 backdrop-blur-[100px] shadow-lg"
        >
          <FileUpload
            v-if="showAttachButton"
            ref="uploadRef"
            class="reply-tools-menu-item"
            v-bind="uploadProps"
            @input-file="onFileUpload"
            @click="onAttachRowClick"
          >
            <span class="i-lucide-file size-4 shrink-0" aria-hidden="true" />
            {{ $t('SHARE_IN_CHAT.FILE') }}
          </FileUpload>
          <ShareMenuItems
            :inbox="inbox"
            :disabled="isEditorDisabled"
            @location="runTool(() => $emit('shareLocation'))"
            @contact="runTool(() => $emit('shareContact'))"
          />
        </div>
      </div>
      <FileUpload
        v-else-if="showAttachButton"
        ref="uploadRef"
        v-tooltip.top-end="$t('CONVERSATION.REPLYBOX.TIP_ATTACH_ICON')"
        v-bind="uploadProps"
        @input-file="onFileUpload"
      >
        <NextButton
          v-if="showAttachButton"
          v-tooltip.top-end="$t('CONVERSATION.REPLYBOX.TIP_ATTACH_ICON')"
          icon="i-ph-paperclip"
          slate
          faded
          sm
        />
      </FileUpload>
      <NextButton
        v-if="showAudioRecorderButton"
        v-tooltip.top-end="$t('CONVERSATION.REPLYBOX.TIP_AUDIORECORDER_ICON')"
        :icon="!isRecordingAudio ? 'i-ph-microphone' : 'i-ph-microphone-slash'"
        slate
        faded
        sm
        @click="toggleAudioRecorder"
      />
      <NextButton
        v-if="showAudioPlayStopButton"
        :icon="audioRecorderPlayStopIcon"
        slate
        faded
        sm
        :label="recordingAudioDurationText"
        @click="toggleAudioRecorderPlayPause"
      />
      <NextButton
        v-if="showMessageSignatureButton"
        v-tooltip.top-end="signatureToggleTooltip"
        icon="i-ph-signature"
        slate
        faded
        sm
        @click="toggleMessageSignature"
      />
      <NextButton
        v-if="enableWhatsAppTemplates"
        v-tooltip.top-end="$t('CONVERSATION.FOOTER.WHATSAPP_TEMPLATES')"
        icon="i-ph-whatsapp-logo"
        slate
        faded
        sm
        @click="$emit('selectWhatsappTemplate')"
      />
      <RequestContactInfoButton
        v-if="!isOnPrivateNote"
        @request-template="$emit('requestContactInfoTemplate')"
      />
      <NextButton
        v-if="
          isAWhatsAppCloudChannel &&
          !isOnPrivateNote &&
          isModuleOn(FEATURE_FLAGS.WHATSAPP_FLOWS)
        "
        v-tooltip.top-end="$t('WHATSAPP_FLOWS.SEND.BUTTON')"
        icon="i-lucide-clipboard-list"
        slate
        faded
        sm
        data-test-id="send-whatsapp-flow"
        @click="$emit('selectWhatsappFlow')"
      />
      <NextButton
        v-if="showPaymentRequest"
        v-tooltip.top-end="paymentRequestLabel"
        icon="i-lucide-receipt"
        slate
        faded
        sm
        data-test-id="request-payment"
        @click="$emit('requestPayment')"
      />
      <NextButton
        v-if="showShortenLink"
        v-tooltip.top-end="$t('SHORT_LINKS.REPLY.BUTTON')"
        icon="i-lucide-link"
        slate
        faded
        sm
        :aria-label="$t('SHORT_LINKS.REPLY.BUTTON')"
        data-test-id="shorten-link"
        @click="$emit('shortenLink')"
      />
      <NextButton
        v-if="enableContentTemplates"
        v-tooltip.top-end="'Content Templates'"
        icon="i-ph-whatsapp-logo"
        slate
        faded
        sm
        @click="$emit('selectContentTemplate')"
      />
      <transition name="modal-fade">
        <div
          v-show="uploadRef && uploadRef.dropActive"
          class="flex fixed top-0 right-0 bottom-0 left-0 z-20 flex-col gap-2 justify-center items-center w-full h-full text-n-slate-12 bg-modal-backdrop-light dark:bg-modal-backdrop-dark"
        >
          <fluent-icon icon="cloud-backup" size="40" />
          <h4 class="text-2xl break-words text-n-slate-12">
            {{ $t('CONVERSATION.REPLYBOX.DRAG_DROP') }}
          </h4>
        </div>
      </transition>
      <NextButton
        v-if="enableInsertArticleInReply"
        v-tooltip.top-end="$t('HELP_CENTER.ARTICLE_SEARCH.OPEN_ARTICLE_SEARCH')"
        icon="i-ph-article-ny-times"
        slate
        faded
        sm
        @click="toggleInsertArticle"
      />
    </div>
    <div class="right-wrap" :class="{ 'compact-end': compact }">
      <NextButton
        v-if="compact"
        icon="i-lucide-send-horizontal"
        type="submit"
        sm
        :color="isNote ? 'amber' : 'blue'"
        :disabled="isSendDisabled"
        :aria-label="sendButtonText"
        class="flex-shrink-0 !rounded-full rtl:[&_span]:rotate-180"
        data-testid="reply-send-compact"
        @click="onSend"
      />
      <NextButton
        v-else
        :label="sendButtonText"
        type="submit"
        sm
        :color="isNote ? 'amber' : 'blue'"
        :disabled="isSendDisabled"
        class="flex-shrink-0"
        @click="onSend"
      />
    </div>
  </div>
</template>

<style lang="scss" scoped>
// On narrow screens (320–375 px) the tool buttons wrap to a second row,
// so the send button always stays inside the reply box.
.left-wrap {
  @apply items-center flex flex-wrap gap-2 min-w-0;
}

.right-wrap {
  @apply flex flex-shrink-0;
}

// Rows of the "+" menu of the phone reply box and of the attachment menu (also
// used by RequestContactInfoButton as-menu-item and ShareMenuItems).
:deep(.reply-tools-menu-item) {
  @apply flex items-center gap-3 w-full min-h-10 px-3 py-2 rounded-lg text-sm text-start text-n-slate-12 cursor-pointer select-none;

  &:hover:not(:disabled),
  &:focus-visible {
    @apply bg-n-alpha-2;
  }

  &:disabled {
    @apply opacity-50 cursor-not-allowed;
  }
}

:deep(.file-uploads.reply-tools-menu-item) {
  @apply overflow-visible;
}

:deep(.file-uploads) {
  label {
    @apply cursor-pointer;
  }

  &:hover button {
    @apply enabled:bg-n-slate-9/20;
  }
}
</style>
