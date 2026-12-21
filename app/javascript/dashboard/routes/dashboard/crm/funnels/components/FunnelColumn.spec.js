import { mount } from '@vue/test-utils';
import FunnelColumn from './FunnelColumn.vue';

const DraggableStub = { props: ['disabled'], template: '<div />' };

const mountColumn = (stage = {}, props = {}) =>
  mount(FunnelColumn, {
    props: {
      stage: {
        id: 31,
        name: 'Proposta',
        color: '#3B82F6',
        kind: 'open',
        ...stage,
      },
      column: { tasks: [], total: 0, page: 1 },
      ...props,
    },
    global: { stubs: { Draggable: DraggableStub } },
  });

describe('FunnelColumn', () => {
  it('shows the stage meaning as a neutral chip', () => {
    const chip = mountColumn({
      meaning: 'proposal',
      ai_description: 'Proposta enviada, esperando resposta',
    }).find('[data-test="stage-meaning"]');

    expect(chip.text()).toBe('CRM_FUNNELS.MEANINGS.PROPOSAL');
    expect(chip.attributes('title')).toBe(
      'Proposta enviada, esperando resposta'
    );
    expect(chip.classes()).toContain('text-n-slate-11');
    expect(chip.classes().join(' ')).not.toMatch(/ruby|red|amber/);
  });

  it('shows no chip without a meaning', () => {
    expect(
      mountColumn({ meaning: null })
        .find('[data-test="stage-meaning"]')
        .exists()
    ).toBe(false);
  });

  it('adds and drags cards only for who can change them', () => {
    const column = mountColumn();
    const readOnly = mountColumn({}, { canEdit: false });

    expect(column.find('.i-lucide-plus').exists()).toBe(true);
    expect(column.findComponent(DraggableStub).props('disabled')).toBe(false);
    expect(readOnly.find('.i-lucide-plus').exists()).toBe(false);
    expect(readOnly.findComponent(DraggableStub).props('disabled')).toBe(true);
  });
});
