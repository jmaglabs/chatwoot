import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import LeadMarkInfo from './LeadMarkInfo.vue';

withFullI18n();

describe('LeadMarkInfo', () => {
  it.each([
    ['rule', 'Anúncio', 'Rule "Anúncio"'],
    ['rule', null, 'Deleted rule'],
    ['lead_source', 'Site', 'Lead source "Site"'],
    ['lead_source', null, 'Deleted lead source'],
    ['manual', 'Ana', 'Marked by Ana'],
    ['manual', null, 'Marked by hand'],
  ])('shows the date and the %s origin (%s)', (origin, originName, text) => {
    const wrapper = mount(LeadMarkInfo, {
      props: {
        leadMark: { origin, originName, markedAt: '2026-12-16T12:00:00Z' },
      },
    });

    expect(wrapper.text()).toContain('Lead since ');
    expect(wrapper.text()).toContain(text);
  });

  it('shows only the day and the origin in a table', () => {
    const leadMark = {
      origin: 'manual',
      originName: 'Ana',
      markedAt: '2026-12-16T12:00:00Z',
    };
    const wrapper = mount(LeadMarkInfo, { props: { leadMark, stacked: true } });

    expect(wrapper.text()).toBe('Dec 16, 2026Marked by Ana');
  });
});
