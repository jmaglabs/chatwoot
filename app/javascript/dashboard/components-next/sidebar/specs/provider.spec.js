import { ref } from 'vue';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useSidebarResize } from '../provider';

vi.mock('dashboard/composables/useUISettings');

const widthFor = saved => {
  useUISettings.mockReturnValue({
    uiSettings: ref({ sidebar_width: saved }),
    updateUISettings: vi.fn(),
  });
  return useSidebarResize().sidebarWidth.value;
};

describe('useSidebarResize', () => {
  it('opens wide enough for the longest label, also with the old default saved', () => {
    expect(widthFor(undefined)).toBe(216);
    expect(widthFor(200)).toBe(216);
    expect(widthFor(220)).toBe(216);
  });

  it('keeps the width the user chose', () => {
    expect(widthFor(180)).toBe(180);
    expect(widthFor(56)).toBe(56);
  });
});
