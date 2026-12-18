import { nextTick, ref } from 'vue';
import { useBulkSelection } from './useBulkSelection';

const setup = () => {
  const pageIds = ref([1, 2, 3]);
  const total = ref(7);
  const scope = ref('all');
  return {
    pageIds,
    total,
    scope,
    ...useBulkSelection({ pageIds, total, scope }),
  };
};

describe('useBulkSelection', () => {
  it('keeps the marked rows from page to page', () => {
    const list = setup();
    list.togglePage(true);
    list.pageIds.value = [4, 5, 6];

    expect(list.count.value).toBe(3);
    expect(list.isPageSelected.value).toBe(false);

    list.toggleRow(5, true);
    expect([...list.markedIds.value]).toEqual([1, 2, 3, 5]);
    expect(list.isPagePartlySelected.value).toBe(true);
  });

  it('drops the marks when the filter or the search changes', async () => {
    const list = setup();
    list.toggleRow(1, true);
    list.scope.value = 'inactive';
    await nextTick();

    expect(list.hasSelection.value).toBe(false);
  });

  it('offers everything only when the page is marked and there is more', () => {
    const list = setup();
    expect(list.canSelectEverything.value).toBe(false);
    list.togglePage(true);
    expect(list.canSelectEverything.value).toBe(true);
    list.total.value = 3;
    expect(list.canSelectEverything.value).toBe(false);
  });

  it('counts the whole filter and goes back to the page when one row is unmarked', () => {
    const list = setup();
    list.togglePage(true);
    list.selectEverything();
    expect(list.count.value).toBe(7);
    expect(list.isSelected(99)).toBe(true);

    list.toggleRow(2, false);
    expect(list.isEverything.value).toBe(false);
    expect([...list.markedIds.value]).toEqual([1, 3]);
  });

  it('unmarks everything from the checkbox of the header', () => {
    const list = setup();
    list.togglePage(true);
    list.selectEverything();
    list.togglePage(false);
    expect(list.count.value).toBe(0);
  });
});
