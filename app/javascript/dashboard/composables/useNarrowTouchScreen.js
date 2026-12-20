import { useMediaQuery } from '@vueuse/core';
import wootConstants from 'dashboard/constants/globals';

// Phones (and other touch screens) narrower than a tablet, standing or lying
// down. The conversation uses it to switch to a compact layout: one line
// header, short notices and a messaging app reply box. Desktop and tablets
// with a mouse keep the full layout.
export const NARROW_TOUCH_SCREEN_QUERY = [
  `(pointer: coarse) and (max-width: ${wootConstants.SMALL_SCREEN_BREAKPOINT - 1}px)`,
  '(pointer: coarse) and (max-height: 500px)',
].join(', ');

export function useNarrowTouchScreen() {
  return useMediaQuery(NARROW_TOUCH_SCREEN_QUERY);
}
