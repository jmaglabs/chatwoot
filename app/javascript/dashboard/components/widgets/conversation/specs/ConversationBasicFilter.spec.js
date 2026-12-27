import { nextTick, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { emitter } from 'shared/helpers/mitt';
import {
  CMD_SWITCH_SORT,
  CMD_SWITCH_STATUS,
} from 'dashboard/helper/commandbar/events';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useMapGetter, useStore } from 'dashboard/composables/store.js';
import SelectMenu from 'dashboard/components-next/selectmenu/SelectMenu.vue';
import ConversationBasicFilter from '../ConversationBasicFilter.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables/useUISettings');
vi.mock('dashboard/composables/store.js');

describe('ConversationBasicFilter', () => {
  const updateUISettings = vi.fn();
  let wrapper;

  // `status` is the one on the screen, `saved` is what the profile of the person has
  const mountFilter = ({ status, saved, settings, expanded = false }) => {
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
      props: { isOnExpandedLayout: expanded },
      global: {
        mocks: { $t: key => key },
        directives: { onClickaway: {} },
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

  it('leaves the saved status alone, whatever the account starts its lists with', () => {
    mountFilter({
      status: 'all',
      saved: { status: 'open', order_by: 'last_activity_at_desc' },
      settings: { new_conversations_pending: true },
    });

    emitter.emit(CMD_SWITCH_SORT, 'created_at_desc');

    expect(updateUISettings).toHaveBeenCalledWith({
      conversations_filter_by: { status: 'open', order_by: 'created_at_desc' },
    });
  });

  describe('the status menu under "Conversa nova nasce pendente"', () => {
    const statusMenuOf = async status => {
      mountFilter({
        status,
        saved: undefined,
        settings: { new_conversations_pending: true },
      });
      await wrapper.find('button').trigger('click');
      wrapper.vm.$forceUpdate();
      await nextTick();
      return wrapper.findAllComponents(SelectMenu)[0].props();
    };

    it('has the five statuses, without one that joins two', async () => {
      const { options, label } = await statusMenuOf('all');
      expect(options.map(({ value }) => value)).toEqual([
        'open',
        'resolved',
        'pending',
        'snoozed',
        'all',
      ]);
      expect(label).toBe('CHAT_LIST.CHAT_STATUS_FILTER_ITEMS.all.TEXT');
    });

    it('offers to choose in a list opened by a card, never an empty button', async () => {
      const { label } = await statusMenuOf('active');
      expect(label).toBe('CHAT_LIST.CHAT_SORT.CHOOSE_STATUS');
    });
  });

  it('opens and closes on its button, and closes on a click outside', async () => {
    mountFilter({ status: 'open', saved: undefined });
    document.body.appendChild(wrapper.element);
    const isOpen = () => wrapper.findAllComponents(SelectMenu).length > 0;
    // The click of a person: it goes through the window, where the menu listens
    // for clicks outside it.
    const clickOn = async element => {
      element.dispatchEvent(new MouseEvent('pointerdown', { bubbles: true }));
      element.dispatchEvent(
        new MouseEvent('click', { bubbles: true, composed: true, detail: 1 })
      );
      wrapper.vm.$forceUpdate();
      await nextTick();
      // The menu starts to listen a moment after it opens.
      await new Promise(resolve => {
        setTimeout(resolve);
      });
    };
    const button = wrapper.find('button').element;

    await clickOn(button);
    expect(isOpen()).toBe(true);
    await clickOn(button);
    expect(isOpen()).toBe(false);

    await clickOn(button);
    await clickOn(document.body);
    expect(isOpen()).toBe(false);
  });

  describe('the side its options open to', () => {
    const { innerWidth } = window;
    const sideAt = async (width, expanded) => {
      window.innerWidth = width;
      mountFilter({ status: 'open', saved: undefined, expanded });
      await wrapper.find('button').trigger('click');
      // The refs of VueUse come from another copy of Vue in the specs, so a change
      // in them does not draw the component again by itself.
      wrapper.vm.$forceUpdate();
      await nextTick();
      return wrapper
        .findAllComponents(SelectMenu)
        .map(menu => menu.props('subMenuPosition'));
    };

    afterEach(() => {
      window.innerWidth = innerWidth;
    });

    it('is below on a phone, where there is no room beside the menu', async () => {
      expect(await sideAt(320, false)).toEqual(['bottom', 'bottom']);
    });

    it.each([
      ['right', false],
      ['left', true],
    ])('is the %s on a computer', async (side, expanded) => {
      expect(await sideAt(1280, expanded)).toEqual([side, side]);
    });
  });
});
