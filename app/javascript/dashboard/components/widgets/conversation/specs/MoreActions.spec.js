import { ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { useAlert } from 'dashboard/composables';
import { createStore } from 'vuex';
import { takeAnalysisRequest } from 'dashboard/routes/dashboard/crm/attendance/analysisRequest';
import { requestedWindow } from 'dashboard/composables/useAttendanceWindows';
import MoreActions from '../MoreActions.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: key => key,
  }),
}));

// vitest loads @vueuse/core with its own copy of Vue, so its refs would not re-render the menu.
vi.mock('@vueuse/core', () => ({
  useToggle: () => {
    const value = ref(false);
    const toggle = next => {
      value.value = typeof next === 'boolean' ? next : !value.value;
    };
    return [value, toggle];
  },
}));

const canExport = vi.hoisted(() => ({ value: true }));
const denied = vi.hoisted(() => new Set());
afterEach(() => denied.clear());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({
    can: permission =>
      !denied.has(permission) &&
      (permission !== 'conversation_export' || canExport.value),
  }),
}));

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

const DropdownMenuStub = {
  props: { menuItems: { type: Array, default: () => [] } },
  emits: ['action'],
  template: `
    <div>
      <button
        v-for="item in menuItems"
        :key="item.action"
        :data-action="item.action"
        @click="$emit('action', item)"
      >
        {{ item.label }}
        <slot name="trailing-icon" :item="item" />
      </button>
    </div>
  `,
};

const exportDialogOpen = vi.fn();
const exportsHistoryOpen = vi.fn();
const ExportConversationDialogStub = {
  template: '<div />',
  methods: { open: exportDialogOpen },
};
const ConversationExportsDialogStub = {
  template: '<div />',
  methods: { open: exportsHistoryOpen },
};

const mountMoreActions = ({
  autoTranslate,
  setAutoTranslate = vi.fn(),
  updateUISettings = vi.fn(),
  props = {},
  role = 'agent',
  resolveAction = true,
  status = 'open',
  assignee = null,
  muteConversation = vi.fn(),
}) => {
  const store = createStore({
    getters: {
      getUISettings: () => ({ is_contact_sidebar_open: false }),
      getCurrentAccountId: () => 1,
      getCurrentRole: () => role,
      getCurrentUser: () => ({ id: 7 }),
      'accounts/getAccount': () => () => ({ settings: {} }),
      'accounts/isFeatureEnabledonAccount': () => () => false,
      getSelectedChat: () => ({
        id: 1,
        status,
        muted: false,
        meta: { assignee, assignee_type: assignee ? 'User' : null },
      }),
      getAutoTranslate: () => ({
        enabled: true,
        language: 'Turkish',
        disabledInConversation: false,
        ...autoTranslate,
      }),
    },
    actions: {
      setConversationAutoTranslate: setAutoTranslate,
      updateUISettings,
      muteConversation,
    },
  });

  return mount(MoreActions, {
    props,
    global: {
      plugins: [store],
      mocks: { $t: key => key },
      directives: { onClickaway: {}, tooltip: {} },
      stubs: {
        ResolveAction: resolveAction,
        EmailTranscriptModal: true,
        ButtonV4: { template: '<button data-more />' },
        DropdownMenu: DropdownMenuStub,
        ExportConversationDialog: ExportConversationDialogStub,
        ConversationExportsDialog: ConversationExportsDialogStub,
      },
    },
  });
};

const openMenu = async wrapper => {
  await wrapper.find('[data-more]').trigger('click');
};

