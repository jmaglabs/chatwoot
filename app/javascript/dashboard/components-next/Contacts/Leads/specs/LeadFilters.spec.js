import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import LeadFilters from '../LeadFilters.vue';
import LeadNextStepInfo from '../LeadNextStepInfo.vue';
import { isSameLeadView, leadViewFilters, leadViewOf } from '../lead';

withFullI18n('pt_BR');

describe('LeadFilters', () => {
  const mountFilters = props => mount(LeadFilters, { props });

  it('changes the origin and the next step', async () => {
    const wrapper = mountFilters({ origin: '', nextStep: '' });
    const [origin, nextStep] = wrapper.findAll('select');
    expect(origin.findAll('option').map(option => option.text())).toEqual([
      'Todas as origens',
      'De regras',
      'Marcados à mão',
      'De fontes de leads',
      'De prospecção',
    ]);

    await origin.setValue('prospector');
    await nextStep.setValue('none');
    expect(wrapper.emitted('update:origin')).toEqual([['prospector']]);
    expect(wrapper.emitted('update:nextStep')).toEqual([['none']]);
  });

  it('offers the late leads only when there are some and no next step is chosen', async () => {
    const wrapper = mountFilters({ overdue: 2, nextStep: '' });
    const chip = wrapper.get('[data-testid="lead-filter-overdue"]');
    expect(chip.text()).toBe('2 leads com próximo passo atrasado');

    await chip.trigger('click');
    expect(wrapper.emitted('update:nextStep')).toEqual([['overdue']]);

    await wrapper.setProps({ nextStep: 'scheduled' });
    expect(wrapper.find('[data-testid="lead-filter-overdue"]').exists()).toBe(
      false
    );
    await wrapper.setProps({ nextStep: '', overdue: 0 });
    expect(wrapper.find('[data-testid="lead-filter-overdue"]').exists()).toBe(
      false
    );
  });
});

describe('LeadNextStepInfo', () => {
  it('shows a late next step in red', () => {
    const wrapper = mount(LeadNextStepInfo, {
      props: {
        leadMark: {
          nextStep: 'Ligar de volta',
          nextStepAt: '2026-12-10T15:00:00Z',
          nextStepOverdue: true,
        },
      },
    });
    expect(wrapper.text()).toContain('Ligar de volta');
    const when = wrapper.get('[data-testid="lead-next-step-at"]');
    expect(when.text()).toMatch(/^Atrasado desde /);
    expect(when.classes()).toContain('text-n-ruby-11');
  });

  it('shows only the step when it has no date', () => {
    const wrapper = mount(LeadNextStepInfo, {
      props: { leadMark: { nextStep: 'Mandar proposta', nextStepAt: null } },
    });
    expect(wrapper.text()).toBe('Mandar proposta');
    expect(wrapper.find('[data-testid="lead-next-step-at"]').exists()).toBe(
      false
    );
  });
});

describe('saved view filters', () => {
  it('keeps only what is chosen, without the open tab', () => {
    expect(
      leadViewFilters({ situation: 'open', origin: 'rule', next_step: '' })
    ).toEqual({ lead_origin: 'rule' });
    expect(
      leadViewFilters({ situation: 'hot', origin: '', next_step: 'overdue' })
    ).toEqual({ tab: 'hot', lead_next_step: 'overdue' });
  });

  it('turns a saved view back into the list', () => {
    expect(leadViewOf({ tab: 'cold', lead_origin: 'prospector' })).toEqual({
      situation: 'cold',
      origin: 'prospector',
      next_step: '',
    });
    expect(
      isSameLeadView({ tab: 'hot' }, { tab: 'hot', lead_origin: '' })
    ).toBe(true);
    expect(isSameLeadView({ tab: 'hot' }, {})).toBe(false);
  });
});
