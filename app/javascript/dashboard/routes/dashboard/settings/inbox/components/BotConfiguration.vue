<script>
import { mapGetters } from 'vuex';
import { useAlert } from 'dashboard/composables';
import SettingsFieldSection from 'dashboard/components-next/Settings/SettingsFieldSection.vue';
import LoadingState from 'dashboard/components/widgets/LoadingState.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import SelectInput from 'dashboard/components-next/select/Select.vue';
import ConfirmDialog from 'dashboard/components-next/dialog/Dialog.vue';
import InboxAiAgents from 'dashboard/routes/dashboard/crm/aiAgents/components/InboxAiAgents.vue';
import InboxChatbots from 'dashboard/routes/dashboard/crm/chatbots/components/InboxChatbots.vue';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { isAccountModuleOff } from 'dashboard/helper/accountModules';
import { INBOX_TYPES } from 'dashboard/helper/inbox';

const MODES = {
  INTERNAL: 'crm_ai_agents',
  EXTERNAL: 'external_bot',
  CHATBOT: 'chatbot',
  CHATBOT_AI: 'chatbot_and_ai',
  NONE: 'none',
};

// Modes where the internal AI agents and the chatbots answer.
const AI_MODES = [MODES.INTERNAL, MODES.CHATBOT_AI];
const CHATBOT_MODES = [MODES.CHATBOT, MODES.CHATBOT_AI];

