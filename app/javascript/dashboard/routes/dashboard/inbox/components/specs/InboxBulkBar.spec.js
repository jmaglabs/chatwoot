import { mount } from '@vue/test-utils';
import InboxBulkBar from '../InboxBulkBar.vue';

const mountBar = (props = {}) =>
  mount(InboxBulkBar, {
    props: { selectedCount: 0, visibleCount: 5, ...props },
    global: {
      directives: { tooltip: {} },
      stubs: {
        Checkbox: {
          props: ['modelValue', 'indeterminate'],
          emits: ['change'],
          template:
            '<input type="checkbox" :checked="modelValue" :data-indeterminate="indeterminate" @change="$emit(\'change\')" />',
        },
        NextButton: {
          props: ['disabled'],
          emits: ['click'],
          template:
            '<button :disabled="disabled" @click="$emit(\'click\')"><slot /></button>',
        },
      },
    },
  });

const bulk = (wrapper, name) => wrapper.get(`[data-bulk="${name}"]`);

describe('InboxBulkBar', () => {
  it('offers to select all and disables actions without a selection', () => {
    const wrapper = mountBar();

    expect(wrapper.text()).toContain('INBOX.BULK.SELECT_ALL');
    ['read', 'unread', 'delete'].forEach(name => {
      expect(bulk(wrapper, name).attributes('disabled')).toBeDefined();
    });
    expect(bulk(wrapper, 'cancel').attributes('disabled')).toBeUndefined();
  });

  it('emits the chosen action for the selection', async () => {
    const wrapper = mountBar({ selectedCount: 2 });

    expect(wrapper.text()).toContain('INBOX.BULK.SELECTED');
    await bulk(wrapper, 'read').trigger('click');
    await bulk(wrapper, 'delete').trigger('click');
    await bulk(wrapper, 'cancel').trigger('click');

    expect(wrapper.emitted('action')).toEqual([['read'], ['delete']]);
    expect(wrapper.emitted('clear')).toHaveLength(1);
  });

  it('selects all, or clears when everything is already selected', async () => {
    const partial = mountBar({ selectedCount: 2 });
    expect(bulk(partial, 'select-all').attributes('data-indeterminate')).toBe(
      'true'
    );
    await bulk(partial, 'select-all').trigger('change');
    expect(partial.emitted('selectAll')).toHaveLength(1);

    const full = mountBar({ selectedCount: 5 });
    await bulk(full, 'select-all').trigger('change');
    expect(full.emitted('clear')).toHaveLength(1);
  });

  it('counts the 100 limit as everything selected', () => {
    const wrapper = mountBar({ selectedCount: 100, visibleCount: 250 });

    expect(bulk(wrapper, 'select-all').element.checked).toBe(true);
  });

  it('blocks the actions while the update runs', () => {
    const wrapper = mountBar({ selectedCount: 2, isUpdating: true });

    expect(bulk(wrapper, 'read').attributes('disabled')).toBeDefined();
  });
});
