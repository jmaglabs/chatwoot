import { mount } from '@vue/test-utils';
import AttendanceWho from '../AttendanceWho.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params ? `${key} ${JSON.stringify(params)}` : key),
  }),
}));

const mountWho = item =>
  mount(AttendanceWho, {
    props: {
      item: { assignee_id: 1, assignee_name: 'Ana', ...item },
      formatDate: () => 'hoje',
    },
  });

describe('AttendanceWho', () => {
  it('names the people who also answer the conversation', () => {
    const wrapper = mountWho({
      co_assignees: [
        { id: 2, name: 'Bia' },
        { id: 3, name: 'Caio' },
      ],
    });

    expect(wrapper.get('[data-testid="attendance-who-also"]').text()).toBe(
      'CRM_ATTENDANCE.WHO.ALSO {"names":"Bia, Caio"}'
    );
  });

  it('says nothing more when only the assignee answers', () => {
    const wrapper = mountWho({ co_assignees: [] });

    expect(wrapper.find('[data-testid="attendance-who-also"]').exists()).toBe(
      false
    );
  });
});
