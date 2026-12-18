import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { describe, expect, it, vi } from 'vitest';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { REPLY_EDITOR_MODES } from 'dashboard/components/widgets/WootWriter/constants';
import CopilotMenuBar from './CopilotMenuBar.vue';

vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: 1 } }),
}));

const mountMenu = enabledFeatures =>
  mount(CopilotMenuBar, {
    props: { hasContent: true, conversationId: 1 },
    global: {
      mocks: { $t: key => key },
      plugins: [
        createStore({
          getters: {
            getCurrentAccountId: () => 1,
            'accounts/getAccount': () => () => ({ id: 1 }),
            'accounts/isFeatureEnabledonAccount': () => (_, feature) =>
              enabledFeatures.includes(feature),
            'globalConfig/isOnChatwootCloud': () => false,
            'globalConfig/isMetaInboxCreationDisabled': () => false,
            'globalConfig/isMetaMessageSendingDisabled': () => false,
            'draftMessages/getReplyEditorMode': () => REPLY_EDITOR_MODES.REPLY,
          },
        }),
      ],
    },
  });

describe('CopilotMenuBar', () => {
  it('keeps the writing actions but not the Copilot when the feature is off', () => {
    const text = mountMenu([]).text();

    expect(text).toContain('SUMMARIZE');
    expect(text).toContain('SUGGESTION');
    expect(text).not.toContain('ASK_COPILOT');
  });

  it('offers the Copilot when the feature is on', () => {
    expect(mountMenu([FEATURE_FLAGS.CAPTAIN]).text()).toContain('ASK_COPILOT');
  });
});
