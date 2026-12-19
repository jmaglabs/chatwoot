import { getters } from '../../labels';
import labels from './fixtures';
describe('#getters', () => {
  it('getLabels', () => {
    const state = { records: labels };
    expect(getters.getLabels(state)).toEqual(labels);
  });

  it('getLabelsOnSidebar', () => {
    const state = { records: labels };
    expect(getters.getLabelsOnSidebar(state)).toEqual([labels[0]]);
  });

  describe('by use', () => {
    const records = [
      { id: 1, title: 'old', show_on_sidebar: true },
      { id: 2, title: 'both', applies_to: 'both', show_on_sidebar: true },
      {
        id: 3,
        title: 'chat',
        applies_to: 'conversation',
        show_on_sidebar: true,
      },
      { id: 4, title: 'person', applies_to: 'contact', show_on_sidebar: true },
    ];
    const ids = list => list.map(label => label.id);

    it('getConversationLabels leaves out the labels only for contacts', () => {
      expect(ids(getters.getConversationLabels({ records }))).toEqual([
        1, 2, 3,
      ]);
    });

    it('getContactLabels leaves out the labels only for conversations', () => {
      expect(ids(getters.getContactLabels({ records }))).toEqual([1, 2, 4]);
    });

    it('splits the sidebar labels between conversations and contacts', () => {
      const onSidebar = getters.getLabelsOnSidebar({ records });
      expect(ids(onSidebar)).toEqual([2, 3, 1, 4]);
      const sidebarGetters = { getLabelsOnSidebar: onSidebar };
      expect(
        ids(getters.getConversationLabelsOnSidebar({ records }, sidebarGetters))
      ).toEqual([2, 3, 1]);
      expect(
        ids(getters.getContactLabelsOnSidebar({ records }, sidebarGetters))
      ).toEqual([2, 1, 4]);
    });
  });

  it('getUIFlags', () => {
    const state = {
      uiFlags: {
        isFetching: true,
        isCreating: false,
        isUpdating: false,
        isDeleting: false,
      },
    };
    expect(getters.getUIFlags(state)).toEqual({
      isFetching: true,
      isCreating: false,
      isUpdating: false,
      isDeleting: false,
    });
  });
});
