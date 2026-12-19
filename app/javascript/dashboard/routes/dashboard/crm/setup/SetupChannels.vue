<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { isChannelCardOn } from 'dashboard/helper/accountModules';
import Button from 'dashboard/components-next/button/Button.vue';
import { SETUP_CHANNELS } from './helpers';

// Step 1: which channels to connect. Each one opens the usual "new inbox"
// screen in another tab, so this page keeps its place; "Atualizar lista"
// reads the inboxes again.
defineProps({
  inboxes: { type: Array, default: () => [] },
  isRefreshing: { type: Boolean, default: false },
});
defineEmits(['refresh']);

const { t } = useI18n();
const router = useRouter();
const { accountId, currentAccount } = useAccount();

const CHANNEL_TEXT = {
  whatsapp: {
    title: () => t('INBOX_MGMT.ADD.AUTH.CHANNEL.WHATSAPP.TITLE'),
    icon: 'i-woot-whatsapp',
  },
  instagram: {
    title: () => t('INBOX_MGMT.ADD.AUTH.CHANNEL.INSTAGRAM.TITLE'),
    icon: 'i-woot-instagram',
  },
  facebook: {
    title: () => t('INBOX_MGMT.ADD.AUTH.CHANNEL.FACEBOOK.TITLE'),
    icon: 'i-woot-messenger',
  },
  website: {
    title: () => t('INBOX_MGMT.ADD.AUTH.CHANNEL.WEBSITE.TITLE'),
    icon: 'i-woot-website',
  },
  email: {
    title: () => t('INBOX_MGMT.ADD.AUTH.CHANNEL.EMAIL.TITLE'),
    icon: 'i-woot-mail',
  },
  telegram: {
    title: () => t('INBOX_MGMT.ADD.AUTH.CHANNEL.TELEGRAM.TITLE'),
    icon: 'i-woot-telegram',
  },
};

const channels = computed(() =>
  SETUP_CHANNELS.filter(key => isChannelCardOn(currentAccount.value, key)).map(
    key => ({
      key,
      title: CHANNEL_TEXT[key].title(),
      icon: CHANNEL_TEXT[key].icon,
    })
  )
);

const openInNewTab = location => {
  const { href } = router.resolve(location);
  window.open(href, '_blank', 'noopener');
};

const connect = key =>
  openInNewTab({
    name: 'settings_inboxes_page_channel',
    params: { accountId: accountId.value, sub_page: key },
  });

const openAll = () =>
  openInNewTab({
    name: 'settings_inbox_new',
    params: { accountId: accountId.value },
  });
</script>

<template>
  <section class="flex flex-col gap-4" data-testid="setup-channels">
    <div class="flex flex-col gap-1 min-w-0">
      <h2 class="mb-0 text-heading-2 text-n-slate-12 break-words">
        {{ t('CRM_SETUP.CHANNELS.TITLE') }}
      </h2>
      <p class="mb-0 text-body-main text-n-slate-11 break-words">
        {{ t('CRM_SETUP.CHANNELS.HELP') }}
      </p>
    </div>

    <ul
      class="grid grid-cols-1 gap-3 m-0 list-none sm:grid-cols-2 lg:grid-cols-3"
    >
      <li v-for="channel in channels" :key="channel.key">
        <button
          type="button"
          :data-testid="`setup-channel-${channel.key}`"
          class="flex items-center w-full min-w-0 gap-3 px-4 py-3 text-start rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-solid-1 hover:bg-n-alpha-2"
          @click="connect(channel.key)"
        >
          <span :class="channel.icon" class="flex-shrink-0 size-6" />
          <span class="min-w-0 text-body-main text-n-slate-12 break-words">
            {{ channel.title }}
          </span>
          <span
            class="flex-shrink-0 i-lucide-external-link size-4 ms-auto text-n-slate-10"
          />
        </button>
      </li>
    </ul>
    <div class="flex flex-wrap items-center gap-3">
      <Button
        data-testid="setup-channels-all"
        :label="t('CRM_SETUP.CHANNELS.ALL_CHANNELS')"
        slate
        faded
        sm
        type="button"
        @click="openAll"
      />
    </div>

    <div
      class="flex flex-col gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
      data-testid="setup-inboxes"
    >
      <div class="flex flex-wrap items-center justify-between gap-2">
        <h3 class="mb-0 text-heading-3 text-n-slate-12">
          {{ t('CRM_SETUP.CHANNELS.CONNECTED') }}
        </h3>
        <Button
          data-testid="setup-inboxes-refresh"
          :label="t('CRM_SETUP.CHANNELS.REFRESH')"
          icon="i-lucide-refresh-cw"
          slate
          ghost
          sm
          type="button"
          :is-loading="isRefreshing"
          @click="$emit('refresh')"
        />
      </div>
      <p
        v-if="!inboxes.length"
        class="mb-0 text-body-main text-n-slate-11"
        data-testid="setup-inboxes-empty"
      >
        {{ t('CRM_SETUP.CHANNELS.NONE_CONNECTED') }}
      </p>
      <ul v-else class="flex flex-col gap-2 m-0 list-none">
        <li
          v-for="inbox in inboxes"
          :key="inbox.id"
          class="flex items-center min-w-0 gap-2 text-body-main text-n-slate-12"
        >
          <span class="flex-shrink-0 i-lucide-check size-4 text-n-teal-10" />
          <span class="min-w-0 break-words">{{ inbox.name }}</span>
        </li>
      </ul>
    </div>
    <p class="mb-0 text-label-small text-n-slate-11 break-words">
      {{ t('CRM_SETUP.CHANNELS.LATER') }}
    </p>
  </section>
</template>
