<script setup>
// One Google Business profile in the list of Conexões, or a login that still
// has none.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import Button from 'dashboard/components-next/button/Button.vue';
import { isRefused, profileProblem } from '../helpers';

const props = defineProps({
  name: { type: String, required: true },
  connection: { type: Object, required: true },
  profile: { type: Object, default: null },
});
const emit = defineEmits(['remove']);

const SEPARATOR = '·';

const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const problem = computed(() => {
  if (props.profile) return profileProblem(t, props.connection, props.profile);
  return isRefused(props.connection)
    ? t('GOOGLE_BUSINESS.PROBLEMS.REFUSED')
    : t('GOOGLE_BUSINESS.ROW.NO_PROFILES');
});
const settingsPage = computed(() =>
  props.profile
    ? accountScopedRoute('google_business_profile', {
        profileId: props.profile.id,
      })
    : accountScopedRoute(
        'google_business_settings',
        {},
        { login: props.connection.id }
      )
);
const reviewsPage = computed(() =>
  accountScopedRoute(
    'google_business_reviews',
    {},
    { profile: props.profile.id }
  )
);
</script>

<template>
  <div
    class="flex flex-wrap items-start justify-end gap-x-4 gap-y-2 py-4"
    data-testid="google-business-row"
  >
    <div class="flex items-center flex-1 min-w-0 gap-4 basis-60">
      <div
        class="grid border shadow-sm bg-n-alpha-3 rounded-xl size-10 shrink-0 ring ring-n-solid-1 border-n-strong place-items-center"
      >
        <span
          class="i-ri-google-fill size-6 text-n-slate-10"
          aria-hidden="true"
        />
      </div>
      <div class="flex flex-col min-w-0 gap-1">
        <span class="break-words text-heading-3 text-n-slate-12">
          {{ name }}
        </span>
        <span class="break-words text-body-main text-n-slate-11">
          {{ t('GOOGLE_BUSINESS.TITLE') }}
          <template v-if="profile?.address">
            {{ SEPARATOR }}
            <bdi dir="auto">{{ profile.address }}</bdi>
          </template>
        </span>
        <span
          v-if="problem"
          class="break-words text-label-small text-n-amber-12"
          data-testid="google-business-row-problem"
        >
          {{ problem }}
        </span>
      </div>
    </div>
    <div class="flex justify-end gap-3 shrink-0">
      <router-link v-if="profile" :to="reviewsPage">
        <Button
          v-tooltip.top="t('GOOGLE_BUSINESS.ROW.REVIEWS')"
          :aria-label="t('GOOGLE_BUSINESS.ROW.REVIEWS')"
          icon="i-lucide-star"
          slate
          sm
          data-testid="google-business-row-reviews"
        />
      </router-link>
      <router-link :to="settingsPage">
        <Button
          v-tooltip.top="t('GOOGLE_BUSINESS.ROW.SETTINGS')"
          :aria-label="t('GOOGLE_BUSINESS.ROW.SETTINGS')"
          icon="i-woot-settings"
          slate
          sm
          data-testid="google-business-row-settings"
        />
      </router-link>
      <Button
        v-tooltip.top="t('GOOGLE_BUSINESS.REMOVE.ACTION')"
        :aria-label="t('GOOGLE_BUSINESS.REMOVE.ACTION')"
        icon="i-woot-bin"
        slate
        sm
        class="hover:enabled:text-n-ruby-11 hover:enabled:bg-n-ruby-2"
        data-testid="google-business-row-remove"
        @click="emit('remove')"
      />
    </div>
  </div>
</template>
