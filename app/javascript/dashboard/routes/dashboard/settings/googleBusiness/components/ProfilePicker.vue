<script setup>
// The business profiles a Google login reaches, live from Google, to add to
// the account. The ones that are there stay.
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { useRequest } from '../useRequest';
import Notice from './Notice.vue';
import Section from './Section.vue';

const props = defineProps({
  connection: { type: Object, required: true },
});
const emit = defineEmits(['added', 'cancel', 'failed']);

const { t } = useI18n();
const { busy, error, request } = useRequest(() =>
  t('GOOGLE_BUSINESS.REQUEST_ERROR')
);

const profiles = ref(null);
const selected = ref([]);

const isLocked = profile => profile.connected || profile.taken;
const free = computed(() =>
  (profiles.value || []).filter(profile => !isLocked(profile))
);

const search = async () => {
  const worked = await request('load', async () => {
    const { data } = await GoogleBusinessAPI.getAvailableProfiles(
      props.connection.id
    );
    profiles.value = data.profiles;
    // With only one there is nothing to choose.
    selected.value =
      free.value.length === 1 ? [free.value[0].location_name] : [];
  });
  if (!worked) emit('failed');
};

const toggle = (name, checked) => {
  selected.value = checked
    ? [...selected.value, name]
    : selected.value.filter(item => item !== name);
};

const save = async () => {
  if (!selected.value.length) return;
  const names = selected.value;
  const worked = await request('save', async () => {
    const { data } = await GoogleBusinessAPI.addProfiles(
      props.connection.id,
      names
    );
    useAlert(
      t('GOOGLE_BUSINESS.PROFILES.ADDED', { count: names.length }, names.length)
    );
    emit('added', data, names);
  });
  if (!worked) emit('failed');
};

const noteOf = profile => {
  if (profile.taken) return t('GOOGLE_BUSINESS.PROFILES.TAKEN');
  if (profile.connected) return t('GOOGLE_BUSINESS.PROFILES.CONNECTED');
  if (profile.known) return t('GOOGLE_BUSINESS.PROFILES.KNOWN');
  return profile.verified ? '' : t('GOOGLE_BUSINESS.PROFILES.NOT_VERIFIED');
};

onMounted(search);
</script>

<template>
  <Section
    :title="t('GOOGLE_BUSINESS.PROFILES.TITLE')"
    :description="t('GOOGLE_BUSINESS.PROFILES.DESCRIPTION')"
    data-testid="google-business-profiles"
  >
    <p
      v-if="connection.google_account"
      class="mb-0 break-words text-body-main text-n-slate-12"
      data-testid="google-business-account"
    >
      {{
        t('GOOGLE_BUSINESS.PROFILES.ACCOUNT', {
          name: connection.google_account,
        })
      }}
    </p>
    <p
      v-if="busy === 'load'"
      class="flex items-center gap-2 mb-0 text-body-main text-n-slate-11"
    >
      <Spinner />
      {{ t('GOOGLE_BUSINESS.PROFILES.SEARCHING') }}
    </p>
    <Notice
      v-else-if="profiles && !profiles.length"
      data-testid="google-business-none-found"
    >
      {{ t('GOOGLE_BUSINESS.PROFILES.NONE_FOUND') }}
    </Notice>
    <Notice
      v-else-if="profiles && !free.length"
      data-testid="google-business-none-free"
    >
      {{ t('GOOGLE_BUSINESS.PROFILES.NONE_FREE') }}
    </Notice>

    <form
      class="flex flex-col gap-3"
      data-testid="google-business-form"
      @submit.prevent="save"
    >
      <label
        v-for="profile in profiles || []"
        :key="profile.location_name"
        class="flex items-start gap-3 p-3 rounded-lg bg-n-alpha-1"
        :class="isLocked(profile) ? 'cursor-not-allowed' : 'cursor-pointer'"
        data-testid="google-business-option"
      >
        <Checkbox
          class="flex-shrink-0 mt-0.5"
          :model-value="
            profile.connected || selected.includes(profile.location_name)
          "
          :disabled="!!busy || isLocked(profile)"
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
            class="break-words text-label-small"
            :class="profile.connected ? 'text-n-slate-11' : 'text-n-amber-12'"
          >
            {{ noteOf(profile) }}
          </span>
        </span>
      </label>
      <div class="flex flex-wrap gap-2">
        <NextButton
          v-if="free.length"
          type="submit"
          data-testid="google-business-save"
          :label="t('GOOGLE_BUSINESS.PROFILES.SAVE')"
          :is-loading="busy === 'save'"
          :disabled="!!busy || !selected.length"
        />
        <NextButton
          v-else-if="busy !== 'load'"
          type="button"
          data-testid="google-business-search-again"
          :label="t('GOOGLE_BUSINESS.PROFILES.SEARCH_AGAIN')"
          slate
          faded
          @click="search"
        />
        <NextButton
          type="button"
          data-testid="google-business-cancel"
          :label="t('GOOGLE_BUSINESS.PROFILES.CANCEL')"
          slate
          ghost
          :disabled="busy === 'save'"
          @click="emit('cancel')"
        />
      </div>
    </form>
    <Notice
      v-if="error"
      tone="ruby"
      data-testid="google-business-profiles-error"
    >
      {{ error }}
    </Notice>
  </Section>
</template>
