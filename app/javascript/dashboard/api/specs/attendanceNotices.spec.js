import attendanceNotices from '../attendanceNotices';
import crmAttendance from '../crmAttendance';

describe('attendance APIs', () => {
  const originalAxios = window.axios;
  const axiosMock = { post: vi.fn(() => Promise.resolve()) };

  beforeEach(() => {
    axiosMock.post.mockClear();
    window.axios = axiosMock;
  });
  afterEach(() => {
    window.axios = originalAxios;
  });

  it('closes, accepts and refuses notices', () => {
    attendanceNotices.close([1, 2]);
    expect(axiosMock.post).toHaveBeenCalledWith(
      expect.stringMatching(/attendance_notices\/close$/),
      { ids: [1, 2] }
    );
    attendanceNotices.accept(5);
    expect(axiosMock.post.mock.lastCall[0]).toMatch(
      /attendance_notices\/5\/accept$/
    );
    attendanceNotices.refuse(5);
    expect(axiosMock.post.mock.lastCall[0]).toMatch(
      /attendance_notices\/5\/refuse$/
    );
  });

  it('takes a conversation over only when asked to', () => {
    crmAttendance.take(42);
    expect(axiosMock.post.mock.lastCall[1]).toBeUndefined();
    crmAttendance.take(42, { takeOver: true });
    expect(axiosMock.post.mock.lastCall[1]).toEqual({ take_over: true });
  });
});
