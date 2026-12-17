import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import DatePickerButton from '../DatePickerButton.vue';

withFullI18n('pt_BR');

const mountButton = props =>
  mount(DatePickerButton, {
    props: { selectedRange: 'last7days', ...props },
    global: { directives: { tooltip: {} } },
  });

describe('DatePickerButton', () => {
  it('shows the period in the interface language', () => {
    const wrapper = mountButton({
      selectedStartDate: new Date(2026, 11, 10),
      selectedEndDate: new Date(2026, 11, 17),
    });

    expect(wrapper.text()).toContain('Últimos 7 dias');
    // Intl puts thin spaces around the dash.
    expect(wrapper.text()).toMatch(/10\s–\s17 de dez\. de 2026/);
    expect(wrapper.text()).not.toMatch(/Dec/);
  });

  it('asks for a period when the dates are missing', () => {
    const wrapper = mountButton({
      selectedStartDate: new Date('invalid'),
      selectedEndDate: new Date('invalid'),
    });

    expect(wrapper.text()).toContain('Intervalo de data');
  });

  // A 320 px phone has no room for "Últimos 30 dias" plus a cross-month range.
  it('lets the period wrap instead of widening the page', () => {
    const wrapper = mountButton({
      selectedRange: 'last30days',
      selectedStartDate: new Date(2026, 10, 18),
      selectedEndDate: new Date(2026, 11, 17),
    });
    const button = wrapper.find('button');

    expect(button.classes()).toEqual(
      expect.arrayContaining(['min-w-0', 'max-w-full'])
    );
    expect(button.classes()).not.toContain('flex-shrink-0');
    expect(button.classes()).not.toContain('h-8');
    expect(button.find('.flex-wrap').exists()).toBe(true);
  });
});
