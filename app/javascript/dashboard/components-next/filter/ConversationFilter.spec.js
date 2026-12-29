import { mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { h } from 'vue';
import { useDropdownTeleport } from 'dashboard/components-next/dropdown-menu/base/provider';
import ConversationFilter from './ConversationFilter.vue';
import ContactsFilter from './ContactsFilter.vue';

vi.mock('./provider.js', () => ({
  useConversationFilterContext: () => ({ filterTypes: { value: [] } }),
}));
vi.mock('./contactProvider.js', () => ({
  useContactFilterContext: () => ({ filterTypes: { value: [] } }),
}));

const row = {
  setup: () => {
    const inBody = useDropdownTeleport();
    return () => h('li', { 'data-in-body': String(inBody) });
  },
};

const nextTask = () =>
  new Promise(resolve => {
    setTimeout(resolve, 5);
  });

const press = selector =>
  document
    .querySelector(selector)
    .dispatchEvent(new MouseEvent('click', { bubbles: true, composed: true }));

describe.each([
  ['ConversationFilter', ConversationFilter],
  ['ContactsFilter', ContactsFilter],
])('%s', (_, component) => {
  it('opens the menus of its rows on the body, and does not close when one is used', async () => {
    document.body.innerHTML =
      '<div data-dropdown-menu><button id="option" /></div><p id="outside" />';
    const wrapper = mount(component, {
      props: {
        modelValue: [
          {
            attributeKey: 'status',
            filterOperator: 'equal_to',
            values: '',
            queryOperator: 'and',
          },
        ],
      },
      global: {
        plugins: [createStore({ getters: {} })],
        stubs: { ConditionRow: row },
      },
      attachTo: document.body,
    });
    await nextTask();

    expect(wrapper.find('li').attributes('data-in-body')).toBe('true');
    press('#option');
    expect(wrapper.emitted('close')).toBeUndefined();
    await nextTask();
    press('#outside');
    expect(wrapper.emitted('close')).toHaveLength(1);
    wrapper.unmount();
  });
});