// Inbox automation tab. Each inbox uses ONE mode: internal AI (one agent, or one
// router that chooses between agents), one external bot (webhook, API or MCP: Claude, Codex
// and others), chatbots, chatbots that hand over to the internal AI, or none.
// The backend refuses an external bot with anything else; here what the chosen
// mode does not use must be removed before it can be set. "None" asks first and
// then turns off what is connected. Agents, chatbots and bots only count once
// connected: until then the inbox is still on "None".
// A "Ligação (Twilio)" inbox offers only what answers a call: an AI agent (or
// router) that talks by voice, or "None", where the call rings the team. This
// is the only place to choose it (the Calls tab has just the voice settings).
// An external bot or chatbot connected before still shows, to be removed.
export default {
  components: {
    ConfirmDialog,
    InboxAiAgents,
    InboxChatbots,
    LoadingState,
    SettingsFieldSection,
    NextButton,
    SelectInput,
  },
  props: {
    inbox: {
      type: Object,
      default: () => ({}),
    },
  },
  data() {
    return {
      MODES,
      selectedAgentBotId: null,
      selectedMode: null,
      linkedCount: 0,
      chatbotCount: 0,
      isUnlinking: false,
      isUnlinkingChatbots: false,
      botsLoaded: false,
      agentsLoaded: false,
      chatbotsLoaded: false,
      loadFailed: false,
      isConfirmingNone: false,
      isTurningOff: false,
    };
  },
  computed: {
    ...mapGetters({
      agentBots: 'agentBots/getBots',
      uiFlags: 'agentBots/getUIFlags',
      accountId: 'getCurrentAccountId',
      getAccount: 'accounts/getAccount',
      isFeatureEnabledonAccount: 'accounts/isFeatureEnabledonAccount',
    }),
    // AI agents module (Super Admin > account > Modules)
    aiAgentsEnabled() {
      return !isAccountModuleOff(
        this.getAccount?.(this.accountId),
        FEATURE_FLAGS.AI_AGENTS
      );
    },
    chatbotsEnabled() {
      return !isAccountModuleOff(
        this.getAccount?.(this.accountId),
        FEATURE_FLAGS.CHATBOTS
      );
    },
    externalBotsEnabled() {
      return this.isFeatureEnabledonAccount(
        this.accountId,
        FEATURE_FLAGS.AGENT_BOTS
      );
    },
    isVoiceInbox() {
      return this.inbox?.channel_type === INBOX_TYPES.TWILIO_VOICE;
    },
    currentInboxId() {
      return this.inbox?.id || this.$route.params.inboxId;
    },
    activeAgentBot() {
      return this.$store.getters['agentBots/getActiveAgentBot'](
        this.currentInboxId
      );
    },
    botConnected() {
      return Boolean(this.activeAgentBot?.id);
    },
    // Dialogflow (Settings > Integrations) also answers on its own; the
    // backend counts it as an external bot, so the tab does too.
    dialogflowActive() {
      const getIntegration = this.$store.getters['integrations/getIntegration'];
      const hooks = getIntegration?.('dialogflow')?.hooks || [];
      return hooks.some(
        hook =>
          hook.status && String(hook.inbox?.id) === String(this.currentInboxId)
      );
    },
    externalInUse() {
      return this.botConnected || this.dialogflowActive;
    },
    currentMode() {
      if (this.externalInUse) return MODES.EXTERNAL;
      if (this.chatbotCount > 0) {
        return this.linkedCount > 0 ? MODES.CHATBOT_AI : MODES.CHATBOT;
      }
      if (this.linkedCount > 0) return MODES.INTERNAL;
      return null;
    },
    options() {
      if (this.isVoiceInbox) return this.voiceOptions;
      const chatbotModes = [
        MODES.CHATBOT,
        ...(this.aiAgentsEnabled ? [MODES.CHATBOT_AI] : []),
      ];
      return [
        ...(this.aiAgentsEnabled ? [MODES.INTERNAL] : []),
        ...(this.externalBotsEnabled || this.dialogflowActive
          ? [MODES.EXTERNAL]
          : []),
        ...(this.chatbotsEnabled ? chatbotModes : []),
        MODES.NONE,
      ];
    },
    // Modes that do not answer calls show only while in use, to leave them.
    voiceOptions() {
      const inUse = [MODES.EXTERNAL, MODES.CHATBOT, MODES.CHATBOT_AI].includes(
        this.currentMode
      )
        ? [this.currentMode]
        : [];
      return [
        ...(this.aiAgentsEnabled ? [MODES.INTERNAL] : []),
        ...inUse,
        MODES.NONE,
      ];
    },
    isLoaded() {
      return (
        this.botsLoaded &&
        (this.agentsLoaded || !this.aiAgentsEnabled) &&
        (this.chatbotsLoaded || !this.chatbotsEnabled)
      );
    },
    showsAgents() {
      return AI_MODES.includes(this.mode);
    },
    showsChatbots() {
      return CHATBOT_MODES.includes(this.mode);
    },
    // What the chosen mode does not use and must leave first.
    agentsInTheWay() {
      return (
        this.linkedCount > 0 &&
        [MODES.EXTERNAL, MODES.CHATBOT].includes(this.mode)
      );
    },
    chatbotsInTheWay() {
      return (
        this.chatbotCount > 0 &&
        [MODES.EXTERNAL, MODES.INTERNAL].includes(this.mode)
      );
    },
    // What answers here now, null while it is not known.
    modeInUse() {
      if (!this.isLoaded) return null;
      return this.currentMode || (this.loadFailed ? null : MODES.NONE);
    },
    mode() {
      return this.selectedMode || this.modeInUse;
    },
    // Follows the click while the dialog is open and goes back on cancel.
    checkedOption() {
      return this.isConfirmingNone ? MODES.NONE : this.mode;
    },
    nothingChosenYet() {
      return this.modeInUse === MODES.NONE && this.mode !== MODES.NONE;
    },
    // Lines of the confirmation: what leaves this inbox.
    turnOffItems() {
      const items = [];
      if (this.chatbotCount > 0) {
        items.push(this.$t('CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.CHATBOTS'));
      }
      if (this.linkedCount > 0) {
        items.push(this.$t('CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.AGENTS'));
      }
      if (this.botConnected) {
        items.push(
          this.$t('CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.BOT', {
            name: this.activeAgentBot.name,
          })
        );
      }
      if (this.dialogflowActive) {
        items.push(this.$t('CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.DIALOGFLOW'));
      }
      if (!items.length) {
        items.push(this.$t('CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.UNKNOWN'));
      }
      return items;
    },
  },
  watch: {
    activeAgentBot() {
      this.selectedAgentBotId = this.activeAgentBot?.id || null;
    },
  },
  mounted() {
    this.fetchBotData();
  },

  methods: {
    async fetchBotData() {
      const requests = [this.$store.dispatch('integrations/get')];
      if (this.externalBotsEnabled) {
        requests.push(
          this.$store.dispatch('agentBots/get'),
          this.$store.dispatch(
            'agentBots/fetchAgentBotInbox',
            this.currentInboxId
          )
        );
      }
      try {
        // The two lists resolve to false, instead of throwing, when they fail.
        const results = await Promise.all(requests);
        if (results.includes(false)) this.loadFailed = true;
      } catch (error) {
        this.loadFailed = true;
      } finally {
        this.botsLoaded = true;
      }
    },
    onAgentsLoaded(success) {
      this.agentsLoaded = true;
      if (!success) this.loadFailed = true;
    },
    onLinkedCount(count) {
      // Removing the agent or router keeps the list open to pick another one.
      if (!count && this.linkedCount) this.selectedMode = this.mode;
      this.linkedCount = count;
    },
    onChatbotsLoaded(success) {
      this.chatbotsLoaded = true;
      if (!success) this.loadFailed = true;
    },
    onChatbotCount(count) {
      // Removing the last chatbot keeps the list open to pick another one.
      if (!count && this.chatbotCount) this.selectedMode = this.mode;
      // A chatbot checked next to an AI agent: both answer now.
      if (
        count &&
        !this.chatbotCount &&
        this.linkedCount &&
        this.selectedMode === MODES.CHATBOT
      ) {
        this.selectedMode = MODES.CHATBOT_AI;
      }
      this.chatbotCount = count;
    },
    selectMode(option) {
      if (option !== MODES.NONE || this.modeInUse === MODES.NONE) {
        this.selectedMode = option;
        return;
      }
      this.isConfirmingNone = true;
      this.$refs.noneDialog.open();
    },
    async turnOffAutomation() {
      this.isTurningOff = true;
      let message = this.$t('CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.DONE');
      try {
        await this.$store.dispatch('agentBots/turnOffAutomation', {
          inboxId: this.currentInboxId,
        });
        this.selectedMode = MODES.NONE;
        this.loadFailed = false;
        const [refreshed] = await Promise.all([
          this.$store.dispatch('integrations/get'),
          this.$refs.internalAgents?.reload(),
          this.$refs.inboxChatbots?.reload(),
        ]);
        if (refreshed === false) this.loadFailed = true;
      } catch (error) {
        message = this.$t('CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.ERROR');
      } finally {
        this.isTurningOff = false;
        this.$refs.noneDialog?.close();
        useAlert(message);
      }
    },
    async updateActiveAgentBot() {
      try {
        await this.$store.dispatch('agentBots/setAgentBotInbox', {
          inboxId: this.inbox.id,
          // Added this to make sure that empty values are not sent to the API
          botId: this.selectedAgentBotId ? this.selectedAgentBotId : undefined,
        });
        useAlert(this.$t('AGENT_BOTS.BOT_CONFIGURATION.SUCCESS_MESSAGE'));
      } catch (error) {
        useAlert(
          error.message || this.$t('AGENT_BOTS.BOT_CONFIGURATION.ERROR_MESSAGE')
        );
      }
    },
    async disconnectBot() {
      // Stays on this option to connect another bot.
      this.selectedMode = this.mode;
      try {
        await this.$store.dispatch('agentBots/disconnectBot', {
          inboxId: this.inbox.id,
        });
        useAlert(
          this.$t('AGENT_BOTS.BOT_CONFIGURATION.DISCONNECTED_SUCCESS_MESSAGE')
        );
      } catch (error) {
        useAlert(
          error?.message ||
            this.$t('AGENT_BOTS.BOT_CONFIGURATION.DISCONNECTED_ERROR_MESSAGE')
        );
      }
    },
    async unlinkInternalAgents() {
      this.selectedMode = this.mode;
      this.isUnlinking = true;
      try {
        const done = await this.$refs.internalAgents.unlinkAll();
        if (done) useAlert(this.$t('CRM_AI_AGENTS.INBOX.UNLINKED'));
      } finally {
        this.isUnlinking = false;
      }
    },
    async unlinkChatbots() {
      this.selectedMode = this.mode;
      this.isUnlinkingChatbots = true;
      try {
        const done = await this.$refs.inboxChatbots.unlinkAll();
        if (done) useAlert(this.$t('CRM_AI_AGENTS.INBOX.UNLINKED'));
      } finally {
        this.isUnlinkingChatbots = false;
      }
    },
    modeLabel(option) {
      if (this.isVoiceInbox && option === MODES.INTERNAL) {
        return this.$t('CRM_AI_AGENTS.INBOX.MODE.VOICE.AI');
      }
      return {
        [MODES.INTERNAL]: this.$t('CRM_AI_AGENTS.INBOX.MODE.CRM_AI_AGENTS'),
        [MODES.EXTERNAL]: this.$t('CRM_AI_AGENTS.INBOX.MODE.EXTERNAL_BOT'),
        [MODES.CHATBOT]: this.$t('CRM_AI_AGENTS.INBOX.MODE.CHATBOT'),
        [MODES.CHATBOT_AI]: this.$t('CRM_AI_AGENTS.INBOX.MODE.CHATBOT_AI'),
        [MODES.NONE]: this.$t('CRM_AI_AGENTS.INBOX.MODE.NONE'),
      }[option];
    },
    modeHelp(option) {
      if (this.isVoiceInbox) {
        if (option === MODES.INTERNAL) {
          return this.$t('CRM_AI_AGENTS.INBOX.MODE.VOICE.AI_HELP');
        }
        if (option === MODES.NONE) {
          return this.$t('CRM_AI_AGENTS.INBOX.MODE.VOICE.NONE_HELP');
        }
        return this.$t('CRM_AI_AGENTS.INBOX.MODE.VOICE.NOT_FOR_CALLS');
      }
      return {
        [MODES.INTERNAL]: this.$t(
          'CRM_AI_AGENTS.INBOX.MODE.CRM_AI_AGENTS_HELP'
        ),
        [MODES.EXTERNAL]: this.$t('CRM_AI_AGENTS.INBOX.MODE.EXTERNAL_BOT_HELP'),
        [MODES.CHATBOT]: this.$t('CRM_AI_AGENTS.INBOX.MODE.CHATBOT_HELP'),
        [MODES.CHATBOT_AI]: this.$t('CRM_AI_AGENTS.INBOX.MODE.CHATBOT_AI_HELP'),
        [MODES.NONE]: this.$t('CRM_AI_AGENTS.INBOX.MODE.NONE_HELP'),
      }[option];
    },
  },
};
</script>

