<script setup>
// Google Business in the list of Conexões, once it is connected.
import { computed, onActivated, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import { useAccount } from 'dashboard/composables/useAccount';
import Button from 'dashboard/components-next/button/Button.vue';

// For the page around it, which counts the connections.
const connected = defineModel('connected', { type: Boolean, default: false });

const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const settings = ref(null);
const isLoading = ref(false);

const statusText = computed(() => {
  if (!settings.value?.connected) return '';
  if (settings.value.token_status === 'invalid') {
    return t('GOOGLE_BUSINESS.CARD.REFUSED');
  }
  const { profiles, profiles_to_check: toCheck } = settings.value;
  if (toCheck || profiles.some(({ lost }) => lost)) {
    return t('GOOGLE_BUSINESS.CARD.CHECK');
  }
  const count = profiles.length;
  return count
    ? t('GOOGLE_BUSINESS.CARD.CONNECTED', { count }, count)
    : t('GOOGLE_BUSINESS.CARD.NO_PROFILES');
});

watch(settings, value => {
  connected.value = !!value?.connected;
});

const load = async () => {
  if (isLoading.value) return;
  isLoading.value = true;
  try {
    const { data } = await GoogleBusinessAPI.getSettings();
    settings.value = data;
  } catch {
    // The row keeps what it had.
  } finally {
    isLoading.value = false;
  }
};

onMounted(load);
// Conexões is kept alive: the connection may have changed since the last visit.
onActivated(load);
</script>

<template>
  <div
    v-if="settings?.connected"
    class="flex items-start justify-between min-w-0 gap-4 py-4 border-t border-n-weak"
    data-testid="google-business-card"
  >
    <div class="flex items-center flex-1 min-w-0 gap-4">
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
          {{ t('GOOGLE_BUSINESS.TITLE') }}
        </span>
        <span
          class="break-words text-body-main"
          :class="
            settings.token_status === 'invalid'
              ? 'text-n-ruby-11'
              : 'text-n-slate-11'
          "
          data-testid="google-business-card-status"
        >
          {{ statusText }}
        </span>
      </div>
    </div>
    <router-link
      :to="accountScopedRoute('google_business_settings')"
      class="shrink-0"
    >
      <Button
        v-tooltip.top="t('GOOGLE_BUSINESS.CARD.MANAGE')"
        :aria-label="t('GOOGLE_BUSINESS.CARD.MANAGE')"
        icon="i-woot-settings"
        slate
        sm
      />
    </router-link>
  </div>
</template>