describe('MoreActions auto-translate switch', () => {
  beforeEach(() => {
    useAlert.mockClear();
  });

  it('offers to turn it off and names the language replies are sent in', async () => {
    const wrapper = mountMoreActions({});
    await openMenu(wrapper);

    const item = wrapper.find('[data-action="auto_translate"]');
    expect(item.text()).toBe(
      'CONVERSATION.HEADER.AUTO_TRANSLATE.TURN_OFF Turkish'
    );
  });

  it('turns it off for the conversation', async () => {
    const setAutoTranslate = vi.fn();
    const wrapper = mountMoreActions({ setAutoTranslate });
    await openMenu(wrapper);

    await wrapper.find('[data-action="auto_translate"]').trigger('click');
    await flushPromises();

    expect(setAutoTranslate).toHaveBeenCalledWith(expect.anything(), {
      conversationId: 1,
      disabled: true,
    });
    expect(useAlert).toHaveBeenCalledWith(
      'CONVERSATION.HEADER.AUTO_TRANSLATE.TURNED_OFF'
    );
  });

  it('turns it back on once it is off', async () => {
    const setAutoTranslate = vi.fn();
    const wrapper = mountMoreActions({
      autoTranslate: { disabledInConversation: true },
      setAutoTranslate,
    });
    await openMenu(wrapper);

    const item = wrapper.find('[data-action="auto_translate"]');
    expect(item.text()).toBe('CONVERSATION.HEADER.AUTO_TRANSLATE.TURN_ON');

    await item.trigger('click');
    await flushPromises();

    expect(setAutoTranslate).toHaveBeenCalledWith(expect.anything(), {
      conversationId: 1,
      disabled: false,
    });
    expect(useAlert).toHaveBeenCalledWith(
      'CONVERSATION.HEADER.AUTO_TRANSLATE.TURNED_ON'
    );
  });

  it('tells the agent when the change could not be saved', async () => {
    const wrapper = mountMoreActions({
      setAutoTranslate: vi.fn().mockRejectedValue(new Error('Failed')),
    });
    await openMenu(wrapper);

    await wrapper.find('[data-action="auto_translate"]').trigger('click');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      'CONVERSATION.HEADER.AUTO_TRANSLATE.UPDATE_FAILED'
    );
  });

  it('hides the switch while auto-translate is off for the account', async () => {
    const wrapper = mountMoreActions({ autoTranslate: { enabled: false } });
    await openMenu(wrapper);

    expect(wrapper.find('[data-action="auto_translate"]').exists()).toBe(false);
  });
});

describe('MoreActions conversation PDF export', () => {
  beforeEach(() => {
    exportDialogOpen.mockClear();
    exportsHistoryOpen.mockClear();
  });

  it('offers to export the conversation and to see past exports', async () => {
    const wrapper = mountMoreActions({ autoTranslate: { enabled: false } });
    await openMenu(wrapper);

    expect(wrapper.find('[data-action="export_pdf"]').text()).toBe(
      'CONVERSATION_EXPORTS.MENU.EXPORT_PDF'
    );
    expect(wrapper.find('[data-action="view_exports"]').text()).toBe(
      'CONVERSATION_EXPORTS.MENU.VIEW_EXPORTS'
    );
  });

  it('opens the export dialog', async () => {
    const wrapper = mountMoreActions({ autoTranslate: { enabled: false } });
    await openMenu(wrapper);
    await wrapper.find('[data-action="export_pdf"]').trigger('click');

    expect(exportDialogOpen).toHaveBeenCalled();
    expect(exportsHistoryOpen).not.toHaveBeenCalled();
  });

  it('opens the exports history', async () => {
    const wrapper = mountMoreActions({ autoTranslate: { enabled: false } });
    await openMenu(wrapper);
    await wrapper.find('[data-action="view_exports"]').trigger('click');

    expect(exportsHistoryOpen).toHaveBeenCalled();
  });
});

