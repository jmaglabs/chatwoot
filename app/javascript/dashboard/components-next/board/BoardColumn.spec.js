import { mount } from '@vue/test-utils';
import BoardColumn from './BoardColumn.vue';

describe('BoardColumn', () => {
  it('lets each card of the slot be dragged', () => {
    const wrapper = mount(BoardColumn, {
      props: {
        title: 'Novo',
        items: [{ id: 1 }, { id: 2 }],
        total: 2,
        emptyText: 'Vazio',
        loadMoreLabel: 'Ver mais',
        group: 'leads',
      },
      slots: { item: '<article>{{ params.element.id }}</article>' },
    });

    const cards = wrapper.findAll('[data-draggable] article');
    expect(cards.map(card => card.text())).toEqual(['1', '2']);
  });
});
