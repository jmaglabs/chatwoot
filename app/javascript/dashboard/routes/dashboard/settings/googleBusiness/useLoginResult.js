import { onDeactivated, onMounted, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';

// How the visit to Google ended (GoogleBusiness::CallbacksController).
const RESULTS = [
  'connected',
  'other_account',
  'unconfirmed',
  'profiles_missing',
  'denied',
  'permission_missing',
  'incomplete',
  'failed',
  'not_allowed',
];

// Reads ?result= once. queryAfter: what stays in the address, so that a reload
// does not tell the result again.
export function useLoginResult(queryAfter) {
  const route = useRoute();
  const router = useRouter();
  const result = ref(
    RESULTS.includes(route.query.result) ? route.query.result : ''
  );

  onMounted(() => {
    if (route.query.result) router.replace({ query: queryAfter(route.query) });
  });
  // The page is kept alive: on the next visit it is old news.
  onDeactivated(() => {
    result.value = '';
  });

  return result;
}
