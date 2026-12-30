<script setup>
// One login serves the messages, the comments, the posts and the ads of a
// network: what it is used for, and what Meta has not allowed yet.
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import socialConnectionsAPI from 'dashboard/api/socialConnections';
import { useAccount } from 'dashboard/composables/useAccount';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { useInstagramAds } from '../useInstagramAds';

import Icon from 'dashboard/components-next/icon/Icon.vue';
import ReconnectButton from '../../../social/components/ReconnectButton.vue';
import InstagramAdsLogin from '../../metaCapi/components/InstagramAdsLogin.vue';

const props = defineProps({
  inbox: { type: Object, required: true },
});

const { t } = useI18n();
const { accountScopedRoute } = useAccount();
const { ads, loginOf, load: loadAds } = useInstagramAds();
const isFacebook = computed(() => props.inbox.channel_type === INBOX_TYPES.FB);
const isLoading = ref(true);
const connection = ref(null);

const load = async () => {
  try {
    const { data } = await socialConnectionsAPI.get();
    connection.value =
      data.payload.find(({ id }) => id === props.inbox.id) || null;
  } catch {
    connection.value = null;
  } finally {
    isLoading.value = false;
  }
};

const adsLogin = computed(() => loginOf(props.inbox));
const ADS_ALLOWED = { ok: true, missing: false, expired: false };

// allowed: undefined or null when Meta did not say.
const uses = computed(() => [
  {
    key: 'messages',
    icon: 'i-lucide-message-circle',
    name: isFacebook.value
      ? t('INBOX_MGMT.SOCIAL_CONNECTION.MESSAGES_FACEBOOK')
      : t('INBOX_MGMT.SOCIAL_CONNECTION.MESSAGES_INSTAGRAM'),
    place: t('INBOX_MGMT.SOCIAL_CONNECTION.IN_CONVERSATIONS'),
    allowed: !props.inbox.reauthorization_required,
  },
  {
    key: 'comments',
    icon: 'i-lucide-messages-square',
    name: t('INBOX_MGMT.SOCIAL_CONNECTION.COMMENTS'),
    place: t('INBOX_MGMT.SOCIAL_CONNECTION.IN_SOCIAL'),
    allowed: connection.value?.can_comment,
  },
  {
    key: 'posts',
    icon: 'i-lucide-image',
    name: t('INBOX_MGMT.SOCIAL_CONNECTION.POSTS'),
    place: t('INBOX_MGMT.SOCIAL_CONNECTION.IN_SOCIAL'),
    allowed: connection.value?.can_publish,
  },
  ...(adsLogin.value
    ? [
        {
          key: 'ads',
          icon: 'i-lucide-megaphone',
          name: t('INBOX_MGMT.SOCIAL_CONNECTION.ADS'),
          place: t('INBOX_MGMT.SOCIAL_CONNECTION.IN_ADS'),
          allowed: ADS_ALLOWED[adsLogin.value.status] ?? null,
        },
      ]
    : []),
]);

const STATES = {
  true: {
    label: 'INBOX_MGMT.SOCIAL_CONNECTION.ALLOWED',
    icon: 'i-lucide-circle-check',
    class: 'text-n-teal-11',
  },
  false: {
    label: 'INBOX_MGMT.SOCIAL_CONNECTION.NOT_ALLOWED',
    icon: 'i-lucide-circle-alert',
    class: 'text-n-amber-11',
  },
  unknown: {
    label: 'INBOX_MGMT.SOCIAL_CONNECTION.UNKNOWN',
    icon: 'i-lucide-circle-help',
    class: 'text-n-slate-11',
  },
  loading: {
    label: 'INBOX_MGMT.SOCIAL_CONNECTION.CHECKING',
    icon: 'i-lucide-loader-circle animate-spin',
    class: 'text-n-slate-11',
  },
};
const stateOf = ({ allowed }) => {
  if (allowed === undefined && isLoading.value) return STATES.loading;
  return STATES[allowed] || STATES.unknown;
};

// An expired login has its own notice on top of the page.
const asksForAds = computed(
  () =>
    adsLogin.value &&
    adsLogin.value.status !== 'ok' &&
    !props.inbox.reauthorization_required
);
// Nothing to read until somebody picks the ad accounts.
const asksForAdAccounts = computed(
  () => adsLogin.value?.status === 'ok' && !ads.value.accounts?.length
);

// One button is enough: the one of the ads asks for the rest too.
const asksReconnection = computed(
  () =>
    connection.value &&
    !asksForAds.value &&
    !props.inbox.reauthorization_required &&
    uses.value.some(({ allowed }) => allowed === false)
);

onMounted(() => {
  load();
  if (!isFacebook.value) loadAds();
});
</script>

<template>
  <section
    class="flex flex-col gap-4 p-4 border rounded-xl border-n-weak bg-n-solid-1"
    data-testid="social-connection"
  >
    <div class="flex flex-col gap-1 min-w-0">
      <h3 class="mb-0 text-heading-3 text-n-slate-12 break-words">
        {{
          isFacebook
            ? t('INBOX_MGMT.SOCIAL_CONNECTION.TITLE_FACEBOOK')
            : t('INBOX_MGMT.SOCIAL_CONNECTION.TITLE_INSTAGRAM')
        }}
      </h3>
      <p class="mb-0 text-body-main text-n-slate-11 break-words">
        {{ t('INBOX_MGMT.SOCIAL_CONNECTION.DESCRIPTION') }}
      </p>
    </div>
    <ul
      class="grid gap-3 p-0 m-0 list-none"
      :class="uses.length > 3 ? 'sm:grid-cols-2' : 'sm:grid-cols-3'"
    >
      <li
        v-for="use in uses"
        :key="use.key"
        class="flex items-start min-w-0 gap-2"
        :data-testid="`social-use-${use.key}`"
      >
        <Icon :icon="use.icon" class="size-4 mt-0.5 shrink-0 text-n-slate-11" />
        <div class="flex flex-col min-w-0 gap-0.5 text-sm">
          <span class="font-medium break-words text-n-slate-12">
            {{ use.name }}
          </span>
          <span class="break-words text-n-slate-11">{{ use.place }}</span>
          <span
            class="flex items-center gap-1 break-words"
            :class="stateOf(use).class"
          >
            <Icon :icon="stateOf(use).icon" class="size-3.5 shrink-0" />
            <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
            {{ t(stateOf(use).label) }}
          </span>
        </div>
      </li>
    </ul>
    <InstagramAdsLogin
      v-if="asksForAds"
      :login="adsLogin"
      :permission="ads.required_permission"
      return-to=""
      @checked="ads = $event.ads"
    />
    <RouterLink
      v-if="asksForAdAccounts"
      :to="accountScopedRoute('meta_capi_settings')"
      class="self-start text-sm font-medium break-words text-n-blue-11 hover:underline"
      data-testid="social-choose-ad-accounts"
    >
      {{ t('INBOX_MGMT.SOCIAL_CONNECTION.CHOOSE_AD_ACCOUNTS') }}
    </RouterLink>
    <div v-if="asksReconnection" class="flex flex-col items-start gap-2">
      <p class="mb-0 text-sm break-words text-n-slate-11">
        {{ t('INBOX_MGMT.SOCIAL_CONNECTION.RECONNECT_HINT') }}
      </p>
      <ReconnectButton :connection="connection" @reconnected="load" />
    </div>
  </section>
</template>