<template>
  <div class="flex flex-col gap-8 mx-6 max-w-4xl">
    <fieldset
      v-if="options.length > 1"
      data-testid="inbox-automation-mode"
      class="flex flex-col gap-2 p-0 m-0 border-0"
    >
      <legend class="mb-1 text-heading-3 text-n-slate-12">
        {{ $t('CRM_AI_AGENTS.INBOX.MODE.TITLE') }}
      </legend>
      <p class="mb-1 text-body-main text-n-slate-11">
        {{ $t('CRM_AI_AGENTS.INBOX.MODE.DESC') }}
      </p>
      <label
        v-for="option in options"
        :key="option"
        :data-testid="`inbox-mode-${option}`"
        class="flex items-start gap-2 p-3 text-sm border cursor-pointer rounded-xl border-n-weak"
      >
        <input
          :checked="checkedOption === option"
          :disabled="!isLoaded"
          type="radio"
          name="inbox-automation-mode"
          :value="option"
          class="mt-1"
          @change="selectMode(option)"
        />
        <span class="flex flex-col">
          <span class="text-n-slate-12">
            {{ modeLabel(option) }}
            <span
              v-if="modeInUse === option"
              class="inline-block px-2 py-0.5 ms-1 text-xs rounded-full bg-n-teal-3 text-n-teal-11"
            >
              {{ $t('CRM_AI_AGENTS.INBOX.MODE.ACTIVE') }}
            </span>
          </span>
          <span class="text-xs text-n-slate-11">{{ modeHelp(option) }}</span>
        </span>
      </label>
      <p
        v-if="isVoiceInbox"
        data-testid="inbox-mode-voice-note"
        class="mb-0 text-sm text-n-slate-11 break-words"
      >
        {{ $t('CRM_AI_AGENTS.INBOX.MODE.VOICE.NOTE') }}
      </p>
      <p
        v-if="isLoaded && loadFailed"
        role="alert"
        data-testid="inbox-mode-load-error"
        class="mb-0 text-sm text-n-ruby-11"
      >
        {{ $t('CRM_AI_AGENTS.INBOX.MODE.LOAD_ERROR') }}
      </p>
      <p
        v-if="nothingChosenYet"
        data-testid="inbox-mode-nothing-chosen"
        class="mb-0 text-sm text-n-slate-11"
      >
        {{ $t('CRM_AI_AGENTS.INBOX.MODE.NOTHING_CHOSEN') }}
      </p>
    </fieldset>

    <div
      v-if="mode && ![MODES.EXTERNAL, MODES.NONE].includes(mode)"
      class="flex flex-col gap-3 empty:hidden"
    >
      <div
        v-if="botConnected"
        data-testid="inbox-mode-conflict-bot"
        class="flex flex-wrap items-center gap-3 p-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
      >
        <span class="flex-1 min-w-48">
          {{
            $t('CRM_AI_AGENTS.INBOX.MODE.BOT_IN_USE', {
              name: activeAgentBot.name,
            })
          }}
        </span>
        <NextButton
          type="button"
          size="sm"
          faded
          ruby
          data-testid="inbox-mode-disconnect-bot"
          :label="$t('AGENT_BOTS.BOT_CONFIGURATION.DISCONNECT')"
          :is-loading="uiFlags.isDisconnecting"
          @click="disconnectBot"
        />
      </div>
      <div
        v-else-if="dialogflowActive"
        data-testid="inbox-mode-conflict-dialogflow"
        class="p-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
      >
        {{ $t('CRM_AI_AGENTS.INBOX.MODE.DIALOGFLOW_IN_USE') }}
      </div>
      <div
        v-if="mode === MODES.CHATBOT && agentsInTheWay"
        data-testid="inbox-mode-conflict-agents"
        class="flex flex-wrap items-center gap-3 p-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
      >
        <span class="flex-1 min-w-48">
          {{ $t('CRM_AI_AGENTS.INBOX.MODE.AGENTS_IN_USE') }}
        </span>
        <NextButton
          type="button"
          size="sm"
          faded
          ruby
          data-testid="inbox-mode-unlink-agents"
          :label="$t('CRM_AI_AGENTS.INBOX.MODE.UNLINK_AGENTS')"
          :is-loading="isUnlinking"
          @click="unlinkInternalAgents"
        />
      </div>
      <div
        v-if="chatbotsInTheWay"
        data-testid="inbox-mode-conflict-chatbots"
        class="flex flex-wrap items-center gap-3 p-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
      >
        <span class="flex-1 min-w-48">
          {{ $t('CRM_AI_AGENTS.INBOX.MODE.CHATBOTS_IN_USE') }}
        </span>
        <NextButton
          type="button"
          size="sm"
          faded
          ruby
          data-testid="inbox-mode-unlink-chatbots"
          :label="$t('CRM_AI_AGENTS.INBOX.MODE.UNLINK_CHATBOTS')"
          :is-loading="isUnlinkingChatbots"
          @click="unlinkChatbots"
        />
      </div>
    </div>

    <InboxChatbots
      v-if="chatbotsEnabled"
      v-show="showsChatbots"
      ref="inboxChatbots"
      :inbox-id="currentInboxId"
      :locked="externalInUse"
      @linked-count="onChatbotCount"
      @loaded="onChatbotsLoaded"
    />

    <InboxAiAgents
      v-if="aiAgentsEnabled"
      v-show="showsAgents"
      ref="internalAgents"
      :inbox-id="currentInboxId"
      :locked="externalInUse"
      :voice="isVoiceInbox"
      @linked-count="onLinkedCount"
      @loaded="onAgentsLoaded"
    />

    <template v-if="externalBotsEnabled && mode === MODES.EXTERNAL">
      <div
        v-if="chatbotCount > 0"
        data-testid="inbox-mode-conflict-chatbots"
        class="flex flex-wrap items-center gap-3 p-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
      >
        <span class="flex-1 min-w-48">
          {{ $t('CRM_AI_AGENTS.INBOX.MODE.CHATBOTS_IN_USE') }}
        </span>
        <NextButton
          type="button"
          size="sm"
          faded
          ruby
          data-testid="inbox-mode-unlink-chatbots"
          :label="$t('CRM_AI_AGENTS.INBOX.MODE.UNLINK_CHATBOTS')"
          :is-loading="isUnlinkingChatbots"
          @click="unlinkChatbots"
        />
      </div>
      <div
        v-else-if="linkedCount > 0"
        data-testid="inbox-mode-conflict-agents"
        class="flex flex-wrap items-center gap-3 p-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
      >
        <span class="flex-1 min-w-48">
          {{ $t('CRM_AI_AGENTS.INBOX.MODE.AGENTS_IN_USE') }}
        </span>
        <NextButton
          type="button"
          size="sm"
          faded
          ruby
          data-testid="inbox-mode-unlink-agents"
          :label="$t('CRM_AI_AGENTS.INBOX.MODE.UNLINK_AGENTS')"
          :is-loading="isUnlinking"
          @click="unlinkInternalAgents"
        />
      </div>
      <LoadingState
        v-else-if="uiFlags.isFetching || uiFlags.isFetchingAgentBot"
      />
      <form
        v-else
        data-testid="inbox-external-bot"
        @submit.prevent="updateActiveAgentBot"
      >
        <SettingsFieldSection
          :label="$t('CRM_AI_AGENTS.INBOX.EXTERNAL_TITLE')"
          :help-text="$t('CRM_AI_AGENTS.INBOX.EXTERNAL_DESC')"
          class="[&>div]:!items-start"
        >
          <SelectInput
            v-model="selectedAgentBotId"
            :placeholder="$t('AGENT_BOTS.BOT_CONFIGURATION.SELECT_PLACEHOLDER')"
            :options="
              agentBots.map(bot => ({ value: bot.id, label: bot.name }))
            "
          />
          <template #extra>
            <div class="grid grid-cols-1 lg:grid-cols-8 mt-3">
              <div class="col-span-1 lg:col-span-2 invisible" />
              <div class="col-span-1 lg:col-span-6 flex gap-2 mx-1">
                <NextButton
                  type="submit"
                  :label="$t('AGENT_BOTS.BOT_CONFIGURATION.SUBMIT')"
                  :is-loading="uiFlags.isSettingAgentBot"
                />
                <NextButton
                  type="button"
                  :disabled="!selectedAgentBotId"
                  :is-loading="uiFlags.isDisconnecting"
                  faded
                  ruby
                  @click="disconnectBot"
                >
                  {{ $t('AGENT_BOTS.BOT_CONFIGURATION.DISCONNECT') }}
                </NextButton>
              </div>
            </div>
          </template>
        </SettingsFieldSection>
      </form>
    </template>

    <ConfirmDialog
      ref="noneDialog"
      type="alert"
      overflow-y-auto
      :title="$t('CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.TITLE')"
      :confirm-button-label="
        $t('CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.CONFIRM')
      "
      :is-loading="isTurningOff"
      :disable-close="isTurningOff"
      @confirm="turnOffAutomation"
      @close="isConfirmingNone = false"
    >
      <div
        data-testid="inbox-mode-none-confirm"
        class="flex flex-col gap-3 text-sm text-n-slate-11"
      >
        <p class="mb-0">
          {{ $t('CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.DESC') }}
        </p>
        <ul class="flex flex-col gap-1 m-0 list-disc ps-5 text-n-slate-12">
          <li v-for="item in turnOffItems" :key="item" class="break-words">
            {{ item }}
          </li>
        </ul>
        <p class="mb-0">
          {{ $t('CRM_AI_AGENTS.INBOX.MODE.NONE_CONFIRM.KEEP') }}
        </p>
      </div>
    </ConfirmDialog>
  </div>
</template>
