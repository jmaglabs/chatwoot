import { ref } from 'vue';
import { mount } from '@vue/test-utils';
import { emitter } from 'shared/helpers/mitt';
import {
  CMD_SWITCH_SORT,
  CMD_SWITCH_STATUS,
} from 'dashboard/helper/commandbar/events';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useMapGetter, useStore } from 'dashboard/composables/store.js';
import ConversationBasicFilter from '../ConversationBasicFilter.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables/useUISettings');
vi.mock('dashboard/composables/store.js');

describe('ConversationBasicFilter', () => {
  const updateUISettings = vi.fn();
  let wrapper;

  // `status` is the one on the screen, `saved` is what the profile of the person has
  const mountFilter = ({ status, saved, settings }) => {
    const getters = {
      getChatStatusFilter: status,
      getChatSortFilter: 'last_activity_at_desc',
      getConversationSortOptions: ['last_activity_at_desc', 'created_at_desc'],
      getCurrentAccountId: 1,
      'accounts/getAccount': () => ({ id: 1, settings }),
    };
    useMapGetter.mockImplementation(name => ref(getters[name]));
    useStore.mockReturnValue({ dispatch: vi.fn() });
    useUISettings.mockReturnValue({
      uiSettings: ref({ conversations_filter_by: saved }),
      updateUISettings,
    });
    wrapper = mount(ConversationBasicFilter, {
      props: { isOnExpandedLayout: false },
      global: {
        mocks: { $t: key => key },
      },
    });
  };

  afterEach(() => {
    wrapper.unmount();
    vi.clearAllMocks();
  });

  it('keeps the saved status when only the order changes in a list with its own status', () => {
    mountFilter({
      status: 'open',
      saved: { status: 'all', order_by: 'last_activity_at_desc' },
    });

    emitter.emit(CMD_SWITCH_SORT, 'created_at_desc');

    expect(updateUISettings).toHaveBeenCalledWith({
      conversations_filter_by: { status: 'all', order_by: 'created_at_desc' },
    });
  });

  it('saves the open status with the order when the person never chose one', () => {
    mountFilter({ status: 'open', saved: undefined });

    emitter.emit(CMD_SWITCH_SORT, 'created_at_desc');

    expect(updateUISettings).toHaveBeenCalledWith({
      conversations_filter_by: { status: 'open', order_by: 'created_at_desc' },
    });
  });

  it('saves the status the person chooses and keeps the order', () => {
    mountFilter({
      status: 'open',
      saved: { status: 'all', order_by: 'last_activity_at_desc' },
    });

    emitter.emit(CMD_SWITCH_STATUS, 'resolved');

    expect(updateUISettings).toHaveBeenCalledWith({
      conversations_filter_by: {
        status: 'resolved',
        order_by: 'last_activity_at_desc',
      },
    });
  });

  it('keeps the new conversations in sight under "Conversa nova nasce pendente"', () => {
    mountFilter({
      status: 'active',
      saved: { status: 'open', order_by: 'last_activity_at_desc' },
      settings: { new_conversations_pending: true },
    });

    emitter.emit(CMD_SWITCH_SORT, 'created_at_desc');

    expect(updateUISettings).toHaveBeenCalledWith({
      conversations_filter_by: {
        status: 'active',
        order_by: 'created_at_desc',
      },
    });
  });
});
