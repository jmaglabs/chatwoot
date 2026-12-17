<script>
import { mapGetters } from 'vuex';
import { useAlert } from 'dashboard/composables';
import SettingsFieldSection from 'dashboard/components-next/Settings/SettingsFieldSection.vue';
import LoadingState from 'dashboard/components/widgets/LoadingState.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import SelectInput from 'dashboard/components-next/select/Select.vue';
import InboxAiAgents from 'dashboard/routes/dashboard/crm/aiAgents/components/InboxAiAgents.vue';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { isAccountModuleOff } from 'dashboard/helper/accountModules';

const MODES = {
  INTERNAL: 'crm_ai_agents',
  EXTERNAL: 'external_bot',
};

// Inbox automation tab. Each inbox uses ONE mode: internal AI agents (several,
// one of them triage) or one external bot (webhook, API or MCP: Claude, Codex
// and others). The backend refuses both at once; here the other mode must be
// removed before the chosen one can be set.
export default {
  components: {
    InboxAiAgents,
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
      isUnlinking: false,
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
    externalBotsEnabled() {
      return this.isFeatureEnabledonAccount(
        this.accountId,
        FEATURE_FLAGS.AGENT_BOTS
      );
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
      if (this.linkedCount > 0) return MODES.INTERNAL;
      return null;
    },
    mode() {
      if (!this.externalBotsEnabled) return MODES.INTERNAL;
      if (!this.aiAgentsEnabled) return MODES.EXTERNAL;
      return this.selectedMode || this.currentMode || MODES.INTERNAL;
    },
  },
  watch: {
    activeAgentBot() {
      this.selectedAgentBotId = this.activeAgentBot?.id || null;
    },
  },
  mounted() {
    this.$store.dispatch('integrations/get');
    if (this.externalBotsEnabled) this.fetchBotData();
  },

  methods: {
    fetchBotData() {
      this.$store.dispatch('agentBots/get');
      this.$store.dispatch('agentBots/fetchAgentBotInbox', this.currentInboxId);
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
      this.isUnlinking = true;
      try {
        const done = await this.$refs.internalAgents.unlinkAll();
        if (done) useAlert(this.$t('CRM_AI_AGENTS.INBOX.UNLINKED'));
      } finally {
        this.isUnlinking = false;
      }
    },
    modeLabel(option) {
      return option === MODES.EXTERNAL
        ? this.$t('CRM_AI_AGENTS.INBOX.MODE.EXTERNAL_BOT')
        : this.$t('CRM_AI_AGENTS.INBOX.MODE.CRM_AI_AGENTS');
    },
    modeHelp(option) {
      return option === MODES.EXTERNAL
        ? this.$t('CRM_AI_AGENTS.INBOX.MODE.EXTERNAL_BOT_HELP')
        : this.$t('CRM_AI_AGENTS.INBOX.MODE.CRM_AI_AGENTS_HELP');
    },
  },
};
</script>

<template>
  <div class="flex flex-col gap-8 mx-6 max-w-4xl">
    <fieldset
      v-if="externalBotsEnabled && aiAgentsEnabled"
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
        v-for="option in [MODES.INTERNAL, MODES.EXTERNAL]"
        :key="option"
        :data-testid="`inbox-mode-${option}`"
        class="flex items-start gap-2 p-3 text-sm border cursor-pointer rounded-xl border-n-weak"
      >
        <input
          :checked="mode === option"
          type="radio"
          name="inbox-automation-mode"
          :value="option"
          class="mt-1"
          @change="selectedMode = option"
        />
        <span class="flex flex-col">
          <span class="text-n-slate-12">
            {{ modeLabel(option) }}
            <span
              v-if="currentMode === option"
              class="px-2 py-0.5 ms-1 text-xs rounded-full bg-n-teal-3 text-n-teal-11"
            >
              {{ $t('CRM_AI_AGENTS.INBOX.MODE.ACTIVE') }}
            </span>
          </span>
          <span class="text-xs text-n-slate-11">{{ modeHelp(option) }}</span>
        </span>
      </label>
    </fieldset>

    <div
      v-if="aiAgentsEnabled"
      v-show="mode === MODES.INTERNAL"
      class="flex flex-col gap-3"
    >
      <div
        v-if="botConnected"
        data-testid="inbox-mode-conflict-bot"
        class="flex flex-wrap items-center gap-3 p-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
      >
        <span class="flex-1 min-w-0">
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
      <InboxAiAgents
        ref="internalAgents"
        :inbox-id="currentInboxId"
        :locked="externalInUse"
        @linked-count="count => (linkedCount = count)"
      />
    </div>

    <template v-if="externalBotsEnabled && mode === MODES.EXTERNAL">
      <div
        v-if="linkedCount > 0"
        data-testid="inbox-mode-conflict-agents"
        class="flex flex-wrap items-center gap-3 p-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
      >
        <span class="flex-1 min-w-0">
          {{
            $t('CRM_AI_AGENTS.INBOX.MODE.AGENTS_IN_USE', {
              count: linkedCount,
            })
          }}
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
  </div>
</template>
