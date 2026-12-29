<script setup>
// The business profiles this account uses. The list comes live from Google.
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { useRequest } from '../useRequest';

const props = defineProps({
  settings: { type: Object, required: true },
});
const emit = defineEmits(['saved', 'failed']);

const { t } = useI18n();
const { busy, error, request } = useRequest(() =>
  t('GOOGLE_BUSINESS.REQUEST_ERROR')
);

const choices = ref(null);
const selected = ref([]);

const profiles = computed(() => props.settings.profiles);
const isRefused = computed(() => props.settings.token_status === 'invalid');

// A chosen profile that the login no longer sees is shown: it leaves on save.
const openChoices = async () => {
  const worked = await request('load', async () => {
    const { data } = await GoogleBusinessAPI.getProfiles();
    const seen = data.profiles.map(profile => profile.location_name);
    const gone = profiles.value
      .filter(profile => !seen.includes(profile.location_name))
      .map(profile => ({ ...profile, gone: true }));
    choices.value = [...data.profiles, ...gone];
    selected.value = data.profiles
      .filter(profile => profile.chosen)
      .map(profile => profile.location_name);
  });
  if (!worked) emit('failed');
};

const closeChoices = () => {
  choices.value = null;
  error.value = '';
};

const toggle = (name, checked) => {
  selected.value = checked
    ? [...selected.value, name]
    : selected.value.filter(item => item !== name);
};

const save = async () => {
  const worked = await request('save', async () => {
    const { data } = await GoogleBusinessAPI.saveProfiles(selected.value);
    choices.value = null;
    emit('saved', data);
    useAlert(t('GOOGLE_BUSINESS.PROFILES.SAVED'));
  });
  if (!worked) emit('failed');
};

const noteOf = profile => {
  if (profile.gone) return t('GOOGLE_BUSINESS.PROFILES.GONE');
  if (profile.taken) return t('GOOGLE_BUSINESS.PROFILES.TAKEN');
  return profile.verified ? '' : t('GOOGLE_BUSINESS.PROFILES.NOT_VERIFIED');
};

const problemOf = profile =>
  profile.lost
    ? t('GOOGLE_BUSINESS.PROFILES.LOST')
    : profile.reviews_error || '';

// Right after connecting there is only one thing to do here.
onMounted(() => {
  if (!profiles.value.length && !isRefused.value) openChoices();
});
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-4 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    data-testid="google-business-profiles"
  >
    <div class="flex flex-col min-w-0 gap-1">
      <h3 class="mb-0 break-words text-heading-2 text-n-slate-12">
        {{ t('GOOGLE_BUSINESS.PROFILES.TITLE') }}
      </h3>
      <p class="mb-0 break-words text-body-main text-n-slate-11">
        {{ t('GOOGLE_BUSINESS.PROFILES.DESCRIPTION') }}
      </p>
    </div>

    <p
      v-if="settings.profiles_to_check && !isRefused"
      role="status"
      class="px-4 py-3 mb-0 break-words rounded-xl bg-n-amber-3 text-n-amber-12 text-body-main"
      data-testid="google-business-to-check"
    >
      {{ t('GOOGLE_BUSINESS.PROFILES.TO_CHECK') }}
    </p>

    <template v-if="!choices || isRefused">
      <p
        v-if="busy === 'load'"
        class="flex items-center gap-2 mb-0 text-body-main text-n-slate-11"
      >
        <Spinner />
        {{ t('GOOGLE_BUSINESS.PROFILES.SEARCHING') }}
      </p>
      <p
        v-else-if="!profiles.length"
        class="mb-0 break-words text-body-main text-n-slate-11"
        data-testid="google-business-empty"
      >
        {{ t('GOOGLE_BUSINESS.PROFILES.EMPTY') }}
      </p>
      <ul v-if="profiles.length" class="flex flex-col gap-3 mb-0 list-none">
        <li
          v-for="profile in profiles"
          :key="profile.location_name"
          class="flex flex-col min-w-0 gap-1 p-3 rounded-lg bg-n-alpha-1"
          data-testid="google-business-profile"
        >
          <span class="break-words text-heading-3 text-n-slate-12">
            {{ profile.title }}
          </span>
          <span
            v-if="profile.address"
            class="break-words text-label-small text-n-slate-11"
          >
            {{ profile.address }}
          </span>
          <span
            v-if="problemOf(profile)"
            class="break-words text-label-small text-n-amber-11"
            data-testid="google-business-profile-problem"
          >
            {{ problemOf(profile) }}
          </span>
        </li>
      </ul>
      <div v-if="!isRefused">
        <NextButton
          data-testid="google-business-choose"
          :label="t('GOOGLE_BUSINESS.PROFILES.CHOOSE')"
          slate
          faded
          :disabled="!!busy"
          @click="openChoices"
        />
      </div>
    </template>

    <template v-else-if="!choices.length">
      <p
        v-if="!error"
        class="px-4 py-3 mb-0 break-words rounded-xl bg-n-amber-3 text-n-amber-12 text-body-main"
        data-testid="google-business-none-found"
      >
        {{ t('GOOGLE_BUSINESS.PROFILES.NONE_FOUND') }}
      </p>
      <div>
        <NextButton
          data-testid="google-business-search-again"
          :label="t('GOOGLE_BUSINESS.PROFILES.SEARCH_AGAIN')"
          slate
          faded
          :is-loading="busy === 'load'"
          :disabled="!!busy"
          @click="openChoices"
        />
      </div>
    </template>

    <form
      v-else
      class="flex flex-col gap-3"
      data-testid="google-business-form"
      @submit.prevent="save"
    >
      <label
        v-for="profile in choices"
        :key="profile.location_name"
        class="flex items-start gap-3 p-3 rounded-lg bg-n-alpha-1"
        :class="
          profile.taken || profile.gone
            ? 'cursor-not-allowed'
            : 'cursor-pointer'
        "
        data-testid="google-business-option"
      >
        <Checkbox
          class="flex-shrink-0 mt-0.5"
          :model-value="selected.includes(profile.location_name)"
          :disabled="!!busy || profile.taken || profile.gone"
          @update:model-value="value => toggle(profile.location_name, value)"
        />
        <span class="flex flex-col min-w-0 gap-1">
          <span class="break-words text-heading-3 text-n-slate-12">
            {{ profile.title }}
          </span>
          <span
            v-if="profile.address"
            class="break-words text-label-small text-n-slate-11"
          >
            {{ profile.address }}
          </span>
          <span
            v-if="noteOf(profile)"
            class="break-words text-label-small text-n-amber-11"
          >
            {{ noteOf(profile) }}
          </span>
        </span>
      </label>
      <div class="flex flex-wrap gap-2">
        <NextButton
          type="submit"
          data-testid="google-business-save"
          :label="t('GOOGLE_BUSINESS.PROFILES.SAVE')"
          :is-loading="busy === 'save'"
          :disabled="!!busy"
        />
        <NextButton
          type="button"
          data-testid="google-business-cancel"
          :label="t('GOOGLE_BUSINESS.PROFILES.CANCEL')"
          slate
          ghost
          :disabled="!!busy"
          @click="closeChoices"
        />
      </div>
    </form>

    <p
      v-if="error && !isRefused"
      role="alert"
      class="px-4 py-3 mb-0 break-words rounded-xl bg-n-ruby-3 text-n-ruby-12 text-body-main"
      data-testid="google-business-profiles-error"
    >
      {{ error }}
    </p>
  </section>
</template>
