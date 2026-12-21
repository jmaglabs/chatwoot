<script>
import { provide } from 'vue';
import { mapGetters } from 'vuex';
import { useUISettings } from 'dashboard/composables/useUISettings';
import {
  CONTACT_CONVERSATION_NAVIGATION,
  useContactConversationNavigation,
} from 'dashboard/composables/useContactConversationNavigation';
import { useAccount } from 'dashboard/composables/useAccount';
import ChatList from '../../../components/ChatList.vue';
import ConversationBox from '../../../components/widgets/conversation/ConversationBox.vue';
import wootConstants from 'dashboard/constants/globals';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CmdBarConversationSnooze from 'dashboard/routes/dashboard/commands/CmdBarConversationSnooze.vue';
import { emitter } from 'shared/helpers/mitt';
import SidepanelSwitch from 'dashboard/components-next/Conversation/SidepanelSwitch.vue';
import ConversationSidebar from 'dashboard/components/widgets/conversation/ConversationSidebar.vue';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { conversationHomeRoute, inboxHomeRoute } from './helpers/channelHome';

export default {
  components: {
    ChatList,
    ConversationBox,
    CmdBarConversationSnooze,
    SidepanelSwitch,
    ConversationSidebar,
  },
  beforeRouteLeave(to, from, next) {
    // Clear selected state if navigating away from a conversation to a route without a conversationId to prevent stale data issues
    // and resolves timing issues during navigation with conversation view and other screens
    if (this.conversationId) {
      this.$store.dispatch('clearSelectedState');
    }
    next(); // Continue with navigation
  },
  props: {
    inboxId: {
      type: [String, Number],
      default: 0,
    },
    conversationId: {
      type: [String, Number],
      default: 0,
    },
    label: {
      type: String,
      default: '',
    },
    teamId: {
      type: String,
      default: '',
    },
    conversationType: {
      type: String,
      default: '',
    },
    foldersId: {
      type: [String, Number],
      default: 0,
    },
  },
  setup() {
    const { uiSettings, updateUISettings, isOnExpandedLayout } =
      useUISettings();
    const { accountId } = useAccount();
    provide(
      CONTACT_CONVERSATION_NAVIGATION,
      useContactConversationNavigation()
    );

    return {
      uiSettings,
      updateUISettings,
      isOnExpandedLayout,
      accountId,
    };
  },
  data() {
    return {
      showSearchModal: false,
    };
  },
  computed: {
    ...mapGetters({
      chatList: 'getAllConversations',
      currentChat: 'getSelectedChat',
      getInbox: 'inboxes/getInbox',
    }),
    isWebmailView() {
      return this.conversationType === wootConstants.CONVERSATION_TYPE.WEBMAIL;
    },
    // A phone conversation opened from "Ligações": it is in no list, so it takes the page.
    isCallsView() {
      return this.conversationType === wootConstants.CONVERSATION_TYPE.CALLS;
    },
    isExpanded() {
      return this.isCallsView || this.isOnExpandedLayout;
    },
    showConversationList() {
      return this.isOnExpandedLayout ? !this.conversationId : true;
    },
    showMessageView() {
      return this.conversationId ? true : !this.isOnExpandedLayout;
    },
    shouldShowSidebar() {
      if (!this.currentChat.id) {
        return false;
      }

      const { is_contact_sidebar_open: isContactSidebarOpen } = this.uiSettings;
      return isContactSidebarOpen;
    },
  },
  watch: {
    conversationId() {
      this.fetchConversationIfUnavailable();
    },
    // A direct link can land in "Ligações" after this view was mounted.
    isCallsView(isCallsView) {
      if (isCallsView) this.fetchConversationIfUnavailable();
    },
  },

  created() {
    // Clear selected state early if no conversation is selected
    // This prevents child components from accessing stale data
    // and resolves timing issues during navigation
    // with conversation view and other screens
    if (!this.conversationId) {
      this.$store.dispatch('clearSelectedState');
    }
  },

  mounted() {
    this.$store.dispatch('agents/get');
    this.$store.dispatch('portals/index');
    this.initialize();
    this.$watch('$store.state.route', () => this.initialize());
    // Inboxes can load after the page opens a direct link.
    this.$watch(
      () => this.inboxChannel(this.inboxId),
      channel => channel && this.redirectInbox()
    );
    this.$watch('chatList.length', () => {
      this.setActiveChat();
    });
    // In the other views the list asks for the conversation when it loads.
    if (this.isCallsView) this.fetchConversationIfUnavailable();
  },

  methods: {
    onConversationLoad() {
      this.fetchConversationIfUnavailable();
    },
    initialize() {
      if (this.redirectInbox()) return;
      this.$store.dispatch('setActiveInbox', this.inboxId);
      this.setActiveChat();
    },
    inboxChannel(inboxId) {
      return this.getInbox(Number(inboxId))?.channel_type;
    },
    // This view was opened from the page of the channel itself.
    isChannelPage(channel) {
      return (
        (this.isWebmailView && channel === INBOX_TYPES.EMAIL) ||
        (this.isCallsView && channel === INBOX_TYPES.TWILIO_VOICE)
      );
    },
    // Emails live in the Webmail and phone calls in "Ligações": a direct link to
    // their inboxes and conversations in the conversation screens opens there instead.
    redirectInbox() {
      if (!this.inboxId) return false;
      const channel = this.inboxChannel(this.inboxId);
      if (this.isChannelPage(channel)) return false;

      const target = {
        channel,
        accountId: this.accountId,
        inboxId: this.inboxId,
      };
      return this.replaceRoute(
        this.conversationId
          ? conversationHomeRoute({
              ...target,
              conversationId: this.conversationId,
              messageId: this.$route.query.messageId,
            })
          : inboxHomeRoute(target)
      );
    },
    redirectConversation(conversation) {
      const channel =
        conversation.meta?.channel || this.inboxChannel(conversation.inbox_id);
      if (this.isChannelPage(channel)) return false;

      return this.replaceRoute(
        conversationHomeRoute({
          channel,
          accountId: this.accountId,
          conversationId: conversation.id,
          inboxId: conversation.inbox_id,
          messageId: this.$route.query.messageId,
        })
      );
    },
    replaceRoute(route) {
      if (!route) return false;
      this.$router.replace(route);
      return true;
    },
    toggleConversationLayout() {
      const { LAYOUT_TYPES } = wootConstants;
      const {
        conversation_display_type:
          conversationDisplayType = LAYOUT_TYPES.CONDENSED,
      } = this.uiSettings;
      const newViewType =
        conversationDisplayType === LAYOUT_TYPES.CONDENSED
          ? LAYOUT_TYPES.EXPANDED
          : LAYOUT_TYPES.CONDENSED;
      this.updateUISettings({
        conversation_display_type: newViewType,
        previously_used_conversation_display_type: newViewType,
      });
    },
    fetchConversationIfUnavailable() {
      if (!this.conversationId) {
        return;
      }
      const chat = this.findConversation();
      if (!chat) {
        this.$store.dispatch('getConversation', this.conversationId);
      }
    },
    findConversation() {
      const conversationId = parseInt(this.conversationId, 10);
      const [chat] = this.chatList.filter(c => c.id === conversationId);
      return chat;
    },
    setActiveChat() {
      if (this.conversationId) {
        const selectedConversation = this.findConversation();
        // If conversation doesn't exist or selected conversation is same as the active
        // conversation, don't set active conversation.
        if (
          !selectedConversation ||
          selectedConversation.id === this.currentChat.id
        ) {
          return;
        }
        if (this.redirectConversation(selectedConversation)) return;
        const { messageId } = this.$route.query;
        this.$store
          .dispatch('setActiveChat', {
            data: selectedConversation,
            after: messageId,
          })
          .then(() => {
            emitter.emit(BUS_EVENTS.SCROLL_TO_MESSAGE, { messageId });
          });
      } else {
        this.$store.dispatch('clearSelectedState');
      }
    },
    onSearch() {
      this.showSearchModal = true;
    },
    closeSearch() {
      this.showSearchModal = false;
    },
  },
};
</script>

<template>
  <section class="flex w-full h-full min-w-0">
    <ChatList
      v-if="!isCallsView"
      :show-conversation-list="showConversationList"
      :conversation-inbox="inboxId"
      :label="label"
      :team-id="teamId"
      :conversation-type="conversationType"
      :folders-id="foldersId"
      :is-on-expanded-layout="isOnExpandedLayout"
      @conversation-load="onConversationLoad"
    />
    <ConversationBox
      v-if="showMessageView"
      :inbox-id="inboxId"
      :is-on-expanded-layout="isExpanded"
    >
      <SidepanelSwitch v-if="currentChat.id" />
    </ConversationBox>
    <ConversationSidebar v-if="shouldShowSidebar" :current-chat="currentChat" />
    <CmdBarConversationSnooze />
  </section>
</template>
