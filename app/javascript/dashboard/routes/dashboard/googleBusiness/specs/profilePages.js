import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import {
  login,
  settings,
  store,
} from '../../settings/googleBusiness/specs/fixtures';

// Two stores of one login. Fictional data only.
export const STORES = [
  store({ id: 5, title: 'Loja Centro' }),
  store({ id: 6, title: 'Loja Norte' }),
];
export const useStores = (profiles = STORES, over = {}) =>
  vi
    .spyOn(GoogleBusinessAPI, 'getSettings')
    .mockReset()
    .mockResolvedValue({ data: settings([login({ profiles, ...over })]) });