describe('MoreActions on a phone', () => {
  it('puts the contact panel in the menu and opens it', async () => {
    const updateUISettings = vi.fn();
    const wrapper = mountMoreActions({
      updateUISettings,
      props: { compact: true },
    });
    await openMenu(wrapper);

    const item = wrapper.find('[data-action="contact_panel"]');
    expect(item.text()).toBe('CONVERSATION.SIDEBAR.CONTACT');
    await item.trigger('click');
    await flushPromises();

    expect(updateUISettings).toHaveBeenCalledWith(
      expect.anything(),
      expect.objectContaining({
        uiSettings: expect.objectContaining({
          is_contact_sidebar_open: true,
          is_copilot_panel_open: false,
        }),
      })
    );
  });

  it('keeps the desktop menu without the panel items', async () => {
    const wrapper = mountMoreActions({});
    await openMenu(wrapper);

    expect(wrapper.find('[data-action="contact_panel"]').exists()).toBe(false);
  });
});

describe('MoreActions and "Marcar como pendente" on a phone', () => {
  const actionsWith = async canMarkPending => {
    const wrapper = mountMoreActions({
      props: { compact: true },
      resolveAction: {
        data: () => ({ showAdditionalActions: true, canMarkPending }),
        template: '<div />',
      },
    });
    await openMenu(wrapper);
    return wrapper
      .findAll('[data-action]')
      .map(item => item.attributes('data-action'));
  };

  it('offers it only while the conversation can go back to pending', async () => {
    expect(await actionsWith(true)).toContain('mark_pending');

    const actions = await actionsWith(false);
    expect(actions).toContain('snooze');
    expect(actions).not.toContain('mark_pending');
  });
});

describe('MoreActions with a limited role', () => {
  it('hides mute and the transcript', async () => {
    denied.add('conversation_update').add('conversation_export');
    const wrapper = mountMoreActions({});
    await openMenu(wrapper);

    expect(wrapper.find('[data-action="mute"]').exists()).toBe(false);
    expect(wrapper.find('[data-action="send_transcript"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-action="auto_translate"]').exists()).toBe(true);
  });
});

describe('MoreActions blocking the contact', () => {
  beforeEach(() => {
    requestedWindow.value = null;
  });

  const mute = async assignee => {
    const muteConversation = vi.fn();
    const wrapper = mountMoreActions({ assignee, muteConversation });
    await openMenu(wrapper);
    await wrapper.find('[data-action="mute"]').trigger('click');
    await flushPromises();
    return muteConversation;
  };

  it('blocks it for who attends the conversation', async () => {
    expect(await mute({ id: 7 })).toHaveBeenCalled();
    expect(requestedWindow.value).toBeNull();
  });

  it('only explains in a conversation of a colleague', async () => {
    expect(await mute({ id: 2, name: 'Ana' })).not.toHaveBeenCalled();
    expect(requestedWindow.value.kind).toBe('confirm');
  });
});

describe('MoreActions "Analisar com IA"', () => {
  it('is only for administrators', async () => {
    const wrapper = mountMoreActions({ autoTranslate: { enabled: false } });
    await openMenu(wrapper);

    expect(wrapper.find('[data-action="ai_analysis"]').exists()).toBe(false);
  });

  it.each(['open', 'pending'])(
    'is not there while the attendance goes on (%s)',
    async status => {
      const wrapper = mountMoreActions({
        autoTranslate: { enabled: false },
        role: 'administrator',
        status,
      });
      await openMenu(wrapper);

      expect(wrapper.find('[data-action="ai_analysis"]').exists()).toBe(false);
    }
  );

  it('opens "Avaliações" in the contact panel and asks for the analysis there', async () => {
    const updateUISettings = vi.fn();
    const wrapper = mountMoreActions({
      autoTranslate: { enabled: false },
      role: 'administrator',
      status: 'resolved',
      updateUISettings,
    });
    await openMenu(wrapper);

    const item = wrapper.find('[data-action="ai_analysis"]');
    expect(item.text()).toBe('CRM_PENDING_ANALYSIS.ANALYZE');
    await item.trigger('click');

    expect(updateUISettings.mock.calls[0][1].uiSettings).toMatchObject({
      is_contact_sidebar_open: true,
      is_conversation_ratings_open: true,
    });
    expect(takeAnalysisRequest(1)).toBe(true);
  });
});
