import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import { errorText } from '../instagramComments/errors';
import { profileProblem } from '../settings/googleBusiness/helpers';

// The profiles of the account and the one of the address (?profile=).
export function useGoogleProfiles() {
  const { t } = useI18n();
  const route = useRoute();
  const router = useRouter();
  const { run, isPending } = useAbortableRequest();

  // null until the first answer.
  const profiles = ref(null);
  const loadError = ref('');

  const profile = computed(
    () =>
      profiles.value?.find(({ id }) => String(id) === route.query.profile) ||
      profiles.value?.[0]
  );
  // Two stores may have the same name.
  const options = computed(() =>
    (profiles.value || []).map(({ id, title, address }, _, all) => ({
      value: id,
      label:
        address && all.filter(other => other.title === title).length > 1
          ? `${title} (${address})`
          : title,
    }))
  );

  const load = async () => {
    loadError.value = '';
    try {
      const response = await run(signal =>
        GoogleBusinessAPI.getSettings({ signal })
      );
      if (!response) return;
      profiles.value = response.data.connections.flatMap(connection =>
        connection.profiles.map(({ id, title, address, lost }) => ({
          id,
          title,
          address,
          problem: profileProblem(t, connection, { lost }),
        }))
      );
    } catch (error) {
      profiles.value = null;
      loadError.value = errorText(error, t('GOOGLE_BUSINESS.LOAD_ERROR'));
    }
  };

  // Whether it changed: a page with something not saved may refuse.
  const choose = async id =>
    !(await router.replace({ query: { ...route.query, profile: id } }));

  return { profiles, profile, options, loadError, isPending, load, choose };
}
