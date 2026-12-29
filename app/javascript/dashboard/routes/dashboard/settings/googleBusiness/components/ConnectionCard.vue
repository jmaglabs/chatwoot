<script setup>
// Google Business in Conexões: whether it is connected and the way to its page.
import { computed, onActivated, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import { useAccount } from 'dashboard/composables/useAccount';
import Button from 'dashboard/components-next/button/Button.vue';

const { t } = useI18n();
const { accountScopedRoute } = useAccount();

const settings = ref(null);
const isLoading = ref(false);

const statusText = computed(() => {
  if (!settings.value) return t('GOOGLE_BUSINESS.CARD.DESCRIPTION');
  if (!settings.value.connected) {
    return t('GOOGLE_BUSINESS.CARD.NOT_CONNECTED');
  }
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

// The card is a shortcut: when the status does not load it still opens the page.
const load = async () => {
  if (isLoading.value) return;
  isLoading.value = true;
  try {
    const { data } = await GoogleBusinessAPI.getSettings();
    settings.value = data;
  } catch {
    settings.value = null;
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
    class="flex flex-wrap items-center justify-between min-w-0 gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    data-testid="google-business-card"
  >
    <div class="flex items-center flex-1 gap-4 min-w-48">
      <div
        class="grid border shadow-sm bg-n-alpha-3 rounded-xl size-10 shrink-0 ring ring-n-solid-1 border-n-strong place-items-center"
      >
        <span class="i-logos-google-icon size-5" aria-hidden="true" />
      </div>
      <div class="flex flex-col min-w-0 gap-1">
        <span class="break-words text-heading-3 text-n-slate-12">
          {{ t('GOOGLE_BUSINESS.TITLE') }}
        </span>
        <span
          class="break-words text-body-main"
          :class="
            settings?.token_status === 'invalid'
              ? 'text-n-ruby-11'
              : 'text-n-slate-11'
          "
          data-testid="google-business-card-status"
        >
          {{ statusText }}
        </span>
      </div>
    </div>
    <router-link :to="accountScopedRoute('google_business_settings')">
      <Button
        :label="
          settings?.connected
            ? t('GOOGLE_BUSINESS.CARD.MANAGE')
            : t('GOOGLE_BUSINESS.CARD.CONNECT')
        "
        slate
        faded
        sm
      />
    </router-link>
  </div>
</template>
