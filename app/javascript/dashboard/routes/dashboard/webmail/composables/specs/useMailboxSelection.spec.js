import { nextTick, ref } from 'vue';
import { useMailboxSelection } from '../useMailboxSelection';

describe('useMailboxSelection', () => {
  const setup = (ids = [1, 2, 3]) => {
    const items = ref(ids.map(id => ({ id })));
    return { items, selection: useMailboxSelection(items) };
  };

  it('toggles single threads', () => {
    const { selection } = setup();
    selection.toggle(2);
    expect(selection.isSelected(2)).toBe(true);
    expect(selection.selectedCount.value).toBe(1);
    expect(selection.someSelected.value).toBe(true);
    expect(selection.allSelected.value).toBe(false);

    selection.toggle(2);
    expect(selection.isSelected(2)).toBe(false);
    expect(selection.someSelected.value).toBe(false);
  });

  it('selects and clears every visible thread', () => {
    const { selection } = setup();
    selection.toggleAll();
    expect(selection.selectedIds.value).toEqual([1, 2, 3]);
    expect(selection.allSelected.value).toBe(true);
    expect(selection.someSelected.value).toBe(false);

    selection.toggleAll();
    expect(selection.selectedIds.value).toEqual([]);
  });

  it('is never "all selected" on an empty page', () => {
    const { selection } = setup([]);
    expect(selection.allSelected.value).toBe(false);
    selection.toggleAll();
    expect(selection.selectedIds.value).toEqual([]);
  });

  it('drops threads that leave the page', async () => {
    const { items, selection } = setup();
    selection.toggle(1);
    selection.toggle(3);
    items.value = [{ id: 3 }, { id: 4 }];
    await nextTick();
    expect(selection.selectedIds.value).toEqual([3]);

    selection.clear();
    expect(selection.selectedCount.value).toBe(0);
  });
});
